import Foundation
import AVFoundation

struct ParsedAudioMetadata {
    var title: String
    var artist: String
    var album: String
    var durationSeconds: Double
    var sampleRate: Int
    var artworkData: Data?
}

enum AudioMetadataReader {

    static func parseMetadata(url: URL, includeArtwork: Bool = false) async -> ParsedAudioMetadata {
        let fallbackTitle = url.deletingPathExtension().lastPathComponent
        var title: String?
        var artist: String?
        var album: String?
        var duration: Double = 0
        var sampleRate: Int = 0
        var artwork: Data?

        let ext = url.pathExtension.lowercased()
        if ext == "flac" {
            let flac = parseFlac(url: url, includeArtwork: includeArtwork)
            title = flac.title
            artist = flac.artist
            album = flac.album
            duration = flac.duration
            sampleRate = flac.sampleRate
            artwork = flac.artwork
        } else if ["mp3", "wav", "aiff", "aif"].contains(ext) {
            let id3 = parseId3(url: url, includeArtwork: includeArtwork)
            title = id3.title
            artist = id3.artist
            album = id3.album
            artwork = id3.artwork
        }

        // Fill remaining fields via AVURLAsset (covers M4A, ALAC, AAC, CAF, MP3 duration/SR, etc.)
        if title == nil || artist == nil || album == nil || duration <= 0 || sampleRate <= 0 || (includeArtwork && artwork == nil) {
            let asset = AVURLAsset(url: url)
            if duration <= 0 {
                let d = CMTimeGetSeconds(asset.duration)
                if d.isFinite && d > 0 { duration = d }
            }
            if sampleRate <= 0,
               let audioTrack = asset.tracks(withMediaType: .audio).first,
               let desc = audioTrack.formatDescriptions.first {
                let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc as! CMAudioFormatDescription)
                if let sr = asbd?.pointee.mSampleRate, sr > 0 {
                    sampleRate = Int(sr)
                }
            }
            var metaItems = asset.commonMetadata
            for fmt in [AVMetadataFormat.id3Metadata, AVMetadataFormat.iTunesMetadata] {
                metaItems.append(contentsOf: asset.metadata(forFormat: fmt))
            }
            for item in metaItems {
                if title == nil, (item.commonKey == .commonKeyTitle || item.identifier == .id3MetadataTitleDescription),
                   let v = item.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty {
                    title = v
                } else if artist == nil, (item.commonKey == .commonKeyArtist || item.identifier == .id3MetadataLeadPerformer),
                          let v = item.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty {
                    artist = v
                } else if album == nil, (item.commonKey == .commonKeyAlbumName || item.identifier == .id3MetadataAlbumTitle),
                          let v = item.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty {
                    album = v
                } else if includeArtwork && artwork == nil,
                          (item.commonKey == .commonKeyArtwork || item.identifier == .id3MetadataAttachedPicture || item.identifier == .iTunesMetadataCoverArt) {
                    if let d = item.dataValue, !d.isEmpty {
                        artwork = d
                    } else if let dict = item.value as? [String: Any], let d = dict["data"] as? Data, !d.isEmpty {
                        artwork = d
                    }
                }
            }
        }

