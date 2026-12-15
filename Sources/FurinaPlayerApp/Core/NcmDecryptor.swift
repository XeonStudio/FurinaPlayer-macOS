import Foundation
import CommonCrypto
import CryptoKit
import SQLite3

// MARK: - Legacy NCM Error & Decoded Payload Models

enum NcmDecryptorError: LocalizedError {
    case invalidHeader
    case aesFailed
    case emptyAudioData

    var errorDescription: String? {
        switch self {
        case .invalidHeader: return "Invalid NCM header (expected CTENFDAM)"
        case .aesFailed: return "AES-128-ECB key decryption failed"
        case .emptyAudioData: return "No audio payload found in NCM container"
        }
    }
}

enum EncryptedAudioDecryptorError: LocalizedError {
    case fileTooShort(String)
    case invalidContainer(String, String)
    case unsupportedVersion(String, String)
    case missingEKey(String, String)
    case keyVerificationFailed(String)
    case emptyPayload(String)
    case cryptoFailed(String)

    var errorDescription: String? {
        switch self {
        case .fileTooShort(let detail),
             .invalidContainer(let detail, _),
             .unsupportedVersion(let detail, _),
             .missingEKey(let detail, _),
             .keyVerificationFailed(let detail),
             .emptyPayload(let detail),
             .cryptoFailed(let detail):
            return detail
        }
    }
}

struct DecodedAudioPayload {
    let audioBytes: Data
    let container: String
    let sourceFormat: String
    let title: String?
    let artist: String?
    let album: String?
    let coverBytes: Data?

    var detectedExt: String {
        container == "bin" || container.isEmpty ? "mp3" : container
    }
}

// MARK: - Legacy NcmDecryptor API (Preserved for Compatibility)

enum NcmDecryptor {
    static func decryptNcm(at sourceURL: URL, toDirectory destDir: URL) throws -> URL {
        let data = try Data(contentsOf: sourceURL)
        let decoded = try NcmDecoder.decode(data: data, fileName: sourceURL.lastPathComponent)
        let ext = decoded.detectedExt
        let outURL = destDir
            .appendingPathComponent(sourceURL.deletingPathExtension().lastPathComponent)
            .appendingPathExtension(ext)
        try decoded.audioBytes.write(to: outURL, options: .atomic)
        return outURL
    }

