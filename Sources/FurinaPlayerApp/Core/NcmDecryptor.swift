import Foundation
import CommonCrypto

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

enum NcmDecryptor {
    private static let coreKey: [UInt8] = [
        0x68, 0x7A, 0x48, 0x52, 0x41, 0x6D, 0x73, 0x6F,
        0x35, 0x6B, 0x49, 0x6E, 0x62, 0x61, 0x78, 0x57
    ]

    static func decryptNcm(at sourceURL: URL, toDirectory destDir: URL) throws -> URL {
        let data = try Data(contentsOf: sourceURL)
        guard data.count > 16 else { throw NcmDecryptorError.invalidHeader }

        // Magic: "CTENFDAM"
        let magic = [UInt8](data.subdata(in: 0..<8))
        guard magic == [0x43, 0x54, 0x45, 0x4E, 0x46, 0x44, 0x41, 0x4D] else {
            throw NcmDecryptorError.invalidHeader
        }

        var offset = 10 // skip 8-byte magic + 2-byte gap
        let keyLen = Int(readUInt32LE(data, offset: offset))
        offset += 4
        guard offset + keyLen <= data.count else { throw NcmDecryptorError.invalidHeader }

        var encryptedKey = [UInt8](data.subdata(in: offset..<(offset + keyLen)))
        for i in 0..<encryptedKey.count {
            encryptedKey[i] ^= 0x64
        }
        offset += keyLen

        let decryptedKey = try aes128EcbDecrypt(data: encryptedKey, key: coreKey)
        // Strip "neteasecloudmusic" (17 bytes)
        guard decryptedKey.count > 17 else { throw NcmDecryptorError.aesFailed }
        let rc4Key = Array(decryptedKey.dropFirst(17))

        // Build RC4 keybox
        var keyBox = [UInt8](0...255)
        var c = 0
        var lastByte = 0
        var keyOffset = 0
        for i in 0..<256 {
            let swap = Int(keyBox[i])
            c = (swap + lastByte + Int(rc4Key[keyOffset])) & 0xFF
            keyOffset = (keyOffset + 1) % rc4Key.count
            keyBox[i] = keyBox[c]
            keyBox[c] = UInt8(swap)
            lastByte = c
        }

        // Skip metadata JSON
        guard offset + 4 <= data.count else { throw NcmDecryptorError.invalidHeader }
        let metaLen = Int(readUInt32LE(data, offset: offset))
        offset += 4 + metaLen

        // Skip CRC (4 bytes) + gap (5 bytes) + image size (4 bytes) + image payload
        guard offset + 9 <= data.count else { throw NcmDecryptorError.invalidHeader }
        offset += 9
        guard offset + 4 <= data.count else { throw NcmDecryptorError.invalidHeader }
        let imgLen = Int(readUInt32LE(data, offset: offset))
        offset += 4 + imgLen

        guard offset < data.count else { throw NcmDecryptorError.emptyAudioData }
        var audioBytes = [UInt8](data.subdata(in: offset..<data.count))
        for i in 0..<audioBytes.count {
            let j = (i + 1) & 0xFF
            let k1 = Int(keyBox[j])
            let k2 = Int(keyBox[(j + k1) & 0xFF])
            audioBytes[i] ^= keyBox[(k1 + k2) & 0xFF]
        }

        let isFlac = audioBytes.count >= 4 &&
            audioBytes[0] == 0x66 && audioBytes[1] == 0x4C && audioBytes[2] == 0x61 && audioBytes[3] == 0x43
        let ext = isFlac ? "flac" : "mp3"
        let outURL = destDir.appendingPathComponent(sourceURL.deletingPathExtension().lastPathComponent).appendingPathExtension(ext)
        try Data(audioBytes).write(to: outURL, options: .atomic)
        return outURL
    }

    static func locateFfmpeg() -> String? {
        let candidates = [
            (NSHomeDirectory() as NSString).appendingPathComponent(".local/ffmpeg/bin/ffmpeg"),
            "/opt/homebrew/bin/ffmpeg",
            "/usr/local/bin/ffmpeg"
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static func readUInt32LE(_ data: Data, offset: Int) -> UInt32 {
        var val: UInt32 = 0
        _ = withUnsafeMutableBytes(of: &val) { data.copyBytes(to: $0, from: offset..<(offset + 4)) }
        return UInt32(littleEndian: val)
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