        // Filename fallback for untagged files formatted as "Artist - Title"
        if artist == nil, let dashRange = fallbackTitle.range(of: " - ") {
            let candidateArtist = String(fallbackTitle[..<dashRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            let candidateTitle = String(fallbackTitle[dashRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !candidateArtist.isEmpty && !candidateTitle.isEmpty {
                artist = candidateArtist
                if title == nil || title == fallbackTitle {
                    title = candidateTitle
                }
            }
        }

        if includeArtwork && artwork == nil {
            artwork = findSidecarArtwork(near: url)
        }

        return ParsedAudioMetadata(
            title: (title?.isEmpty == false ? title! : fallbackTitle),
            artist: (artist?.isEmpty == false ? artist! : "Unknown Artist"),
            album: (album?.isEmpty == false ? album! : "Unknown Album"),
            durationSeconds: duration,
            sampleRate: sampleRate > 0 ? sampleRate : 44100,
            artworkData: artwork
        )
    }

    static func extractArtwork(url: URL) async -> Data? {
        let ext = url.pathExtension.lowercased()
        if ext == "flac" {
            let flac = parseFlac(url: url, includeArtwork: true)
            if let art = flac.artwork { return art }
        } else if ["mp3", "wav", "aiff", "aif"].contains(ext) {
            let id3 = parseId3(url: url, includeArtwork: true)
            if let art = id3.artwork { return art }
        }
        let asset = AVURLAsset(url: url)
        var items = asset.commonMetadata
        items.append(contentsOf: asset.metadata(forFormat: .iTunesMetadata))
        items.append(contentsOf: asset.metadata(forFormat: .id3Metadata))
        for item in items where item.commonKey == .commonKeyArtwork || item.identifier == .id3MetadataAttachedPicture || item.identifier == .iTunesMetadataCoverArt {
            if let d = item.dataValue, !d.isEmpty { return d }
            if let dict = item.value as? [String: Any], let d = dict["data"] as? Data, !d.isEmpty { return d }
        }
        return findSidecarArtwork(near: url)
    }

    private static func findSidecarArtwork(near url: URL) -> Data? {
        let dir = url.deletingLastPathComponent()
        let base = url.deletingPathExtension().lastPathComponent
        let candidates = [
            "\(base).jpg", "\(base).jpeg", "\(base).png",
            "cover.jpg", "cover.jpeg", "cover.png",
            "Cover.jpg", "Cover.png",
            "folder.jpg", "folder.png", "Folder.jpg",
            "front.jpg", "front.png", "album.jpg", "album.png"
        ]
        for name in candidates {
            let imgURL = dir.appendingPathComponent(name)
            if let data = try? Data(contentsOf: imgURL), data.count > 128 {
                return data
            }
        }
        return nil
    }

    // MARK: - Native FLAC Parser (STREAMINFO + VORBIS_COMMENT + PICTURE)

    private struct RawMeta {
        var title: String?
        var artist: String?
        var album: String?
        var duration: Double = 0
        var sampleRate: Int = 0
        var artwork: Data?
        var lyrics: String?
    }

    private static func parseFlac(url: URL, includeArtwork: Bool) -> RawMeta {
        var out = RawMeta()
        guard let fh = try? FileHandle(forReadingFrom: url) else { return out }
        defer { try? fh.close() }

        guard let magic = try? fh.read(upToCount: 4), magic == Data("fLaC".utf8) else {
            // Some .flac files mistakenly carry an ID3v2 header at byte 0
            return parseId3(url: url, includeArtwork: includeArtwork)
        }

        var artists: [String] = []
        var albumArtist: String?
        var bestPicPriority = 999

        while true {
            guard let hdr = try? fh.read(upToCount: 4), hdr.count == 4 else { break }
            let isLast = (hdr[0] & 0x80) != 0
            let bType = hdr[0] & 0x7F
            let length = (Int(hdr[1]) << 16) | (Int(hdr[2]) << 8) | Int(hdr[3])
            if length < 0 || length > 32 * 1024 * 1024 { break }

            if bType == 0 && length >= 18, let block = try? fh.read(upToCount: length), block.count >= 18 {
                // STREAMINFO: bytes 10..13 contain 20-bit SR + 3-bit ch-1 + 5-bit bps-1 + top 4 bits of totalSamples
                let b10 = UInt64(block[10])
                let b11 = UInt64(block[11])
                let b12 = UInt64(block[12])
                let sr = Int((b10 << 12) | (b11 << 4) | (b12 >> 4))
                let totalHi = UInt64(block[13] & 0x0F)
                let totalLo = (UInt64(block[14]) << 24) | (UInt64(block[15]) << 16) | (UInt64(block[16]) << 8) | UInt64(block[17])
                let totalSamples = (totalHi << 32) | totalLo
                if sr > 0 {
                    out.sampleRate = sr
                    if totalSamples > 0 {
                        out.duration = Double(totalSamples) / Double(sr)
                    }
                }
            } else if bType == 4, let block = try? fh.read(upToCount: length) {
                parseVorbisComments(block: block, title: &out.title, artists: &artists, albumArtist: &albumArtist, album: &out.album, lyrics: &out.lyrics)
            } else if bType == 6 && includeArtwork, let block = try? fh.read(upToCount: length) {
                if let (picType, picData) = parseFlacPicture(block: block) {
                    let prio = (picType == 3) ? 0 : (picType == 0 ? 1 : 2)
                    if prio < bestPicPriority {
                        bestPicPriority = prio
                        out.artwork = picData
                    }
                }
            } else {
                let cur = fh.offsetInFile
                try? fh.seek(toOffset: cur + UInt64(length))
            }

            if isLast { break }
            if !includeArtwork && out.title != nil && !artists.isEmpty && out.album != nil && out.duration > 0 {
                break
            }
        }

        if !artists.isEmpty {
            out.artist = artists.joined(separator: " / ")
        } else if let aa = albumArtist {
            out.artist = aa
        }
        return out
    }

    private static func parseVorbisComments(
        block: Data,
        title: inout String?,
        artists: inout [String],
        albumArtist: inout String?,
        album: inout String?,
        lyrics: inout String?
    ) {
        var off = 0
        func readLE32() -> Int? {
            guard off + 4 <= block.count else { return nil }
            let v = Int(block[off]) | (Int(block[off + 1]) << 8) | (Int(block[off + 2]) << 16) | (Int(block[off + 3]) << 24)
            off += 4
            return v
        }
        guard let vendorLen = readLE32(), vendorLen >= 0, off + vendorLen <= block.count else { return }
        off += vendorLen
        guard let count = readLE32(), count >= 0, count < 4096 else { return }
        for _ in 0..<count {
            guard let slen = readLE32(), slen >= 0, off + slen <= block.count else { break }
            let sdata = block.subdata(in: off..<(off + slen))
            off += slen
            if let str = String(data: sdata, encoding: .utf8),
               let eq = str.firstIndex(of: "=") {
                let key = str[..<eq].uppercased()
                let val = String(str[str.index(after: eq)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !val.isEmpty else { continue }
                switch key {
                case "TITLE":
                    if title == nil { title = val }
                case "ARTIST":
                    if !artists.contains(val) { artists.append(val) }
                case "ALBUMARTIST", "ALBUM ARTIST":
                    if albumArtist == nil { albumArtist = val }
                case "ALBUM":
                    if album == nil { album = val }
                case "LYRICS", "UNSYNCEDLYRICS", "LYRIC", "SYNCEDLYRICS":
                    if lyrics == nil { lyrics = val }
                default:
                    break
                }
            }
        }
    }

    /// Reads embedded lyrics from FLAC Vorbis comments, ID3v2 USLT frames, or AVURLAsset / iTunes metadata.
    static func extractEmbeddedLyrics(url: URL) -> String? {
        let ext = url.pathExtension.lowercased()
        if ext == "flac" {
            let flac = parseFlac(url: url, includeArtwork: false)
            if let lyr = flac.lyrics, !lyr.isEmpty { return lyr }
        } else if ["mp3", "wav", "aiff", "aif"].contains(ext) {
            let id3 = parseId3(url: url, includeArtwork: false)
            if let lyr = id3.lyrics, !lyr.isEmpty { return lyr }
        }
        let asset = AVURLAsset(url: url)
        if let raw = asset.lyrics?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            return raw
        }
        for item in asset.metadata(forFormat: .iTunesMetadata) {
            if item.identifier == .iTunesMetadataLyrics,
               let v = item.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty {
                return v
            }
        }
        return nil
    }

    private static func parseFlacPicture(block: Data) -> (Int, Data)? {
        var off = 0
        func readBE32() -> Int? {
            guard off + 4 <= block.count else { return nil }
            let v = (Int(block[off]) << 24) | (Int(block[off + 1]) << 16) | (Int(block[off + 2]) << 8) | Int(block[off + 3])
            off += 4
            return v
        }
        guard let picType = readBE32(),
              let mimeLen = readBE32(), mimeLen >= 0, off + mimeLen <= block.count else { return nil }
        off += mimeLen
        guard let descLen = readBE32(), descLen >= 0, off + descLen <= block.count else { return nil }
        off += descLen
        // width(4), height(4), depth(4), colors(4)
        guard off + 16 <= block.count else { return nil }
        off += 16
        guard let dataLen = readBE32(), dataLen > 0, off + dataLen <= block.count else { return nil }
        return (picType, block.subdata(in: off..<(off + dataLen)))
    }

    // MARK: - ID3v2 Parser (MP3 / AIFF / WAV ID3)

    private static func parseId3(url: URL, includeArtwork: Bool) -> RawMeta {
        var out = RawMeta()
        guard let fh = try? FileHandle(forReadingFrom: url) else { return out }
        defer { try? fh.close() }

        guard let head = try? fh.read(upToCount: 4096), head.count >= 10 else { return out }
        // Search for "ID3" at byte 0 or inside AIFF/WAV ID3 chunk nearby
        guard head.prefix(3) == Data("ID3".utf8) else { return out }

        let version = Int(head[3])
        let flags = head[5]
        let tagSize = (Int(head[6] & 0x7F) << 21) | (Int(head[7] & 0x7F) << 14) | (Int(head[8] & 0x7F) << 7) | Int(head[9] & 0x7F)
        let cappedSize = min(tagSize, includeArtwork ? 24 * 1024 * 1024 : 512 * 1024)
        try? fh.seek(toOffset: 10)
        guard let body = try? fh.read(upToCount: cappedSize) else { return out }

        var off = 0
        if (flags & 0x40) != 0 && body.count >= 4 { // Extended header
            let extSize = version == 4
                ? ((Int(body[0] & 0x7F) << 21) | (Int(body[1] & 0x7F) << 14) | (Int(body[2] & 0x7F) << 7) | Int(body[3] & 0x7F))
                : ((Int(body[0]) << 24) | (Int(body[1]) << 16) | (Int(body[2]) << 8) | Int(body[3]))
            off = max(0, extSize)
        }

        while off + (version == 2 ? 6 : 10) <= body.count {
            let fid: String
            let fsize: Int
            let hdrLen: Int
            if version == 2 {
                if body[off] == 0 { break }
                fid = String(bytes: body[off..<(off + 3)], encoding: .ascii) ?? ""
                fsize = (Int(body[off + 3]) << 16) | (Int(body[off + 4]) << 8) | Int(body[off + 5])
                hdrLen = 6
            } else {
                if body[off] == 0 { break }
                fid = String(bytes: body[off..<(off + 4)], encoding: .ascii) ?? ""
                if version == 4 {
                    fsize = (Int(body[off + 4] & 0x7F) << 21) | (Int(body[off + 5] & 0x7F) << 14) | (Int(body[off + 6] & 0x7F) << 7) | Int(body[off + 7] & 0x7F)
                } else {
                    fsize = (Int(body[off + 4]) << 24) | (Int(body[off + 5]) << 16) | (Int(body[off + 6]) << 8) | Int(body[off + 7])
                }
                hdrLen = 10
            }
            off += hdrLen
            if fsize <= 0 || off + fsize > body.count { break }
            let frameData = body.subdata(in: off..<(off + fsize))
            off += fsize

            switch fid {
            case "TIT2", "TT2":
                out.title = decodeId3Text(frameData)
            case "TPE1", "TP1":
                out.artist = decodeId3Text(frameData)?.replacingOccurrences(of: "\0", with: " / ")
            case "TALB", "TAL":
                out.album = decodeId3Text(frameData)
            case "TPE2", "TP2":
                if out.artist == nil { out.artist = decodeId3Text(frameData) }
            case "APIC", "PIC":
                if includeArtwork && out.artwork == nil {
                    out.artwork = extractId3Artwork(frameData, isV22: version == 2)
                }
            case "USLT", "ULT":
                if out.lyrics == nil {
                    out.lyrics = decodeUsltFrame(frameData)
                }
            default:
                break
            }
        }
        return out
    }

    private static func decodeUsltFrame(_ data: Data) -> String? {
        // USLT format: encoding(1) + language(3) + content_descriptor(null-terminated) + lyrics_text
        guard data.count > 5 else { return nil }
        let enc = data[0]
        var idx = 4 // skip encoding + 3-byte language code
        if enc == 1 || enc == 2 {
            while idx + 1 < data.count {
                if data[idx] == 0 && data[idx + 1] == 0 {
                    idx += 2
                    break
                }
                idx += 2
            }
        } else {
            while idx < data.count && data[idx] != 0 { idx += 1 }
            idx += 1
        }
        guard idx < data.count else { return nil }
        let payload = data.subdata(in: idx..<data.count)
        let str: String?
        switch enc {
        case 0: str = String(data: payload, encoding: .isoLatin1)
        case 1: str = String(data: payload, encoding: .utf16)
        case 2: str = String(data: payload, encoding: .utf16BigEndian)
        case 3: str = String(data: payload, encoding: .utf8)
        default: str = String(data: payload, encoding: .utf8)
        }
        let trimmed = str?.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0")))
        return trimmed?.isEmpty == false ? trimmed : nil
    }

    private static func decodeId3Text(_ data: Data) -> String? {
        guard data.count >= 2 else { return nil }
        let encByte = data[0]
        let payload = data.subdata(in: 1..<data.count)
        let str: String?
        switch encByte {
        case 0: str = String(data: payload, encoding: .isoLatin1)
        case 1: str = String(data: payload, encoding: .utf16)
        case 2: str = String(data: payload, encoding: .utf16BigEndian)
        case 3: str = String(data: payload, encoding: .utf8)
        default: str = String(data: payload, encoding: .utf8) ?? String(data: payload, encoding: .isoLatin1)
        }
        let cleaned = str?.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0")))
        return cleaned?.isEmpty == false ? cleaned : nil
    }

    private static func extractId3Artwork(_ data: Data, isV22: Bool) -> Data? {
        guard data.count > 12 else { return nil }
        let enc = data[0]
        var idx = 1
        if isV22 {
            idx += 3 // image format e.g. JPG/PNG
        } else {
            while idx < data.count && data[idx] != 0 { idx += 1 }
            idx += 1 // skip null terminator after MIME
        }
        guard idx < data.count else { return nil }
        idx += 1 // skip picture type byte
        // Skip description string
        if enc == 1 || enc == 2 {
            while idx + 1 < data.count {
                if data[idx] == 0 && data[idx + 1] == 0 {
                    idx += 2
                    break
                }
                idx += 2
            }
        } else {
            while idx < data.count && data[idx] != 0 { idx += 1 }
            idx += 1
        }
        guard idx < data.count else { return nil }
        let pic = data.subdata(in: idx..<data.count)
        return pic.count > 64 ? pic : nil
    }
}