    static func locateFfmpeg() -> String? {
        let candidates = [
            (NSHomeDirectory() as NSString).appendingPathComponent(".local/ffmpeg/bin/ffmpeg"),
            "/opt/homebrew/bin/ffmpeg",
            "/usr/local/bin/ffmpeg",
            "/usr/bin/ffmpeg"
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
}

// MARK: - Unified Encrypted Audio Decryptor

enum EncryptedAudioDecryptor {
    static let encryptedExtensions: Set<String> = [
        "ncm",
        "qmc0", "qmc2", "qmc3", "qmcflac", "qmcogg",
        "mgg", "mgg0", "mgg1",
        "mflac", "mflac0", "mflach", "mmp4",
        "tkm",
        "bkcmp3", "bkcm4a", "bkcflac", "bkcwav", "bkcape", "bkcogg", "bkcwma",
        "kgm", "kgma", "vpr",
        "kwm"
    ]

    static func isEncryptedExtension(_ ext: String) -> Bool {
        let normalized = ext.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        return encryptedExtensions.contains(normalized)
    }

    static func decrypt(
        fileURL: URL,
        ekey: String? = nil,
        ekeyDbPath: String? = nil
    ) throws -> DecodedAudioPayload {
        let data = try Data(contentsOf: fileURL)
        let ext = "." + fileURL.pathExtension.lowercased()
        let fileName = fileURL.lastPathComponent

        switch ext {
        case ".ncm":
            return try NcmDecoder.decode(data: data, fileName: fileName)
        case ".kgm", ".kgma", ".vpr":
            return try KgmDecoder.decode(data: data, fileName: fileName)
        case ".kwm":
            return try KwmDecoder.decode(data: data, fileName: fileName)
        default:
            if isEncryptedExtension(ext) {
                return try QmcDecoder.decode(
                    data: data,
                    fileName: fileName,
                    extWithDot: ext,
                    providedEKey: ekey,
                    ekeyDbPath: ekeyDbPath ?? QmcDecoder.discoverDefaultDbPath()
                )
            }
            throw EncryptedAudioDecryptorError.invalidContainer(
                Loc.t("\(fileName): 不支持的加密音频容器 (\(ext))", "\(fileName): Unsupported encrypted audio container (\(ext))"),
                ext
            )
        }
    }

    static func sniffAudioFormat(_ data: Data) -> String {
        let start = data.startIndex
        let end = data.endIndex
        var idx = start
        while idx < end && data[idx] == 0 {
            idx += 1
        }
        let remain = end - idx
        guard remain >= 2 else { return "bin" }

        if remain >= 4 {
            let b0 = data[idx], b1 = data[idx + 1], b2 = data[idx + 2], b3 = data[idx + 3]
            if b0 == 0x66 && b1 == 0x4C && b2 == 0x61 && b3 == 0x43 { return "flac" } // fLaC
            if b0 == 0x4F && b1 == 0x67 && b2 == 0x67 && b3 == 0x53 { return "ogg" }  // OggS
            if b0 == 0x52 && b1 == 0x49 && b2 == 0x46 && b3 == 0x46 { return "wav" }  // RIFF
            if b0 == 0x41 && b1 == 0x44 && b2 == 0x49 && b3 == 0x46 { return "aac" }  // ADIF
            if b0 == 0x49 && b1 == 0x44 && b2 == 0x33 { return "mp3" }                // ID3
        }

        if remain >= 8 {
            if data[idx + 4] == 0x66 && data[idx + 5] == 0x74 &&
               data[idx + 6] == 0x79 && data[idx + 7] == 0x70 {
                return "m4a" // ftyp
            }
        }

        let s0 = data[idx], s1 = data[idx + 1]
        if s0 == 0xFF && (s1 & 0xE0) == 0xE0 {
            return (s1 & 0x06) == 0 ? "aac" : "mp3"
        }

        return "bin"
    }
}

// MARK: - NCM Decoder (NetEase Cloud Music)

enum NcmDecoder {
    private static let magic: [UInt8] = [0x43, 0x54, 0x45, 0x4E, 0x46, 0x44, 0x41, 0x4D] // "CTENFDAM"
    private static let coreKey: [UInt8] = [
        0x68, 0x7A, 0x48, 0x52, 0x41, 0x6D, 0x73, 0x6F,
        0x35, 0x6B, 0x49, 0x6E, 0x62, 0x61, 0x78, 0x57
    ]
    private static let metaKey: [UInt8] = [
        35, 49, 52, 108, 106, 107, 95, 33, 92, 93, 38, 48, 85, 60, 39, 40
    ] // "#14ljk_!\\]&0U<'("
    private static let metaPrefix: [UInt8] = Array("163 key(Don't modify):".utf8)

    static func decode(data: Data, fileName: String) throws -> DecodedAudioPayload {
        guard data.count >= 44 else {
            throw NcmDecryptorError.invalidHeader
        }
        guard [UInt8](data.prefix(8)) == magic else {
            throw NcmDecryptorError.invalidHeader
        }

        var offset = 10 // skip 8-byte magic + 2-byte gap
        let keyLen = Int(readInt32LE(data, offset: offset))
        offset += 4
        guard keyLen > 0, offset + keyLen <= data.count else {
            throw NcmDecryptorError.invalidHeader
        }

        var encryptedKey = [UInt8](data.subdata(in: offset..<(offset + keyLen)))
        for i in 0..<encryptedKey.count {
            encryptedKey[i] ^= 0x64
        }
        offset += keyLen

        let decryptedKey = try aes128EcbDecrypt(data: encryptedKey, key: coreKey)
        guard decryptedKey.count > 17 else {
            throw NcmDecryptorError.aesFailed
        }
        let rc4Key = Array(decryptedKey.dropFirst(17))

        guard offset + 4 <= data.count else {
            throw NcmDecryptorError.invalidHeader
        }
        let metaLen = Int(readInt32LE(data, offset: offset))
        offset += 4

        var metaTitle: String? = nil
        var metaArtist: String? = nil
        var metaAlbum: String? = nil
        var metaFormat: String? = nil

        if metaLen > 0 {
            guard offset + metaLen <= data.count else {
                throw NcmDecryptorError.invalidHeader
            }
            var rawMeta = [UInt8](data.subdata(in: offset..<(offset + metaLen)))
            offset += metaLen
            for i in 0..<rawMeta.count {
                rawMeta[i] ^= 0x63
            }

            if rawMeta.count > metaPrefix.count,
               Array(rawMeta.prefix(metaPrefix.count)) == metaPrefix,
               let b64Str = String(bytes: rawMeta.dropFirst(metaPrefix.count), encoding: .ascii),
               let metaCipher = Data(base64Encoded: b64Str),
               let metaPlain = try? aes128EcbDecrypt(data: [UInt8](metaCipher), key: metaKey),
               metaPlain.count > 6,
               let jsonStr = String(bytes: metaPlain.dropFirst(6), encoding: .utf8),
               let jsonData = jsonStr.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] {
                if let name = obj["musicName"] as? String, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    metaTitle = name
                }
                if let alb = obj["album"] as? String, !alb.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    metaAlbum = alb
                }
                if let fmt = obj["format"] as? String, !fmt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    metaFormat = fmt.lowercased()
                }
                if let artistsArr = obj["artist"] as? [[Any]] {
                    let names = artistsArr.compactMap { pair -> String? in
                        guard let name = pair.first as? String else { return nil }
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        return trimmed.isEmpty ? nil : trimmed
                    }
                    if !names.isEmpty {
                        metaArtist = names.joined(separator: " / ")
                    }
                }
            }
        }

        // Skip 5-byte CRC/gap header, then read 4-byte image frame size + 4-byte image size
        offset = min(data.count, offset + 5)
        var coverBytes: Data? = nil
        if offset + 8 <= data.count {
            let frameSize = Int(readInt32LE(data, offset: offset))
            let imgSize = Int(readInt32LE(data, offset: offset + 4))
            offset += 8
            let posAfterHeader = offset
            if imgSize > 0, posAfterHeader + imgSize <= data.count {
                coverBytes = data.subdata(in: posAfterHeader..<(posAfterHeader + imgSize))
            }
            let advance = max(0, max(frameSize, imgSize))
            offset = min(data.count, posAfterHeader + advance)
        }

        guard offset < data.count else {
            throw NcmDecryptorError.emptyAudioData
        }

        let rotatedBox = buildRotatedNcmStreamBox(rc4Key: rc4Key)
        var audioBytes = [UInt8](data.subdata(in: offset..<data.count))
        for i in 0..<audioBytes.count {
            audioBytes[i] ^= rotatedBox[i & 0xFF]
        }

        let audioData = Data(audioBytes)
        let sniffed = EncryptedAudioDecryptor.sniffAudioFormat(audioData.prefix(128))
        let container: String
        if sniffed != "bin" {
            container = sniffed
        } else if let mf = metaFormat, !mf.isEmpty {
            container = mf
        } else {
            container = "mp3"
        }

        return DecodedAudioPayload(
            audioBytes: audioData,
            container: container,
            sourceFormat: "ncm",
            title: metaTitle,
            artist: metaArtist,
            album: metaAlbum,
            coverBytes: coverBytes
        )
    }

    private static func buildRotatedNcmStreamBox(rc4Key: [UInt8]) -> [UInt8] {
        var box = [UInt8](0...255)
        var lastByte = 0
        let keyLen = rc4Key.count
        for i in 0..<256 {
            let swapVal = Int(box[i])
            lastByte = (lastByte + swapVal + Int(rc4Key[i % keyLen])) & 0xFF
            box[i] = box[lastByte]
            box[lastByte] = UInt8(swapVal)
        }

        var streamBox = [UInt8](repeating: 0, count: 256)
        for i in 0..<256 {
            let b = Int(box[i])
            let b2 = Int(box[(i + b) & 0xFF])
            streamBox[i] = box[(b + b2) & 0xFF]
        }

        var rotated = [UInt8](repeating: 0, count: 256)
        for i in 0..<256 {
            rotated[i] = streamBox[(i + 1) & 0xFF]
        }
        return rotated
    }

    private static func aes128EcbDecrypt(data: [UInt8], key: [UInt8]) throws -> [UInt8] {
        var outLen: size_t = 0
        var out = [UInt8](repeating: 0, count: data.count + kCCBlockSizeAES128)
        let status = CCCrypt(
            CCOperation(kCCDecrypt),
            CCAlgorithm(kCCAlgorithmAES128),
            CCOptions(kCCOptionPKCS7Padding | kCCOptionECBMode),
            key, key.count,
            nil,
            data, data.count,
            &out, out.count,
            &outLen
        )
        guard status == kCCSuccess else { throw NcmDecryptorError.aesFailed }
        return Array(out.prefix(outLen))
    }
}

// MARK: - QMC v1 / v2 Decoder (QQ Music: .qmc0/.qmc3/.qmcflac/.qmcogg/.mflac/.mgg/.tkm/.bkc*)

enum QmcDecoder {
    private static let v1StaticKey: [UInt8] = [
        195, 74, 214, 202, 144, 103, 247, 82, 216, 161, 102, 98, 159, 91, 9, 0,
        195, 94, 149, 35, 159, 19, 17, 126, 216, 146, 63, 188, 144, 187, 116, 14,
        195, 71, 116, 61, 144, 170, 63, 81, 216, 244, 17, 132, 159, 222, 149, 29,
        195, 198, 9, 213, 159, 250, 102, 249, 216, 240, 247, 160, 144, 161, 214, 243,
        195, 243, 214, 161, 144, 160, 247, 240, 216, 249, 102, 250, 159, 213, 9, 198,
        195, 29, 149, 222, 159, 132, 17, 244, 216, 81, 63, 170, 144, 61, 116, 71,
        195, 14, 116, 187, 144, 188, 63, 146, 216, 126, 17, 19, 159, 35, 149, 94,
        195, 0, 9, 91, 159, 98, 102, 161, 216, 82, 247, 103, 144, 202, 214, 74
    ]

    private static let v1Exts: Set<String> = [
        ".tkm", ".bkcmp3", ".bkcm4a", ".bkcflac", ".bkcwav", ".bkcape", ".bkcogg", ".bkcwma"
    ]

    // Base64("QQMusic EncV2,Key:") == "UVFNdXNpYyBFbmNWMixLZXk6"
    private static let ekeyV2Prefix: [UInt8] = Array("UVFNdXNpYyBFbmNWMixLZXk6".utf8)
    private static let ekeyV2Key1: [UInt8] = [51, 56, 54, 90, 74, 89, 33, 64, 35, 42, 36, 37, 94, 38, 41, 40]
    private static let ekeyV2Key2: [UInt8] = [42, 42, 35, 33, 40, 35, 36, 37, 38, 94, 97, 49, 99, 90, 44, 84]

    private static let simpleKey8: [UInt8] = {
        var arr = [UInt8](repeating: 0, count: 8)
        for i in 0..<8 {
            let val = abs(tan(Float(106.0) + Float(i) * Float(0.1))) * Float(100.0)
            arr[i] = UInt8(min(max(Int(val), 0), 255))
        }
        return arr
    }()

    private struct FooterMeta {
        let size: Int
        let ekey: String?
        let kind: String
        let resourceId: Int?
        let mid: String?
        let mediaFilename: String?
    }

    static func decode(
        data: Data,
        fileName: String,
        extWithDot: String,
        providedEKey: String? = nil,
        ekeyDbPath: String? = nil
    ) throws -> DecodedAudioPayload {
        if v1Exts.contains(extWithDot.lowercased()) {
            let out = qmc1Transform(data: data, key: v1StaticKey, startOffset: 0)
            let container = EncryptedAudioDecryptor.sniffAudioFormat(out.prefix(128))
            return DecodedAudioPayload(
                audioBytes: out,
                container: container,
                sourceFormat: "qmc-v1",
                title: nil,
                artist: nil,
                album: nil,
                coverBytes: nil
            )
        }

        let tailCount = min(2048, data.count)
        let tail = data.suffix(tailCount)
        let footer: FooterMeta?
        do {
            footer = try parseFooter(Data(tail))
        } catch {
            footer = nil
        }

        guard let parsedFooter = footer else {
            // Try QMC v1 static key sniff on first 128 bytes
            let head = qmc1Transform(data: data.prefix(min(128, data.count)), key: v1StaticKey, startOffset: 0)
            if EncryptedAudioDecryptor.sniffAudioFormat(head) != "bin" {
                let out = qmc1Transform(data: data, key: v1StaticKey, startOffset: 0)
                let container = EncryptedAudioDecryptor.sniffAudioFormat(out.prefix(128))
                return DecodedAudioPayload(
                    audioBytes: out,
                    container: container,
                    sourceFormat: "qmc-v1",
                    title: nil,
                    artist: nil,
                    album: nil,
                    coverBytes: nil
                )
            }
            throw EncryptedAudioDecryptorError.invalidContainer(
                Loc.t("\(fileName): 未找到 QMC v2 尾包或 QMC v1 静态密钥特征", "\(fileName): QMC v2 footer or QMC v1 static key signature not found"),
                extWithDot
            )
        }

        var resolvedEKey = parsedFooter.ekey
        if resolvedEKey?.isEmpty != false {
            resolvedEKey = providedEKey
        }
        if resolvedEKey?.isEmpty != false, let dbPath = ekeyDbPath, !dbPath.isEmpty {
            let candidates: [String?] = [
                fileName,
                parsedFooter.mid,
                parsedFooter.mediaFilename,
                parsedFooter.resourceId.map { String($0) }
            ]
            resolvedEKey = lookupEKeyFromDb(dbPath: dbPath, candidates: candidates)
        }

        guard let finalEKey = resolvedEKey, !finalEKey.isEmpty else {
            throw EncryptedAudioDecryptorError.missingEKey(
                Loc.t(
                    "\(fileName): \(parsedFooter.kind) 类型未内嵌 EKey（新版 QQ 音乐客户端已将密钥剥离至本地密钥库），暂不支持直接离线解密。",
                    "\(fileName): \(parsedFooter.kind) has no embedded EKey (newer QQ Music clients store keys in a local keystore); direct offline decryption is not supported."
                ),
                parsedFooter.kind
            )
        }

        let ekeyBytes = [UInt8](finalEKey.utf8)
        let masterKey = try deriveMasterKey(ekeyBytes)
        let payloadLen = data.count - parsedFooter.size
        guard payloadLen > 0 else {
            throw EncryptedAudioDecryptorError.emptyPayload(
                Loc.t("\(fileName): QMC 音频载荷长度无效", "\(fileName): Invalid QMC audio payload length")
            )
        }

        let payload = data.prefix(payloadLen)
        let decodedBytes: Data
        if masterKey.count > 300 {
            decodedBytes = decryptRc4Cipher(payload: payload, key: masterKey)
        } else {
            decodedBytes = decryptMapCipher(payload: payload, key: masterKey)
        }

        let container = EncryptedAudioDecryptor.sniffAudioFormat(decodedBytes.prefix(128))
        return DecodedAudioPayload(
            audioBytes: decodedBytes,
            container: container,
            sourceFormat: "qmc-v2:\(parsedFooter.kind)",
            title: nil,
            artist: nil,
            album: nil,
            coverBytes: nil
        )
    }

    static func discoverDefaultDbPath() -> String? {
        let home = NSHomeDirectory()
        let candidates = [
            "\(home)/Library/Containers/com.tencent.QQMusicMac/Data/Library/Application Support/QQMusicMac/player_process_db",
            "\(home)/Library/Containers/com.tencent.QQMusicMac/Data/Library/Application Support/QQMusicMac/ekey.db",
            "\(home)/Library/Application Support/QQMusicMac/player_process_db"
        ]
        return candidates.first { FileManager.default.fileExists(atPath: $0) }
    }

    private static func parseFooter(_ tail: Data) throws -> FooterMeta? {
        guard tail.count >= 8 else { return nil }

        // 1. "STag"
        if tail.suffix(4) == Data("STag".utf8) {
            let s = tail.dropLast(4)
            guard s.count >= 4 else { return nil }
            let len = Int(readInt32BE(Data(s.suffix(4)), offset: 0))
            guard len > 0, s.count - 4 >= len else {
                throw EncryptedAudioDecryptorError.invalidContainer(Loc.t("STag 长度不一致", "STag length mismatch"), "STag")
            }
            let strData = Data(s.dropLast(4).suffix(len))
            guard let str = String(data: strData, encoding: .utf8) else {
                throw EncryptedAudioDecryptorError.invalidContainer(Loc.t("STag 内容非法", "Invalid STag content"), "STag")
            }
            let parts = str.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 3, parts[1] == "2", let resId = Int(parts[0]) else {
                throw EncryptedAudioDecryptorError.invalidContainer(Loc.t("STag 内容非法", "Invalid STag content"), "STag")
            }
            return FooterMeta(
                size: len + 8,
                ekey: nil,
                kind: "STag",
                resourceId: resId,
                mid: nil,
                mediaFilename: parts[2]
            )
        }

        // 2. "QTag"
        if tail.suffix(4) == Data("QTag".utf8) {
            let s = tail.dropLast(4)
            guard s.count >= 4 else { return nil }
            let len = Int(readInt32BE(Data(s.suffix(4)), offset: 0))
            guard len > 0, s.count - 4 >= len else {
                throw EncryptedAudioDecryptorError.invalidContainer(Loc.t("QTag 长度不一致", "QTag length mismatch"), "QTag")
            }
            let strData = Data(s.dropLast(4).suffix(len))
            guard let str = String(data: strData, encoding: .utf8) else {
                throw EncryptedAudioDecryptorError.invalidContainer(Loc.t("QTag 内容非法", "Invalid QTag content"), "QTag")
            }
            let parts = str.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 3, parts[2] == "2", let resId = Int(parts[1]) else {
                throw EncryptedAudioDecryptorError.invalidContainer(Loc.t("QTag 内容非法", "Invalid QTag content"), "QTag")
            }
            return FooterMeta(
                size: len + 8,
                ekey: parts[0],
                kind: "QTag",
                resourceId: resId,
                mid: nil,
                mediaFilename: nil
            )
        }

        // 3. "musicex\0"
        let musicExMagic = Data([109, 117, 115, 105, 99, 101, 120, 0])
        if tail.suffix(8) == musicExMagic {
            let s = Data(tail.dropLast(8))
            guard s.count >= 8 else {
                throw EncryptedAudioDecryptorError.invalidContainer(Loc.t("MusicEx 过短", "MusicEx footer too short"), "MusicEx")
            }
            let version = Int(readInt32LE(s, offset: s.count - 4))
            guard version == 1 else {
                throw EncryptedAudioDecryptorError.unsupportedVersion(
                    Loc.t("MusicEx 版本 \(version) 不支持", "Unsupported MusicEx version \(version)"),
                    "MusicEx"
                )
            }
            let tagLen = Int(readInt32LE(s, offset: s.count - 8))
            guard tagLen == 192 else {
                throw EncryptedAudioDecryptorError.invalidContainer(
                    Loc.t(
                        "MusicEx 长度非法: 0x\(String(tagLen, radix: 16).uppercased())",
                        "Invalid MusicEx length: 0x\(String(tagLen, radix: 16).uppercased())"
                    ),
                    "MusicEx"
                )
            }
            let payloadLen = tagLen - 16 // 176
            let payloadStart = s.count - 8 - payloadLen
            guard payloadStart >= 0 else { return nil }
            let payload = Data(s[payloadStart..<(s.count - 8)])
            let mid = readAsciiUtf16Le(Data(payload[12..<72]))
            let mediaFilename = readAsciiUtf16Le(Data(payload[72..<172]))
            return FooterMeta(
                size: 204,
                ekey: nil,
                kind: "MusicEx",
                resourceId: nil,
                mid: mid,
                mediaFilename: mediaFilename
            )
        }

        // 4. PcV1Legacy: [ekey ascii bytes] + [uint32le len]
        let ekeyLen = Int(readInt32LE(tail, offset: tail.count - 4))
        guard ekeyLen > 0, ekeyLen <= 1280, tail.count - 4 >= ekeyLen else {
            return nil
        }
        var rawEKey = [UInt8](tail[(tail.count - 4 - ekeyLen)..<(tail.count - 4)])
        if let zeroIdx = rawEKey.firstIndex(of: 0) {
            rawEKey = Array(rawEKey[..<zeroIdx])
        }
        guard isBase64Ascii(rawEKey), let ekeyStr = String(bytes: rawEKey, encoding: .ascii) else {
            return nil
        }
        return FooterMeta(
            size: ekeyLen + 4,
            ekey: ekeyStr,
            kind: "PcV1Legacy",
            resourceId: nil,
            mid: nil,
            mediaFilename: nil
        )
    }

    private static func readAsciiUtf16Le(_ data: Data) -> String {
        var result = ""
        var i = 0
        while i + 1 < data.count {
            let lo = data[i]
            let hi = data[i + 1]
            if lo == 0 && hi == 0 { break }
            if hi != 0 || lo == 0 || lo >= 128 { break }
            result.append(Character(UnicodeScalar(lo)))
            i += 2
        }
        return result
    }

    private static func isBase64Ascii(_ bytes: [UInt8]) -> Bool {
        guard !bytes.isEmpty else { return false }
        for b in bytes {
            let valid = (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || (b >= 48 && b <= 57) ||
                b == 43 || b == 47 || b == 61
            if !valid { return false }
        }
        return true
    }

    private static func lookupEKeyFromDb(dbPath: String, candidates: [String?]) -> String? {
        guard FileManager.default.fileExists(atPath: dbPath) else { return nil }
        var needles: [String] = []
        for item in candidates {
            guard let s = item?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { continue }
            needles.append((s as NSString).lastPathComponent)
            needles.append(s)
        }
        guard !needles.isEmpty else { return nil }

        var db: OpaquePointer?
        guard sqlite3_open_v2(dbPath, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            return nil
        }
        defer { sqlite3_close(db) }

        var tableNames = Set<String>()
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT name FROM sqlite_master WHERE type='table'", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let cStr = sqlite3_column_text(stmt, 0) {
                    tableNames.insert(String(cString: cStr).lowercased())
                }
            }
        }
        sqlite3_finalize(stmt)

        let schemas: [(table: String, pathCol: String, keyCol: String)] = [
            ("audio_file_ekey_table", "file_path", "ekey"),
            ("ekeyfileinfo", "filePath", "eKey"),
            ("p2p_cache_info_table", "file_id", "ekey")
        ]

        for schema in schemas where tableNames.contains(schema.table.lowercased()) {
            let query = "SELECT \(schema.pathCol), \(schema.keyCol) FROM \(schema.table)"
            var qStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, query, -1, &qStmt, nil) == SQLITE_OK {
                while sqlite3_step(qStmt) == SQLITE_ROW {
                    guard let pPtr = sqlite3_column_text(qStmt, 0),
                          let kPtr = sqlite3_column_text(qStmt, 1) else { continue }
                    let pathVal = String(cString: pPtr)
                    let keyVal = String(cString: kPtr).trimmingCharacters(in: .whitespacesAndNewlines)
                    let baseVal = (pathVal as NSString).lastPathComponent
                    for needle in needles {
                        if baseVal.caseInsensitiveCompare(needle) == .orderedSame ||
                           (needle.count >= 8 && pathVal.range(of: needle, options: .caseInsensitive) != nil) {
                            sqlite3_finalize(qStmt)
                            return keyVal
                        }
                    }
                }
            }
            sqlite3_finalize(qStmt)
        }
        return nil
    }

    private static func deriveMasterKey(_ ekeyBytes: [UInt8]) throws -> [UInt8] {
        if ekeyBytes.count > ekeyV2Prefix.count && Array(ekeyBytes.prefix(ekeyV2Prefix.count)) == ekeyV2Prefix {
            let tailStr = String(bytes: ekeyBytes.dropFirst(ekeyV2Prefix.count), encoding: .ascii) ?? ""
            guard let raw = Data(base64Encoded: tailStr) else {
                throw EncryptedAudioDecryptorError.cryptoFailed(Loc.t("EKey v2 Base64 解码失败", "EKey v2 Base64 decoding failed"))
            }
            var step1 = try teaCbcDecrypt([UInt8](raw), key: ekeyV2Key1)
            step1 = try teaCbcDecrypt(step1, key: ekeyV2Key2)
            if let zeroIdx = step1.firstIndex(of: 0) {
                step1 = Array(step1[..<zeroIdx])
            }
            return try deriveEKeyV1(step1)
        }
        return try deriveEKeyV1(ekeyBytes)
    }

    private static func deriveEKeyV1(_ bytes: [UInt8]) throws -> [UInt8] {
        guard let b64 = String(bytes: bytes, encoding: .ascii),
              let decodedData = Data(base64Encoded: b64) else {
            throw EncryptedAudioDecryptorError.cryptoFailed(Loc.t("EKey v1 Base64 解码失败", "EKey v1 Base64 decoding failed"))
        }
        let decoded = [UInt8](decodedData)
        guard decoded.count >= 8 else {
            throw EncryptedAudioDecryptorError.cryptoFailed(Loc.t("EKey v1 解码后不足 8 字节", "Decoded EKey v1 is shorter than 8 bytes"))
        }

        var teaKey = [UInt8](repeating: 0, count: 16)
        for i in 0..<8 {
            teaKey[2 * i] = simpleKey8[i]
            teaKey[2 * i + 1] = decoded[i]
        }

        let tail = try teaCbcDecrypt(Array(decoded.dropFirst(8)), key: teaKey)
        return Array(decoded.prefix(8)) + tail
    }

    private static func teaCbcDecrypt(_ cipher: [UInt8], key: [UInt8]) throws -> [UInt8] {
        guard cipher.count % 8 == 0, cipher.count >= 10 else {
            throw EncryptedAudioDecryptorError.cryptoFailed(
                Loc.t("TEA 密文长度非法: \(cipher.count)", "Invalid TEA ciphertext length: \(cipher.count)")
            )
        }
        let k0 = readUInt32BE(key, offset: 0)
        let k1 = readUInt32BE(key, offset: 4)
        let k2 = readUInt32BE(key, offset: 8)
        let k3 = readUInt32BE(key, offset: 12)

        var prevCipher: UInt64 = 0
        var prevDecrypted: UInt64 = 0
        var out = [UInt8](repeating: 0, count: cipher.count)

        var i = 0
        while i < cipher.count {
            let c = readUInt64BE(cipher, offset: i)
            let d = teaDecryptBlock(c ^ prevDecrypted, k0: k0, k1: k1, k2: k2, k3: k3)
            let p = d ^ prevCipher
            writeUInt64BE(p, into: &out, offset: i)
            prevCipher = c
            prevDecrypted = d
            i += 8
        }

        let padLen = Int(out[0] & 7)
        let start = 1 + padLen + 2
        let end = cipher.count - 7
        for idx in end..<out.count {
            if out[idx] != 0 {
                throw EncryptedAudioDecryptorError.cryptoFailed(Loc.t("TEA 尾部校验失败", "TEA trailer verification failed"))
            }
        }
        guard start <= end else {
            throw EncryptedAudioDecryptorError.cryptoFailed(Loc.t("TEA 填充范围非法", "Invalid TEA padding range"))
        }
        return Array(out[start..<end])
    }

    private static func teaDecryptBlock(_ v: UInt64, k0: UInt32, k1: UInt32, k2: UInt32, k3: UInt32) -> UInt64 {
        var y = UInt32(truncatingIfNeeded: v >> 32)
        var z = UInt32(truncatingIfNeeded: v)
        var sum: UInt32 = 0xE3779B90

        for _ in 0..<16 {
            z &-= ((y &<< 4) &+ k2) ^ (y &+ sum) ^ ((y >> 5) &+ k3)
            y &-= ((z &<< 4) &+ k0) ^ (z &+ sum) ^ ((z >> 5) &+ k1)
            sum &-= 0x9E3779B9
        }
        return (UInt64(y) << 32) | UInt64(z)
    }

    private static func qmc1Transform(data: Data, key: [UInt8], startOffset: Int) -> Data {
        var out = [UInt8](data)
        var off = startOffset
        for i in 0..<out.count {
            let idx = (off > 0x7FFF ? (off % 0x7FFF) : off) % 128
            out[i] ^= key[idx]
            off += 1
        }
        return Data(out)
    }

    private static func decryptMapCipher(payload: Data, key: [UInt8]) -> Data {
        let keyLen = key.count
        var table = [UInt8](repeating: 0, count: 128)
        for i in 0..<128 {
            let j = (i * i + 71214) % keyLen
            let rot = (j + 4) % 8
            let val = UInt32(key[j])
            table[i] = UInt8(((val << rot) | (val >> rot)) & 0xFF)
        }
        return qmc1Transform(data: payload, key: table, startOffset: 0)
    }

    private static func decryptRc4Cipher(payload: Data, key: [UInt8]) -> Data {
        let n = key.count
        var s = [UInt8](repeating: 0, count: n)
        for i in 0..<n {
            s[i] = UInt8(i & 0xFF)
        }

        var j = 0
        for i in 0..<n {
            j = (j + Int(s[i]) + Int(key[i % n])) % n
            s.swapAt(i, j)
        }

        let streamLen = 5632 // 0x1600
        var keyStream = [UInt8](repeating: 0, count: streamLen)
        var a = 0
        var b = 0
        for k in 0..<streamLen {
            a = (a + 1) % n
            b = (b + Int(s[a])) % n
            s.swapAt(a, b)
            keyStream[k] = s[(Int(s[a]) + Int(s[b])) % n]
        }

        var hash: UInt32 = 1
        for byteVal in key where byteVal != 0 {
            let next = hash &* UInt32(byteVal)
            if next == 0 || next <= hash {
                break
            }
            hash = next
        }
        let hashDouble = Double(hash)

        func segmentKey(_ idx: Int, _ keyByte: UInt8) -> Int {
            if keyByte == 0 { return 0 }
            let denom = Int64(idx + 1) * Int64(keyByte)
            return Int((hashDouble / Double(denom)) * 100.0)
        }

        var out = [UInt8](payload)
        let total = out.count
        var pos = 0

        if pos < 128 {
            let firstLen = min(128 - pos, total)
            for k in 0..<firstLen {
                let p = pos + k
                out[k] ^= key[segmentKey(p, key[p % n]) % n]
            }
            pos += firstLen
        }

        var written = pos
        while written < total {
            let segIdx = pos / 5120
            let segOff = pos % 5120
            let skip = segmentKey(segIdx, key[segIdx % n]) & 0x1FF
            let chunk = min(5120 - segOff, total - written)
            for k in 0..<chunk {
                out[written + k] ^= keyStream[skip + segOff + k]
            }
            written += chunk
            pos += chunk
        }

        return Data(out)
    }
}

// MARK: - KGM / VPR Decoder (KuGou Music)

enum KgmDecoder {
    private static let kgmMagic: [UInt8] = [124, 213, 50, 235, 134, 2, 127, 75, 168, 175, 166, 142, 15, 255, 153, 20]
    private static let vprMagic: [UInt8] = [5, 40, 188, 150, 233, 228, 90, 67, 145, 170, 189, 208, 122, 245, 54, 49]
    private static let slotKey: [UInt8] = [108, 44, 47, 39]
    private static let kgmSignature: [UInt8] = [56, 133, 237, 146, 121, 95, 248, 76, 179, 3, 97, 65, 22, 160, 29, 71]
    private static let vprSignature: [UInt8] = [29, 90, 5, 52, 12, 65, 141, 66, 156, 131, 146, 108, 174, 22, 254, 86]

    static func decode(data: Data, fileName: String) throws -> DecodedAudioPayload {
        guard data.count >= 64 else {
            throw EncryptedAudioDecryptorError.fileTooShort(Loc.t("\(fileName): 文件过短", "\(fileName): File too short"))
        }

        let headerMagic = [UInt8](data.prefix(16))
        let isKgm = (headerMagic == kgmMagic)
        let isVpr = (headerMagic == vprMagic)
        guard isKgm || isVpr else {
            throw EncryptedAudioDecryptorError.invalidContainer(
                Loc.t("\(fileName): 不是合法的 KGM/VPR 文件", "\(fileName): Not a valid KGM/VPR file"),
                "kgm"
            )
        }

        let audioOffset = Int(readInt32LE(data, offset: 16))
        let version = Int(readInt32LE(data, offset: 20))
        let slot = Int(readInt32LE(data, offset: 24))

        guard slot == 1 else {
            throw EncryptedAudioDecryptorError.unsupportedVersion(
                Loc.t("\(fileName): 不支持的 KGM 密钥槽位 (\(slot))", "\(fileName): Unsupported KGM key slot (\(slot))"),
                "kgm"
            )
        }
        guard audioOffset > 60, audioOffset < data.count else {
            throw EncryptedAudioDecryptorError.invalidContainer(
                Loc.t("\(fileName): KGM 音频偏移量非法", "\(fileName): Invalid KGM audio offset"),
                "kgm"
            )
        }

        var sig = [UInt8](data.subdata(in: 28..<44))
        let slotData = [UInt8](data.subdata(in: 44..<60))
        var audio = [UInt8](data.subdata(in: audioOffset..<data.count))

        if version == 2 {
            decryptT2(&sig, offset: 0, key: slotKey)
            try verifySignature(sig, isVpr: isVpr, fileName: fileName)
            decryptT2(&audio, offset: 0, key: slotKey)
        } else if version == 3 {
            let (k1, k2) = buildT3Keys(slotKey: slotKey, slotData: slotData)
            decryptT3(&sig, offset: 0, key1: k1, key2: k2)
            try verifySignature(sig, isVpr: isVpr, fileName: fileName)
            decryptT3(&audio, offset: 0, key1: k1, key2: k2)
        } else {
            throw EncryptedAudioDecryptorError.unsupportedVersion(
                Loc.t(
                    "\(fileName): KGM/KGG v\(version) 需客户端密钥库，暂不支持离线解密",
                    "\(fileName): KGM/KGG v\(version) requires a client keystore; offline decryption is not supported"
                ),
                "kgm-v\(version)"
            )
        }

        let audioData = Data(audio)
        let container = EncryptedAudioDecryptor.sniffAudioFormat(audioData.prefix(128))
        return DecodedAudioPayload(
            audioBytes: audioData,
            container: container,
            sourceFormat: "kgm-v\(version)",
            title: nil,
            artist: nil,
            album: nil,
            coverBytes: nil
        )
    }

    private static func verifySignature(_ sig: [UInt8], isVpr: Bool, fileName: String) throws {
        let expected = isVpr ? vprSignature : kgmSignature
        guard sig == expected else {
            throw EncryptedAudioDecryptorError.keyVerificationFailed(
                Loc.t("\(fileName): KGM/VPR 密钥校验失败", "\(fileName): KGM/VPR key verification failed")
            )
        }
    }

    private static func decryptT2(_ buffer: inout [UInt8], offset: Int64, key: [UInt8]) {
        let keyLen = Int64(key.count)
        for i in 0..<buffer.count {
            let b = buffer[i]
            let k = key[Int((offset + Int64(i)) % keyLen)]
            buffer[i] = b ^ (b &<< 4) ^ k
        }
    }

    private static func buildT3Keys(slotKey: [UInt8], slotData: [UInt8]) -> ([UInt8], [UInt8]) {
        let k1 = hashSwap(slotKey)
        var k2 = hashSwap(slotData)
        k2.append(107) // 'k'
        return (k1, k2)
    }

    private static func hashSwap(_ input: [UInt8]) -> [UInt8] {
        var h = Array(Insecure.MD5.hash(data: input))
        var i = 0
        while i < 8 {
            h.swapAt(i, 14 - i)
            h.swapAt(i + 1, 15 - i)
            i += 2
        }
        return h
    }

    private static func decryptT3(_ buffer: inout [UInt8], offset: Int64, key1: [UInt8], key2: [UInt8]) {
        let len1 = Int64(key1.count)
        let len2 = Int64(key2.count)
        for i in 0..<buffer.count {
            let pos = offset + Int64(i)
            let p = UInt8(truncatingIfNeeded: pos ^ (pos >> 8) ^ (pos >> 16) ^ (pos >> 24))
            let k2 = key2[Int(pos % len2)]
            let k1 = key1[Int(pos % len1)]
            let t = buffer[i] ^ k2
            buffer[i] = t ^ (t &<< 4) ^ k1 ^ p
        }
    }
}

// MARK: - KWM Decoder (KuWo Music)

enum KwmDecoder {
    private static let magic: [UInt8] = [121, 101, 101, 108, 105, 111, 110, 45, 107, 117, 119, 111] // "yeelion-kuwo"
    private static let rootKey: [UInt8] = [
        77, 111, 79, 116, 79, 105, 84, 118, 73, 78, 71, 119, 100, 50, 69, 54,
        110, 48, 69, 49, 105, 55, 76, 53, 116, 50, 73, 111, 79, 111, 78, 107
    ] // "MoOtOiTvINGwd2E6n0E1i7L5t2IoOoNk"

    static func decode(data: Data, fileName: String) throws -> DecodedAudioPayload {
        guard data.count >= 1088 else {
            throw EncryptedAudioDecryptorError.fileTooShort(Loc.t("\(fileName): KWM 文件过短", "\(fileName): KWM file too short"))
        }

        var foundKey: [UInt8]? = nil

        // Strategy 1: Header magic "yeelion-kuwo" + uint32le @ offset 24 XOR RootKey
        if [UInt8](data.prefix(magic.count)) == magic {
            let seedVal = readUInt32LE(data, offset: 24)
            let ascii = Array(String(seedVal).utf8)
            if !ascii.isEmpty {
                var candidate = [UInt8](repeating: 0, count: 32)
                for i in 0..<32 {
                    candidate[i] = ascii[i % ascii.count] ^ rootKey[i]
                }
                if probeKey(data: data, key: candidate) != "bin" {
                    foundKey = candidate
                }
            }
        }

        // Strategy 2: Detect identical consecutive 32-byte blocks in payload (silent padding frames)
        if foundKey == nil {
            let payloadLen = data.count - 1024
            let blocks = min(2048, payloadLen / 32)
            if blocks > 1 {
                var prev = data.subdata(in: 1024..<1056)
                for b in 1..<blocks {
                    let start = 1024 + b * 32
                    let cur = data.subdata(in: start..<(start + 32))
                    if cur == prev {
                        let candidate = [UInt8](cur)
                        if probeKey(data: data, key: candidate) != "bin" {
                            foundKey = candidate
                            break
                        }
                    }
                    prev = cur
                }
            }
        }

        // Strategy 3: Probe first 64 blocks of 32 bytes
        if foundKey == nil {
            let payloadLen = data.count - 1024
            let blocks = min(64, payloadLen / 32)
            for b in 0..<blocks {
                let start = 1024 + b * 32
                let candidate = [UInt8](data.subdata(in: start..<(start + 32)))
                if probeKey(data: data, key: candidate) != "bin" {
                    foundKey = candidate
                    break
                }
            }
        }

        guard let key = foundKey else {
            throw EncryptedAudioDecryptorError.keyVerificationFailed(
                Loc.t("\(fileName): 未能识别出有效的 KWM 解密密钥", "\(fileName): Could not identify a valid KWM decryption key")
            )
        }

        let payloadLen = data.count - 1024
        var out = [UInt8](repeating: 0, count: payloadLen)
        for i in 0..<payloadLen {
            out[i] = data[1024 + i] ^ key[i & 31]
        }

        let audioData = Data(out)
        let container = EncryptedAudioDecryptor.sniffAudioFormat(audioData.prefix(256))
        return DecodedAudioPayload(
            audioBytes: audioData,
            container: container,
            sourceFormat: "kwm",
            title: nil,
            artist: nil,
            album: nil,
            coverBytes: nil
        )
    }

    private static func probeKey(data: Data, key: [UInt8]) -> String {
        let len = min(4096, data.count - 1024)
        guard len > 0 else { return "bin" }
        var sample = [UInt8](repeating: 0, count: len)
        for i in 0..<len {
            sample[i] = data[1024 + i] ^ key[i & 31]
        }
        return EncryptedAudioDecryptor.sniffAudioFormat(Data(sample))
    }
}

// MARK: - Little / Big Endian Binary Helpers

private func readInt32LE(_ data: Data, offset: Int) -> Int32 {
    let base = data.startIndex + offset
    var val: Int32 = 0
    _ = withUnsafeMutableBytes(of: &val) { data.copyBytes(to: $0, from: base..<(base + 4)) }
    return Int32(littleEndian: val)
}

private func readUInt32LE(_ data: Data, offset: Int) -> UInt32 {
    let base = data.startIndex + offset
    var val: UInt32 = 0
    _ = withUnsafeMutableBytes(of: &val) { data.copyBytes(to: $0, from: base..<(base + 4)) }
    return UInt32(littleEndian: val)
}

private func readInt32BE(_ data: Data, offset: Int) -> Int32 {
    let base = data.startIndex + offset
    var val: Int32 = 0
    _ = withUnsafeMutableBytes(of: &val) { data.copyBytes(to: $0, from: base..<(base + 4)) }
    return Int32(bigEndian: val)
}

private func readUInt32BE(_ data: [UInt8], offset: Int) -> UInt32 {
    (UInt32(data[offset]) << 24) |
    (UInt32(data[offset + 1]) << 16) |
    (UInt32(data[offset + 2]) << 8) |
    UInt32(data[offset + 3])
}

private func readUInt64BE(_ data: [UInt8], offset: Int) -> UInt64 {
    var v: UInt64 = 0
    for i in 0..<8 {
        v = (v << 8) | UInt64(data[offset + i])
    }
    return v
}

private func writeUInt64BE(_ val: UInt64, into data: inout [UInt8], offset: Int) {
    for i in 0..<8 {
        data[offset + i] = UInt8((val >> ((7 - i) * 8)) & 0xFF)
    }
}
