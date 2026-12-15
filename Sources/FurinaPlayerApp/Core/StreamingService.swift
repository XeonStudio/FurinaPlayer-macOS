import Foundation
import AppKit
import SwiftUI
import CoreImage
import CryptoKit
import WebKit

struct StreamingPlaylistSummary: Identifiable, Hashable, Sendable {
    let id: String
    let provider: String // "netease", "qqmusic", "bilibili"
    let title: String
    let trackCount: Int
    let coverURLString: String?
    let creator: String
    let isOwned: Bool
}

enum StreamingSearchCategory: String, CaseIterable, Identifiable, Sendable {
    case songs = "歌曲"
    case albums = "专辑"
    case artists = "艺术家"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .songs: return Loc.t("歌曲", "Songs")
        case .albums: return Loc.t("专辑", "Albums")
        case .artists: return Loc.t("艺术家", "Artists")
        }
    }
}

struct StreamingAlbumItem: Identifiable, Hashable, Sendable {
    let id: String
    let provider: String // "netease", "qqmusic", "bilibili", "itunes"
    let albumId: String
    let title: String
    let artist: String
    let artistId: String?
    let coverURLString: String?
    let trackCount: Int
    let releaseDate: String
    let company: String
}

struct StreamingArtistItem: Identifiable, Hashable, Sendable {
    let id: String
    let provider: String // "netease", "qqmusic", "bilibili", "itunes"
    let artistId: String
    let name: String
    let avatarURLString: String?
    let albumCount: Int
    let trackCount: Int
    let alias: String
}

struct StreamingAlbumDetail: Hashable {
    let album: StreamingAlbumItem
    let description: String
    let tracks: [TrackItem]
}

struct StreamingArtistDetail: Hashable {
    let artist: StreamingArtistItem
    let briefDesc: String
    let hotTracks: [TrackItem]
    let albums: [StreamingAlbumItem]
}

enum StreamingQrHelpers {
    static func renderQRCode(from text: String) -> NSImage? {
        guard let data = text.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let ciImg = filter.outputImage else { return nil }
        let scaled = ciImg.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        let rep = NSCIImageRep(ciImage: scaled)
        let img = NSImage(size: rep.size)
        img.addRepresentation(rep)
        return img
    }
}

final class StreamingAccountClient {
    static let shared = StreamingAccountClient()
    private init() {}

    private let desktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
    private let downloadLock = NSLock()
    private var inFlightDownloads: [String: Task<URL?, Never>] = [:]
    private var cachedBilibiliBuvid3: String?
    private let remoteImageCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 240
        return cache
    }()
    private static let streamCacheExtensions = ["flac", "mp3", "m4a", "aac", "wav", "ogg"]
    private static let maxStreamCacheBytes: Int64 = 512 * 1024 * 1024

    // MARK: - NetEase QR API (Direct unikey + WebKit backup)

    func startNeteaseQr() async -> (unikey: String, qrURL: String)? {
        guard let url = URL(string: "https://music.163.com/api/login/qrcode/unikey?type=1") else { return nil }
        var req = URLRequest(url: url)
        req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let unikey = obj["unikey"] as? String, !unikey.isEmpty else {
            return nil
        }
        return (unikey, "https://music.163.com/login?codekey=\(unikey)")
    }

    func pollNeteaseQr(unikey: String) async -> (code: Int, message: String, cookie: String?) {
        guard let encodedKey = unikey.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://music.163.com/api/login/qrcode/client/login?key=\(encodedKey)&type=1") else {
            return (-1, Loc.t("无效二维码 Key", "Invalid QR code key"), nil)
        }
        var req = URLRequest(url: url)
        req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return (-1, Loc.t("网络轮询失败", "Network polling failed"), nil)
        }
        let code = (obj["code"] as? NSNumber)?.intValue ?? -1
        let msg = obj["message"] as? String ?? ""
        var cookieStr: String?
        if let rawCookie = obj["cookie"] as? String, rawCookie.contains("MUSIC_U=") {
            cookieStr = rawCookie
        } else if let httpResp = resp as? HTTPURLResponse,
                  let fields = httpResp.allHeaderFields as? [String: String],
                  let rUrl = httpResp.url {
            let cookies = HTTPCookie.cookies(withResponseHeaderFields: fields, for: rUrl)
            if cookies.contains(where: { $0.name == "MUSIC_U" }) {
                cookieStr = cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
            }
        }
        return (code, msg, cookieStr)
    }

    func fetchNeteaseProfile(cookie: String) async -> (uid: String, nickname: String)? {
        guard !cookie.isEmpty,
              let url = URL(string: "https://music.163.com/api/nuser/account/get") else { return nil }
        var req = URLRequest(url: url)
        req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        req.setValue(cookie, forHTTPHeaderField: "Cookie")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let acc = obj["account"] as? [String: Any],
              let uidNum = acc["id"] as? NSNumber else { return nil }
        let profile = obj["profile"] as? [String: Any]
        let nick = (profile?["nickname"] as? String) ?? Loc.t("网易云用户 \(uidNum.stringValue)", "NetEase User \(uidNum.stringValue)")
        return (uidNum.stringValue, nick)
    }

    func fetchNeteaseUserPlaylists(uid: String, cookie: String) async -> [StreamingPlaylistSummary] {
        guard !uid.isEmpty,
              let url = URL(string: "https://music.163.com/api/user/playlist?uid=\(uid)&limit=200&offset=0&includeVideo=false") else {
            return []
        }
        var req = URLRequest(url: url)
        req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = obj["playlist"] as? [[String: Any]] else { return [] }

        return arr.compactMap { row in
            guard let idNum = row["id"] as? NSNumber,
                  let name = row["name"] as? String else { return nil }
            let count = (row["trackCount"] as? NSNumber)?.intValue ?? 0
            let cover = (row["coverImgUrl"] as? String)?.replacingOccurrences(of: "http://", with: "https://")
            let creatorObj = row["creator"] as? [String: Any]
            let creatorId = (creatorObj?["userId"] as? NSNumber)?.stringValue ?? ""
            let creatorName = creatorObj?["nickname"] as? String ?? ""
            return StreamingPlaylistSummary(
                id: idNum.stringValue,
                provider: "netease",
                title: name,
                trackCount: count,
                coverURLString: cover,
                creator: creatorName,
                isOwned: creatorId == uid
            )
        }
    }

    func fetchNeteasePlaylistTracks(playlistId: String, cookie: String) async -> [TrackItem] {
        guard let url = URL(string: "https://music.163.com/api/v6/playlist/detail?id=\(playlistId)&n=200") else { return [] }
        var req = URLRequest(url: url)
        req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let pl = obj["playlist"] as? [String: Any] else { return [] }

        var rawSongs = pl["tracks"] as? [[String: Any]] ?? []
        if rawSongs.isEmpty, let trackIds = pl["trackIds"] as? [[String: Any]], !trackIds.isEmpty {
            let ids = trackIds.prefix(100).compactMap { ($0["id"] as? NSNumber)?.stringValue }
            if !ids.isEmpty {
                rawSongs = await fetchNeteaseSongDetails(ids: ids, cookie: cookie)
            }
        }
        return rawSongs.compactMap { mapNeteaseSong($0) }
    }

    private func fetchNeteaseSongDetails(ids: [String], cookie: String) async -> [[String: Any]] {
        let jsonIds = "[" + ids.map { "{\"id\":\($0)}" }.joined(separator: ",") + "]"
        guard let encoded = jsonIds.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://music.163.com/api/v3/song/detail?c=\(encoded)") else { return [] }
        var req = URLRequest(url: url)
        req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let songs = obj["songs"] as? [[String: Any]] else { return [] }
        return songs
    }

    func resolveNeteasePlayURL(songId: String, level: String, cookie: String) async -> String {
        if !cookie.isEmpty,
           let url = URL(string: "https://music.163.com/api/song/enhance/player/url/v1?ids=[\(songId)]&level=\(level)&encodeType=flac") {
            var req = URLRequest(url: url)
            req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
            req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
            req.setValue(cookie, forHTTPHeaderField: "Cookie")
            if let (data, _) = try? await URLSession.shared.data(for: req),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let arr = obj["data"] as? [[String: Any]],
               let u = arr.first?["url"] as? String, !u.isEmpty {
                return u.replacingOccurrences(of: "http://", with: "https://")
            }
        }
        return "https://music.163.com/song/media/outer/url?id=\(songId).mp3"
    }

    private func mapNeteaseSong(
        _ s: [String: Any],
        fallbackAlbumName: String? = nil,
        fallbackCoverURL: String? = nil
    ) -> TrackItem? {
        guard let idNum = s["id"] as? NSNumber else { return nil }
        let sid = idNum.stringValue
        let name = s["name"] as? String ?? "Unknown"
        let ar = (s["ar"] as? [[String: Any]]) ?? (s["artists"] as? [[String: Any]]) ?? []
        let artist = ar.compactMap { $0["name"] as? String }.joined(separator: " / ")
        let al = (s["al"] as? [String: Any]) ?? (s["album"] as? [String: Any]) ?? [:]
        let rawAlbum = (al["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let album = rawAlbum.isEmpty ? (fallbackAlbumName ?? "") : rawAlbum
        let rawCover = (al["picUrl"] as? String).flatMap { $0.isEmpty ? nil : $0.replacingOccurrences(of: "http://", with: "https://") + "?param=400y400" }
        let cover = rawCover ?? fallbackCoverURL
        let durMs = (s["dt"] as? NSNumber)?.doubleValue ?? (s["duration"] as? NSNumber)?.doubleValue ?? 0
        return TrackItem(
            id: "ncm:\(sid)",
            filePath: "https://music.163.com/song/media/outer/url?id=\(sid).mp3",
            title: name,
            artist: artist.isEmpty ? "Unknown" : artist,
            album: album,
            durationSeconds: durMs / 1000.0,
            sampleRate: 44100,
            format: "NCM",
            artworkData: nil,
            isFavorite: false,
            playCount: 0,
            addedAt: Date().timeIntervalSince1970,
            isStreaming: true,
            providerName: "netease",
            providerTrackId: sid,
            artworkURLString: cover,
            remoteStreamURLString: "https://music.163.com/song/media/outer/url?id=\(sid).mp3"
        )
    }

    // MARK: - QQ Music User Playlists & Detail

    static func extractQqUin(from cookie: String) -> String {
        for part in cookie.components(separatedBy: ";") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            for prefix in ["uin=", "p_uin=", "wxuin="] where trimmed.hasPrefix(prefix) {
                let raw = String(trimmed.dropFirst(prefix.count))
                let digits = raw.filter(\.isNumber)
                if !digits.isEmpty { return digits }
            }
        }
        return ""
    }

    static func qqGtk(from cookie: String) -> Int {
        var skey = ""
        for part in cookie.components(separatedBy: ";") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            for keyName in ["qqmusic_key=", "qm_keyst=", "music_key=", "p_skey=", "skey="] where trimmed.hasPrefix(keyName) {
                let raw = String(trimmed.dropFirst(keyName.count))
                skey = raw.removingPercentEncoding ?? raw
                break
            }
            if !skey.isEmpty { break }
        }
        // QQ Music g_tk hash mimics JS 32-bit bitwise accumulation (`hash += (hash << 5) + ch`).
        // Use wrapping 32-bit arithmetic so long qqmusic_key/p_skey tokens never trigger Swift arithmetic overflow.
        var hash: UInt32 = 5381
        for unit in skey.utf16 {
            hash = hash &+ (hash &<< 5) &+ UInt32(unit)
        }
        return Int(hash & 0x7FFF_FFFF)
    }

    static func qqGuid(from cookie: String, uin: String) -> String {
        for part in cookie.components(separatedBy: ";") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            for keyName in ["pgv_pvid=", "qqmusic_guid=", "guid="] where trimmed.hasPrefix(keyName) {
                let digits = String(trimmed.dropFirst(keyName.count)).filter(\.isNumber)
                if !digits.isEmpty { return digits }
            }
        }
        let seed = (uin.isEmpty || uin == "0") ? (cookie.isEmpty ? "qqmusic" : cookie) : uin
        var hash: UInt32 = 2166136261
        for byte in seed.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16777619
        }
        return String(100_000_000 + Int(hash % 900_000_000))
    }

    func fetchQqSongDetail(songMid: String, cookie: String) async -> (songMid: String, mediaMid: String, duration: Double, albumMid: String)? {
        let keyName = songMid.allSatisfy(\.isNumber) ? "songid" : "songmid"
        guard let encoded = songMid.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://c.y.qq.com/v8/fcg-bin/fcg_play_single_song.fcg?\(keyName)=\(encoded)&tpl=yqq_song_detail&format=json") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        req.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        req.setValue("https://y.qq.com", forHTTPHeaderField: "Origin")
        req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = obj["data"] as? [[String: Any]],
              let song = list.first else { return nil }

        let fileObj = song["file"] as? [String: Any] ?? [:]
        let resolvedMid = (song["mid"] as? String) ?? (song["songmid"] as? String) ?? songMid
        let mediaMid = (fileObj["media_mid"] as? String)
            ?? (fileObj["mediaMid"] as? String)
            ?? (fileObj["strMediaMid"] as? String)
            ?? resolvedMid
        let albumObj = song["album"] as? [String: Any] ?? [:]
        let albumMid = (albumObj["mid"] as? String) ?? (song["albummid"] as? String) ?? ""
        let interval = (song["interval"] as? NSNumber)?.doubleValue ?? 0
        return (resolvedMid, mediaMid, interval, albumMid)
    }

    func searchQqMusic(query: String, cookie: String) async -> [TrackItem] {
        let uin = Self.extractQqUin(from: cookie)
        let uinNum = uin.isEmpty ? "0" : uin
        let bodyObj: [String: Any] = [
            "comm": [
                "cv": 4747474,
                "ct": 24,
                "format": "json",
                "inCharset": "utf-8",
                "outCharset": "utf-8",
                "notice": 0,
                "platform": "yqq.json",
                "needNewCode": 1,
                "uin": uinNum,
                "g_tk": Self.qqGtk(from: cookie)
            ],
            "req_1": [
                "module": "music.search.SearchCgiService",
                "method": "DoSearchForQQMusicDesktop",
                "param": [
                    "query": query,
                    "page_num": 1,
                    "num_per_page": 25,
                    "search_type": 0
                ]
            ]
        ]
        if let url = URL(string: "https://u.y.qq.com/cgi-bin/musicu.fcg"),
           let bodyData = try? JSONSerialization.data(withJSONObject: bodyObj) {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.httpBody = bodyData
            req.timeoutInterval = 10
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
            req.setValue("https://y.qq.com", forHTTPHeaderField: "Origin")
            req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
            if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
            if let (data, _) = try? await URLSession.shared.data(for: req),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let r1 = obj["req_1"] as? [String: Any],
               let d = r1["data"] as? [String: Any],
               let body = d["body"] as? [String: Any],
               let song = body["song"] as? [String: Any],
               let list = song["list"] as? [[String: Any]], !list.isEmpty {
                let parsed = list.compactMap { Self.mapQqSearchRecord($0) }
                if !parsed.isEmpty { return parsed }
            }
        }

        // Unauthenticated QQ Music SearchCgiService may return empty list; fall back to Smartbox + fcg_play_single_song detail
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let sbUrl = URL(string: "https://c.y.qq.com/splcloud/fcgi-bin/smartbox_new.fcg?key=\(encoded)&format=json&inCharset=utf-8&outCharset=utf-8") else {
            return []
        }
        var sbReq = URLRequest(url: sbUrl)
        sbReq.timeoutInterval = 10
        sbReq.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        sbReq.setValue("https://y.qq.com", forHTTPHeaderField: "Origin")
        sbReq.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        if !cookie.isEmpty { sbReq.setValue(cookie, forHTTPHeaderField: "Cookie") }
        guard let (sbData, _) = try? await URLSession.shared.data(for: sbReq),
              let sbObj = try? JSONSerialization.jsonObject(with: sbData) as? [String: Any],
              let sbPayload = sbObj["data"] as? [String: Any],
              let songBox = sbPayload["song"] as? [String: Any],
              let items = songBox["itemlist"] as? [[String: Any]] else {
            return []
        }

        var tracks: [TrackItem] = []
        for item in items {
            guard let mid = item["mid"] as? String, !mid.isEmpty,
                  let name = item["name"] as? String else { continue }
            let singer = (item["singer"] as? String) ?? "Unknown"
            let detail = await fetchQqSongDetail(songMid: mid, cookie: cookie)
            let albumMid = detail?.albumMid ?? ""
            let cover = albumMid.isEmpty ? nil : "https://y.gtimg.cn/music/photo_new/T002R300x300M000\(albumMid).jpg"
            tracks.append(TrackItem(
                id: "qq:\(mid)",
                filePath: "https://y.qq.com/n/ryqq/songDetail/\(mid)",
                title: name,
                artist: singer.isEmpty ? "Unknown" : singer,
                album: Loc.t("QQ 音乐", "QQ Music"),
                durationSeconds: detail?.duration ?? 0,
                sampleRate: 44100,
                format: "QQ",
                artworkData: nil,
                isFavorite: false,
                playCount: 0,
                addedAt: Date().timeIntervalSince1970,
                isStreaming: true,
                providerName: "qqmusic",
                providerTrackId: mid,
                artworkURLString: cover,
                remoteStreamURLString: nil
            ))
        }
        return tracks
    }

    private static func mapQqSearchRecord(_ row: [String: Any]) -> TrackItem? {
        let mid = (row["mid"] as? String) ?? (row["songmid"] as? String) ?? ""
        let title = (row["name"] as? String) ?? (row["title"] as? String) ?? (row["songname"] as? String) ?? ""
        guard !mid.isEmpty, !title.isEmpty else { return nil }
        let singers = (row["singer"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }.joined(separator: " / ")
        let albumObj = row["album"] as? [String: Any] ?? [:]
        let albumName = (albumObj["name"] as? String) ?? (row["albumname"] as? String) ?? ""
        let albumMid = (albumObj["mid"] as? String) ?? (row["albummid"] as? String) ?? ""
        let cover = albumMid.isEmpty ? nil : "https://y.gtimg.cn/music/photo_new/T002R300x300M000\(albumMid).jpg"
        let interval = (row["interval"] as? NSNumber)?.doubleValue ?? (row["duration"] as? NSNumber)?.doubleValue ?? 0
        return TrackItem(
            id: "qq:\(mid)",
            filePath: "https://y.qq.com/n/ryqq/songDetail/\(mid)",
            title: title,
            artist: singers.isEmpty ? "Unknown" : singers,
            album: albumName,
            durationSeconds: interval,
            sampleRate: 44100,
            format: "QQ",
            artworkData: nil,
            isFavorite: false,
            playCount: 0,
            addedAt: Date().timeIntervalSince1970,
            isStreaming: true,
            providerName: "qqmusic",
            providerTrackId: mid,
            artworkURLString: cover,
            remoteStreamURLString: nil
        )
    }

    func fetchBilibiliBuvid3() async -> String? {
        if let cached = cachedBilibiliBuvid3, !cached.isEmpty {
            return cached
        }
        guard let url = URL(string: "https://api.bilibili.com/x/frontend/finger/spi") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
        req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = obj["data"] as? [String: Any],
              let b3 = d["b_3"] as? String, !b3.isEmpty else {
            return nil
        }
        cachedBilibiliBuvid3 = b3
        return b3
    }

    private func effectiveBilibiliCookie(userCookie: String) async -> String {
        let trimmed = userCookie.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            if trimmed.contains("buvid3=") { return trimmed }
            if let b3 = await fetchBilibiliBuvid3() {
                return "\(trimmed); buvid3=\(b3)"
            }
            return trimmed
        }
        if let b3 = await fetchBilibiliBuvid3() {
            return "buvid3=\(b3)"
        }
        return ""
    }

    func searchBilibili(query: String, cookie: String) async -> [TrackItem] {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://api.bilibili.com/x/web-interface/search/type?search_type=video&keyword=\(encoded)&page=1&page_size=25") else {
            return []
        }
        let effCookie = await effectiveBilibiliCookie(userCookie: cookie)
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue("https://search.bilibili.com/video?keyword=\(encoded)", forHTTPHeaderField: "Referer")
        req.setValue("https://www.bilibili.com", forHTTPHeaderField: "Origin")
        req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        if !effCookie.isEmpty { req.setValue(effCookie, forHTTPHeaderField: "Cookie") }
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (obj["code"] as? NSNumber)?.intValue == 0,
              let d = obj["data"] as? [String: Any],
              let result = d["result"] as? [[String: Any]] else {
            return []
        }
        return result.compactMap { row -> TrackItem? in
            guard let bvid = row["bvid"] as? String, !bvid.isEmpty,
                  let rawTitle = row["title"] as? String else { return nil }
            let cleanTitle = Self.stripHtmlTags(rawTitle)
            guard !cleanTitle.isEmpty else { return nil }
            let author = Self.stripHtmlTags(row["author"] as? String ?? "Bilibili UP")
            var pic = (row["pic"] as? String ?? "")
            if pic.hasPrefix("//") { pic = "https:" + pic }
            pic = pic.replacingOccurrences(of: "http://", with: "https://")
            let dur = Self.parseColonDuration(row["duration"])
            return TrackItem(
                id: "bili:\(bvid)",
                filePath: "https://www.bilibili.com/video/\(bvid)",
                title: cleanTitle,
                artist: author.isEmpty ? "Bilibili UP" : author,
                album: Loc.t("Bilibili 音频", "Bilibili Audio"),
                durationSeconds: dur,
                sampleRate: 48000,
                format: "BILI",
                artworkData: nil,
                isFavorite: false,
                playCount: 0,
                addedAt: Date().timeIntervalSince1970,
                isStreaming: true,
                providerName: "bilibili",
                providerTrackId: bvid,
                artworkURLString: pic.isEmpty ? nil : pic,
                remoteStreamURLString: nil
            )
        }
    }

    private static func stripHtmlTags(_ text: String) -> String {
        text
            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parseColonDuration(_ raw: Any?) -> Double {
        if let n = raw as? NSNumber { return n.doubleValue }
        guard let str = raw as? String else { return 0 }
        let parts = str.split(separator: ":").compactMap { Double($0) }
        guard !parts.isEmpty else { return 0 }
        return parts.reduce(0.0) { $0 * 60.0 + $1 }
    }

    func fetchQqUserPlaylists(cookie: String) async -> [StreamingPlaylistSummary] {
        let uin = Self.extractQqUin(from: cookie)
        guard !uin.isEmpty,
              let url = URL(string: "https://c.y.qq.com/rsc/fcgi-bin/fcg_user_created_diss?hostuin=\(uin)&sin=0&size=50&format=json&inCharset=utf8&outCharset=utf-8") else {
            return []
        }
        var req = URLRequest(url: url)
        req.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        req.setValue(cookie, forHTTPHeaderField: "Cookie")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = obj["data"] as? [String: Any],
              let list = d["disslist"] as? [[String: Any]] else { return [] }

        return list.compactMap { row in
            let tid = (row["tid"] as? NSNumber)?.stringValue ?? (row["tid"] as? String) ?? ""
            guard !tid.isEmpty, tid != "0",
                  let name = row["diss_name"] as? String else { return nil }
            let count = (row["song_cnt"] as? NSNumber)?.intValue ?? 0
            let cover = (row["diss_cover"] as? String)?.replacingOccurrences(of: "http://", with: "https://")
            return StreamingPlaylistSummary(
                id: tid,
                provider: "qqmusic",
                title: name,
                trackCount: count,
                coverURLString: cover,
                creator: uin,
                isOwned: true
            )
        }
    }

    func fetchQqPlaylistTracks(dissId: String, cookie: String) async -> [TrackItem] {
        guard let url = URL(string: "https://c.y.qq.com/qzone/fcg-bin/fcg_ucc_getcdinfo_byids_cp.fcg?type=1&json=1&utf8=1&onlysong=0&disstid=\(dissId)&format=json") else {
            return []
        }
        var req = URLRequest(url: url)
        req.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cdlist = obj["cdlist"] as? [[String: Any]],
              let songs = cdlist.first?["songlist"] as? [[String: Any]] else { return [] }

        return songs.compactMap { row in
            guard let mid = row["songmid"] as? String,
                  let title = row["songname"] as? String else { return nil }
            let singers = (row["singer"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }.joined(separator: " / ")
            let album = row["albumname"] as? String ?? ""
            let albummid = row["albummid"] as? String ?? ""
            let cover = albummid.isEmpty ? nil : "https://y.gtimg.cn/music/photo_new/T002R300x300M000\(albummid).jpg"
            let interval = (row["interval"] as? NSNumber)?.doubleValue ?? 0
            return TrackItem(
                id: "qq:\(mid)",
                filePath: "https://y.qq.com/n/ryqq/songDetail/\(mid)",
                title: title,
                artist: singers.isEmpty ? "Unknown" : singers,
                album: album,
                durationSeconds: interval,
                sampleRate: 44100,
                format: "QQ",
                artworkData: nil,
                isFavorite: false,
                playCount: 0,
                addedAt: Date().timeIntervalSince1970,
                isStreaming: true,
                providerName: "qqmusic",
                providerTrackId: mid,
                artworkURLString: cover,
                remoteStreamURLString: nil
            )
        }
    }

    // MARK: - Bilibili Native QR + Favorite Folders

    func startBilibiliQr() async -> (qrKey: String, qrURL: String)? {
        guard let url = URL(string: "https://passport.bilibili.com/x/passport-login/web/qrcode/generate") else { return nil }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = obj["data"] as? [String: Any],
              let qrKey = d["qrcode_key"] as? String,
              let qrUrl = d["url"] as? String else { return nil }
        return (qrKey, qrUrl)
    }

    func pollBilibiliQr(qrKey: String) async -> (code: Int, message: String, cookie: String?, uid: String?) {
        guard let url = URL(string: "https://passport.bilibili.com/x/passport-login/web/qrcode/poll?qrcode_key=\(qrKey)") else {
            return (-1, Loc.t("无效 Key", "Invalid QR key"), nil, nil)
        }
        guard let (data, resp) = try? await URLSession.shared.data(from: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = obj["data"] as? [String: Any] else {
            return (-1, Loc.t("轮询失败", "Polling failed"), nil, nil)
        }
        let code = (d["code"] as? NSNumber)?.intValue ?? -1
        let msg = d["message"] as? String ?? ""
        var cookieStr: String?
        var uid: String?
        if code == 0, let httpResp = resp as? HTTPURLResponse,
           let fields = httpResp.allHeaderFields as? [String: String],
           let rUrl = httpResp.url {
            let cookies = HTTPCookie.cookies(withResponseHeaderFields: fields, for: rUrl)
            if !cookies.isEmpty {
                cookieStr = cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                uid = cookies.first(where: { $0.name == "DedeUserID" })?.value
            }
        }
        return (code, msg, cookieStr, uid)
    }

    func fetchBilibiliUserFolders(uid: String, cookie: String) async -> [StreamingPlaylistSummary] {
        guard !uid.isEmpty,
              let url = URL(string: "https://api.bilibili.com/x/v3/fav/folder/created/list-all?up_mid=\(uid)") else { return [] }
        var req = URLRequest(url: url)
        req.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
        req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = obj["data"] as? [String: Any],
              let list = d["list"] as? [[String: Any]] else { return [] }
        return list.compactMap { row in
            guard let idNum = row["id"] as? NSNumber,
                  let title = row["title"] as? String else { return nil }
            let count = (row["media_count"] as? NSNumber)?.intValue ?? 0
            return StreamingPlaylistSummary(
                id: idNum.stringValue,
                provider: "bilibili",
                title: title,
                trackCount: count,
                coverURLString: nil,
                creator: Loc.t("Bilibili 收藏夹", "Bilibili Favorites"),
                isOwned: true
            )
        }
    }

    func fetchBilibiliFolderTracks(mediaId: String, cookie: String) async -> [TrackItem] {
        guard let url = URL(string: "https://api.bilibili.com/x/v3/fav/resource/list?media_id=\(mediaId)&pn=1&ps=40") else { return [] }
        var req = URLRequest(url: url)
        req.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
        req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = obj["data"] as? [String: Any],
              let medias = d["medias"] as? [[String: Any]] else { return [] }
        return medias.compactMap { row in
            guard let bvid = row["bvid"] as? String,
                  let title = row["title"] as? String else { return nil }
            let upper = (row["upper"] as? [String: Any])?["name"] as? String ?? "Bilibili UP"
            let cover = (row["cover"] as? String)?.replacingOccurrences(of: "http://", with: "https://")
            let dur = (row["duration"] as? NSNumber)?.doubleValue ?? 0
            return TrackItem(
                id: "bili:\(bvid)",
                filePath: "https://www.bilibili.com/video/\(bvid)",
                title: title,
                artist: upper,
                album: Loc.t("Bilibili 收藏夹", "Bilibili Favorites"),
                durationSeconds: dur,
                sampleRate: 48000,
                format: "BILI",
                artworkData: nil,
                isFavorite: false,
                playCount: 0,
                addedAt: Date().timeIntervalSince1970,
                isStreaming: true,
                providerName: "bilibili",
                providerTrackId: bvid,
                artworkURLString: cover,
                remoteStreamURLString: nil
            )
        }
    }

    // MARK: - Playback URL Resolution, Stream Caching & Remote Lyrics

    func resolvePlayURL(for track: TrackItem, level: String, settings: AppSettingsModel) async -> String? {
        if track.providerName == "netease" && !track.providerTrackId.isEmpty {
            return await resolveNeteasePlayURL(songId: track.providerTrackId, level: level, cookie: settings.neteaseCookie)
        }
        if track.providerName == "qqmusic" && !track.providerTrackId.isEmpty {
            return await resolveQqPlayURL(songMid: track.providerTrackId, level: level, cookie: settings.qqCookie)
        }
        if track.providerName == "bilibili" && !track.providerTrackId.isEmpty {
            return await resolveBilibiliPlayURL(bvid: track.providerTrackId, cookie: settings.bilibiliCookie)
        }
        return track.remoteStreamURLString ?? (track.filePath.hasPrefix("http") ? track.filePath : nil)
    }

    func resolveQqPlayURL(songMid: String, level: String = "lossless", cookie: String) async -> String? {
        let detail = await fetchQqSongDetail(songMid: songMid, cookie: cookie)
        let resolvedMid = detail?.songMid ?? songMid
        let mediaMid = detail?.mediaMid ?? resolvedMid
        let uinStr = Self.extractQqUin(from: cookie)
        let uin = uinStr.isEmpty ? "0" : uinStr
        let guid = Self.qqGuid(from: cookie, uin: uin)
        let gtk = Self.qqGtk(from: cookie)

        let tierPrefixes: [(prefix: String, ext: String)]
        switch level {
        case "hires", "lossless":
            tierPrefixes = [("F000", "flac"), ("M800", "mp3"), ("M500", "mp3"), ("C400", "m4a")]
        case "exhigh", "high":
            tierPrefixes = [("M800", "mp3"), ("M500", "mp3"), ("C400", "m4a")]
        default:
            tierPrefixes = [("M500", "mp3"), ("C400", "m4a")]
        }

        let endpoints: [(module: String, method: String, modern: Bool, platform: String?)] = [
            ("music.vkey.GetVkey", "UrlGetVkey", true, nil),
            ("vkey.GetVkeyServer", "CgiGetVkey", false, "20"),
            ("vkey.GetVkeyServer", "CgiGetVkey", false, "yqq")
        ]

        var firstTrialFallback: String? = nil

        for (prefix, ext) in tierPrefixes {
            var filenames = ["\(prefix)\(mediaMid).\(ext)"]
            if mediaMid != resolvedMid {
                filenames.append("\(prefix)\(resolvedMid).\(ext)")
            }
            for filename in filenames {
                for ep in endpoints {
                    var param: [String: Any] = [
                        "guid": guid,
                        "songmid": [resolvedMid],
                        "filename": [filename],
                        "songtype": [0],
                        "uin": uin
                    ]
                    if ep.modern {
                        param["ctx"] = 0
                    } else {
                        param["loginflag"] = 1
                        if let plat = ep.platform { param["platform"] = plat }
                    }
                    let comm: [String: Any] = ep.modern ? [
                        "uin": uin,
                        "format": "json",
                        "ct": 24,
                        "cv": 4747474,
                        "platform": "yqq.json",
                        "chid": "0",
                        "g_tk": gtk,
                        "g_tk_new_20200303": gtk,
                        "inCharset": "utf-8",
                        "outCharset": "utf-8",
                        "notice": 0,
                        "needNewCode": 1
                    ] : [
                        "uin": uin,
                        "format": "json",
                        "ct": 24,
                        "cv": 0
                    ]
                    let reqBody: [String: Any] = [
                        "req_0": [
                            "module": ep.module,
                            "method": ep.method,
                            "param": param
                        ],
                        "comm": comm
                    ]
                    guard let url = URL(string: "https://u.y.qq.com/cgi-bin/musicu.fcg"),
                          let bodyData = try? JSONSerialization.data(withJSONObject: reqBody) else { continue }
                    var req = URLRequest(url: url)
                    req.httpMethod = "POST"
                    req.httpBody = bodyData
                    req.timeoutInterval = 10
                    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    req.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
                    req.setValue("https://y.qq.com", forHTTPHeaderField: "Origin")
                    req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
                    if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
                    guard let (data, _) = try? await URLSession.shared.data(for: req),
                          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let r0 = obj["req_0"] as? [String: Any],
                          let d = r0["data"] as? [String: Any],
                          let midurlinfo = d["midurlinfo"] as? [[String: Any]],
                          let firstInfo = midurlinfo.first,
                          let purl = firstInfo["purl"] as? String, !purl.isEmpty else {
                        continue
                    }
                    let sip = (d["sip"] as? [String])?.first(where: { !$0.isEmpty }) ?? "https://isure.stream.qqmusic.qq.com/"
                    let fullUrl = purl.hasPrefix("http") ? purl : (sip.replacingOccurrences(of: "http://", with: "https://") + purl)
                    let isTrialClip = purl.contains("/RS02") || purl.hasPrefix("RS02")
                    if isTrialClip {
                        if firstTrialFallback == nil { firstTrialFallback = fullUrl }
                        continue
                    }
                    return fullUrl
                }
            }
        }
        return firstTrialFallback
    }

    private func fetchBilibiliWbiMixinKey(headers: [String: String]) async -> String? {
        guard let url = URL(string: "https://api.bilibili.com/x/web-interface/nav") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = obj["data"] as? [String: Any],
              let wbiImg = d["wbi_img"] as? [String: Any],
              let imgUrl = wbiImg["img_url"] as? String,
              let subUrl = wbiImg["sub_url"] as? String else { return nil }

        let imgKey = URL(fileURLWithPath: imgUrl).deletingPathExtension().lastPathComponent
        let subKey = URL(fileURLWithPath: subUrl).deletingPathExtension().lastPathComponent
        let raw = Array((imgKey + subKey))
        guard !raw.isEmpty else { return nil }
        let tab = [
            46, 47, 18, 2, 53, 8, 23, 32, 15, 50, 10, 31, 58, 3, 45, 35,
            27, 43, 5, 49, 33, 9, 42, 19, 29, 28, 14, 39, 12, 38, 41, 13,
            37, 48, 7, 16, 24, 55, 40, 61, 26, 17, 0, 1, 60, 51, 30, 4,
            22, 25, 54, 21, 56, 59, 6, 63, 57, 62, 11, 36, 20, 34, 44, 52
        ]
        var chars: [Character] = []
        chars.reserveCapacity(32)
        for idx in tab where idx < raw.count {
            chars.append(raw[idx])
            if chars.count == 32 { break }
        }
        return String(chars)
    }

    func resolveBilibiliPlayURL(bvid: String, cookie: String) async -> String? {
        let effCookie = await effectiveBilibiliCookie(userCookie: cookie)
        var headers: [String: String] = [
            "User-Agent": desktopUA,
            "Referer": "https://www.bilibili.com/video/\(bvid)",
            "Origin": "https://www.bilibili.com"
        ]
        if !effCookie.isEmpty { headers["Cookie"] = effCookie }

        guard let infoURL = URL(string: "https://api.bilibili.com/x/web-interface/view?bvid=\(bvid)") else { return nil }
        var infoReq = URLRequest(url: infoURL)
        infoReq.timeoutInterval = 10
        for (k, v) in headers { infoReq.setValue(v, forHTTPHeaderField: k) }
        guard let (iData, _) = try? await URLSession.shared.data(for: infoReq),
              let iObj = try? JSONSerialization.jsonObject(with: iData) as? [String: Any],
              let d = iObj["data"] as? [String: Any],
              let cid = (d["cid"] as? NSNumber)?.stringValue else { return nil }

        let tryPlayEndpoint: (URL) async -> String? = { url in
            var playReq = URLRequest(url: url)
            playReq.timeoutInterval = 10
            for (k, v) in headers { playReq.setValue(v, forHTTPHeaderField: k) }
            guard let (pData, _) = try? await URLSession.shared.data(for: playReq),
                  let pObj = try? JSONSerialization.jsonObject(with: pData) as? [String: Any],
                  (pObj["code"] as? NSNumber)?.intValue == 0,
                  let pDataObj = pObj["data"] as? [String: Any] else { return nil }

            if let dash = pDataObj["dash"] as? [String: Any],
               let audios = dash["audio"] as? [[String: Any]], !audios.isEmpty {
                let sorted = audios.sorted {
                    (($0["bandwidth"] as? NSNumber)?.intValue ?? 0) > (($1["bandwidth"] as? NSNumber)?.intValue ?? 0)
                }
                for a in sorted {
                    if let base = (a["baseUrl"] as? String) ?? (a["base_url"] as? String), !base.isEmpty {
                        return base
                    }
                    if let backups = (a["backupUrl"] as? [String]) ?? (a["backup_url"] as? [String]),
                       let b = backups.first(where: { !$0.isEmpty }) {
                        return b
                    }
                }
            }
            if let durl = pDataObj["durl"] as? [[String: Any]],
               let firstUrl = durl.first?["url"] as? String, !firstUrl.isEmpty {
                return firstUrl
            }
            return nil
        }

        if let mixin = await fetchBilibiliWbiMixinKey(headers: headers) {
            let wts = Int(Date().timeIntervalSince1970)
            let params: [(String, String)] = [
                ("bvid", bvid), ("cid", cid), ("fnval", "16"), ("fnver", "0"), ("fourk", "1"), ("qn", "80"), ("wts", "\(wts)")
            ]
            var wbiAllowed = CharacterSet.alphanumerics
            wbiAllowed.insert(charactersIn: "-_.~")
            let queryStr = params.map { k, v in
                "\(k)=\(v.addingPercentEncoding(withAllowedCharacters: wbiAllowed) ?? v)"
            }.joined(separator: "&")
            let digest = Insecure.MD5.hash(data: Data((queryStr + mixin).utf8))
            let wrid = digest.map { String(format: "%02x", $0) }.joined()
            if let wbiURL = URL(string: "https://api.bilibili.com/x/player/wbi/playurl?\(queryStr)&w_rid=\(wrid)"),
               let u = await tryPlayEndpoint(wbiURL) {
                return u
            }
        }

        if let legacyURL = URL(string: "https://api.bilibili.com/x/player/playurl?bvid=\(bvid)&cid=\(cid)&fnval=16&fnver=0&fourk=1&qn=80"),
           let u = await tryPlayEndpoint(legacyURL) {
            return u
        }
        return nil
    }

    private func cachedStreamFileURL(safeId: String, in cacheRoot: URL) -> URL? {
        let fm = FileManager.default
        for ext in Self.streamCacheExtensions {
            let candidate = cacheRoot.appendingPathComponent("\(safeId).\(ext)")
            if fm.fileExists(atPath: candidate.path),
               let attrs = try? fm.attributesOfItem(atPath: candidate.path),
               let sz = attrs[.size] as? Int64, sz > 8192 {
                try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: candidate.path)
                return candidate
            }
        }
        return nil
    }

    private func sniffAudioExtension(at fileURL: URL, fallbackExt: String) -> String {
        guard let fh = try? FileHandle(forReadingFrom: fileURL) else { return fallbackExt }
        defer { try? fh.close() }
        guard let header = try? fh.read(upToCount: 16), !header.isEmpty else { return fallbackExt }
        let b = [UInt8](header)
        if b.count >= 4 {
            if b[0] == 0x66 && b[1] == 0x4C && b[2] == 0x61 && b[3] == 0x43 {
                return "flac"
            }
            if (b[0] == 0x49 && b[1] == 0x44 && b[2] == 0x33) || (b[0] == 0xFF && (b[1] & 0xE0) == 0xE0) {
                return "mp3"
            }
            if b[0] == 0x4F && b[1] == 0x67 && b[2] == 0x67 && b[3] == 0x53 {
                return "ogg"
            }
            if b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46 {
                return "wav"
            }
        }
        if b.count >= 8 && b[4] == 0x66 && b[5] == 0x74 && b[6] == 0x79 && b[7] == 0x70 {
            return "m4a"
        }
        return fallbackExt
    }

    private func enforceStreamCacheBudget(in cacheRoot: URL, keeping keptURL: URL, maxBytes: Int64) {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: cacheRoot,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        var entries: [(url: URL, size: Int64, modified: Date)] = []
        var totalSize: Int64 = 0
        for u in urls {
            guard let vals = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else { continue }
            let sz = Int64(vals.fileSize ?? 0)
            let mod = vals.contentModificationDate ?? Date.distantPast
            totalSize += sz
            entries.append((u, sz, mod))
        }
        guard totalSize > maxBytes else { return }

        let sorted = entries.sorted { $0.modified < $1.modified }
        for item in sorted {
            if totalSize <= maxBytes { break }
            if item.url.standardizedFileURL == keptURL.standardizedFileURL { continue }
            if (try? fm.removeItem(at: item.url)) != nil {
                totalSize -= item.size
            }
        }
    }

    func downloadStreamingAudioToCache(urlStr: String, track: TrackItem, settings: AppSettingsModel) async -> URL? {
        guard let remoteURL = URL(string: urlStr) else { return nil }
        let fm = FileManager.default
        guard let cacheRoot = fm.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("FurinaPlayer/streams", isDirectory: true) else { return nil }
        try? fm.createDirectory(at: cacheRoot, withIntermediateDirectories: true)

        let rawExt = remoteURL.pathExtension.lowercased()
        let fallbackExt = ["flac", "mp3", "m4a", "aac", "wav", "ogg", "m4s"].contains(rawExt) ? (rawExt == "m4s" ? "m4a" : rawExt) : "m4a"
        let safeId = track.id
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "..", with: "_")

        if let existing = cachedStreamFileURL(safeId: safeId, in: cacheRoot) {
            return existing
        }

        let task: Task<URL?, Never> = {
            downloadLock.lock()
            defer { downloadLock.unlock() }
            if let existingTask = inFlightDownloads[safeId] {
                return existingTask
            }
            let created = Task<URL?, Never> { [weak self] in
                guard let self = self else { return nil }
                defer {
                    let _: Task<URL?, Never>? = self.downloadLock.withLock {
                        self.inFlightDownloads.removeValue(forKey: safeId)
                    }
                }

                if let existing = self.cachedStreamFileURL(safeId: safeId, in: cacheRoot) {
                    return existing
                }

                var req = URLRequest(url: remoteURL)
                req.timeoutInterval = 35
                req.setValue(self.desktopUA, forHTTPHeaderField: "User-Agent")
                switch track.providerName {
                case "netease":
                    req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
                    if !settings.neteaseCookie.isEmpty { req.setValue(settings.neteaseCookie, forHTTPHeaderField: "Cookie") }
                case "qqmusic":
                    req.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
                    if !settings.qqCookie.isEmpty { req.setValue(settings.qqCookie, forHTTPHeaderField: "Cookie") }
                case "bilibili":
                    req.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
                    req.setValue("https://www.bilibili.com", forHTTPHeaderField: "Origin")
                    if !settings.bilibiliCookie.isEmpty {
                        req.setValue(settings.bilibiliCookie, forHTTPHeaderField: "Cookie")
                    } else if let b3 = self.cachedBilibiliBuvid3, !b3.isEmpty {
                        req.setValue("buvid3=\(b3)", forHTTPHeaderField: "Cookie")
                    }
                default:
                    break
                }

                guard let (tempURL, resp) = try? await URLSession.shared.download(for: req) else {
                    return nil
                }
                var movedTemp = false
                defer {
                    if !movedTemp {
                        try? fm.removeItem(at: tempURL)
                    }
                }

                if let http = resp as? HTTPURLResponse,
                   http.statusCode >= 400 || (http.mimeType?.contains("text/html") == true) {
                    return nil
                }
                guard let attrs = try? fm.attributesOfItem(atPath: tempURL.path),
                      let sz = attrs[.size] as? Int64, sz > 4096 else {
                    return nil
                }

                let detectedExt = self.sniffAudioExtension(at: tempURL, fallbackExt: fallbackExt)
                let finalURL = cacheRoot.appendingPathComponent("\(safeId).\(detectedExt)")
                do {
                    if fm.fileExists(atPath: finalURL.path) {
                        try? fm.removeItem(at: finalURL)
                    }
                    // Fragmented Bilibili DASH (.m4s) wraps moof/mdat segments; fast-remux into standard M4A when ffmpeg is available
                    if (track.providerName == "bilibili" || rawExt == "m4s"),
                       detectedExt == "m4a",
                       let ffmpeg = NcmDecryptor.locateFfmpeg() {
                        let proc = Process()
                        proc.executableURL = URL(fileURLWithPath: ffmpeg)
                        proc.arguments = ["-y", "-i", tempURL.path, "-vn", "-c:a", "copy", finalURL.path]
                        proc.standardOutput = FileHandle.nullDevice
                        proc.standardError = FileHandle.nullDevice
                        if (try? proc.run()) != nil {
                            proc.waitUntilExit()
                        }
                        if proc.terminationStatus != 0 || !fm.fileExists(atPath: finalURL.path) {
                            try? fm.removeItem(at: finalURL)
                            try fm.moveItem(at: tempURL, to: finalURL)
                            movedTemp = true
                        }
                    } else {
                        try fm.moveItem(at: tempURL, to: finalURL)
                        movedTemp = true
                    }
                    try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: finalURL.path)
                    self.enforceStreamCacheBudget(in: cacheRoot, keeping: finalURL, maxBytes: Self.maxStreamCacheBytes)
                    return finalURL
                } catch {
                    return nil
                }
            }
            inFlightDownloads[safeId] = created
            return created
        }()

        return await task.value
    }

    func fetchStreamingLyricsAndCover(for track: TrackItem, settings: AppSettingsModel) async -> (lyrics: [LyricLineItem], coverURL: String?) {
        if track.providerName == "netease", !track.providerTrackId.isEmpty {
            var fetchedCover = track.artworkURLString
            if fetchedCover == nil || fetchedCover?.isEmpty == true {
                let songs = await fetchNeteaseSongDetails(ids: [track.providerTrackId], cookie: settings.neteaseCookie)
                if let al = (songs.first?["al"] as? [String: Any]) ?? (songs.first?["album"] as? [String: Any]),
                   let pic = al["picUrl"] as? String, !pic.isEmpty {
                    fetchedCover = pic.replacingOccurrences(of: "http://", with: "https://") + "?param=400y400"
                }
            }
            if let lrcURL = URL(string: "https://music.163.com/api/song/lyric?id=\(track.providerTrackId)&lv=1&tv=1&yv=1&kv=1&rv=1") {
                var req = URLRequest(url: lrcURL)
                req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
                req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
                if !settings.neteaseCookie.isEmpty { req.setValue(settings.neteaseCookie, forHTTPHeaderField: "Cookie") }
                if let (data, _) = try? await URLSession.shared.data(for: req),
                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    let raw = (obj["lrc"] as? [String: Any])?["lyric"] as? String ?? ""
                    let yRaw = (obj["yrc"] as? [String: Any])?["lyric"] as? String
                    let kRaw = (obj["klyric"] as? [String: Any])?["lyric"] as? String ?? ""
                    let rRaw = (obj["romalrc"] as? [String: Any])?["lyric"] as? String
                    let trans = (obj["tlyric"] as? [String: Any])?["lyric"] as? String
                    let chosen = !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? raw : kRaw
                    let cleaned = cleanStreamingLyricText(chosen)
                    let cleanedTrans = trans.map(cleanStreamingLyricText)
                    let cleanedRoma = rRaw.map(cleanStreamingLyricText)
                    let parsed = LyricParser.parse(
                        lrcContent: cleaned,
                        translationLrc: cleanedTrans,
                        romajiLrc: cleanedRoma,
                        yrcContent: yRaw
                    )
                    if !parsed.isEmpty {
                        return (parsed, fetchedCover)
                    }
                    if !cleaned.isEmpty {
                        return (LyricParser.parseAny(content: cleaned), fetchedCover)
                    }
                }
            }
            return ([], fetchedCover)
        }
        if track.providerName == "qqmusic", !track.providerTrackId.isEmpty,
           let lrcURL = URL(string: "https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg?songmid=\(track.providerTrackId)&format=json&nobase64=1") {
            var req = URLRequest(url: lrcURL)
            req.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
            req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
            if !settings.qqCookie.isEmpty { req.setValue(settings.qqCookie, forHTTPHeaderField: "Cookie") }
            if let (data, _) = try? await URLSession.shared.data(for: req),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let raw = decodeQqLyricField(obj["lyric"] as? String ?? "")
                let trans = (obj["trans"] as? String).map(decodeQqLyricField)
                if !raw.isEmpty {
                    let parsed = LyricParser.parse(lrcContent: raw, translationLrc: trans)
                    if !parsed.isEmpty {
                        return (parsed, track.artworkURLString)
                    }
                    return (LyricParser.parseAny(content: raw), track.artworkURLString)
                }
            }
        }
        return ([], track.artworkURLString)
    }

    private func decodeQqLyricField(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if !trimmed.contains("[") && !trimmed.contains("&#"),
           let decoded = Data(base64Encoded: trimmed),
           let utf8 = String(data: decoded, encoding: .utf8),
           !utf8.isEmpty {
            return cleanStreamingLyricText(utf8)
        }
        return cleanStreamingLyricText(trimmed)
    }

    private func cleanStreamingLyricText(_ raw: String) -> String {
        var s = raw
            .replacingOccurrences(of: "&#10;", with: "\n")
            .replacingOccurrences(of: "&#13;", with: "")
            .replacingOccurrences(of: "&#58;", with: ":")
            .replacingOccurrences(of: "&#46;", with: ".")
            .replacingOccurrences(of: "&#32;", with: " ")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
        // Strip inline karaoke word timings e.g. <123,456> or (123,45,0) if present
        if let inlineRegex = try? NSRegularExpression(pattern: #"<[0-9,]+>"#) {
            s = inlineRegex.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: "")
        }
        return s
    }

    // MARK: - Online Multi-Source Lyrics Matching (ECHO-referenced NetEase + LRCLIB)

    struct OnlineLyricCandidate: Identifiable, Hashable {
        let id: String
        let provider: String
        let title: String
        let artist: String
        let album: String
        let durationSeconds: Double
        let hasTranslation: Bool
        let hasRomaji: Bool
        let hasWordTiming: Bool
        let lines: [LyricLineItem]
    }

    func normalizeLyricSearchTitle(_ raw: String) -> String {
        var s = raw
        if let regex = try? NSRegularExpression(pattern: #"[\(\[（【](?:mv|pv|official|lyric|hd|4k|无损|高音质|live|feat\.?[^\)\]）】]*)[\)\]）】]"#, options: .caseInsensitive) {
            s = regex.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: "")
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func searchOnlineLyricsCandidates(
        title: String,
        artist: String,
        durationSeconds: Double,
        settings: AppSettingsModel
    ) async -> [OnlineLyricCandidate] {
        let cleanTitle = normalizeLyricSearchTitle(title)
        let query = cleanTitle.isEmpty ? title : cleanTitle
        guard !query.isEmpty else { return [] }

        async let neteaseTask = fetchNeteaseOnlineCandidates(query: query, artist: artist, settings: settings)
        async let lrclibTask = fetchLrclibCandidates(title: query, artist: artist)
        let (neList, lrcList) = await (neteaseTask, lrclibTask)

        let combined = neList + lrcList
        return combined.sorted { a, b in
            let scoreA = candidateScore(a, targetTitle: query, targetArtist: artist, targetDur: durationSeconds)
            let scoreB = candidateScore(b, targetTitle: query, targetArtist: artist, targetDur: durationSeconds)
            return scoreA > scoreB
        }
    }

    private func candidateScore(_ c: OnlineLyricCandidate, targetTitle: String, targetArtist: String, targetDur: Double) -> Double {
        var score = 0.0
        if c.title.localizedCaseInsensitiveContains(targetTitle) { score += 40 }
        if !targetArtist.isEmpty && targetArtist != "Unknown Artist" && c.artist.localizedCaseInsensitiveContains(targetArtist) {
            score += 25
        }
        if targetDur > 1 && c.durationSeconds > 1 {
            score -= min(25.0, abs(targetDur - c.durationSeconds) * 1.5)
        }
        if c.hasWordTiming { score += 20 }
        if c.hasTranslation { score += 10 }
        if c.hasRomaji { score += 6 }
        score += min(15.0, Double(c.lines.count) * 0.2)
        return score
    }

    private func fetchNeteaseOnlineCandidates(query: String, artist: String, settings: AppSettingsModel) async -> [OnlineLyricCandidate] {
        let fullQuery = (artist.isEmpty || artist == "Unknown Artist") ? query : "\(query) \(artist)"
        guard let encoded = fullQuery.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let searchURL = URL(string: "https://music.163.com/api/search/get?s=\(encoded)&type=1&limit=6") else { return [] }
        var req = URLRequest(url: searchURL)
        req.timeoutInterval = 8
        req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        if !settings.neteaseCookie.isEmpty { req.setValue(settings.neteaseCookie, forHTTPHeaderField: "Cookie") }

        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = json["result"] as? [String: Any],
              let songs = result["songs"] as? [[String: Any]] else { return [] }

        var candidates: [OnlineLyricCandidate] = []
        for song in songs.prefix(4) {
            let sid: String
            if let numId = song["id"] as? NSNumber { sid = numId.stringValue }
            else if let strId = song["id"] as? String { sid = strId }
            else { continue }

            let sTitle = song["name"] as? String ?? query
            let arList = (song["artists"] as? [[String: Any]]) ?? (song["ar"] as? [[String: Any]]) ?? []
            let sArtist = arList.compactMap { $0["name"] as? String }.joined(separator: " / ")
            let sAlbum = ((song["album"] as? [String: Any])?["name"] as? String) ?? ((song["al"] as? [String: Any])?["name"] as? String) ?? ""
            let dur = ((song["duration"] as? Double) ?? (song["dt"] as? Double) ?? 0) / 1000.0

            let mockTrack = TrackItem(
                id: "netease:\(sid)", filePath: "", title: sTitle, artist: sArtist, album: sAlbum,
                durationSeconds: dur, sampleRate: 44100, format: "NetEase",
                artworkData: nil, isFavorite: false, playCount: 0, addedAt: 0,
                isStreaming: true, providerName: "netease", providerTrackId: sid
            )
            let (lines, _) = await fetchStreamingLyricsAndCover(for: mockTrack, settings: settings)
            guard !lines.isEmpty else { continue }
            candidates.append(OnlineLyricCandidate(
                id: "netease-\(sid)",
                provider: Loc.t("网易云音乐", "NetEase Cloud Music"),
                title: sTitle,
                artist: sArtist.isEmpty ? "Unknown Artist" : sArtist,
                album: sAlbum,
                durationSeconds: dur,
                hasTranslation: lines.contains { ($0.translation ?? "").isEmpty == false },
                hasRomaji: lines.contains { ($0.romaji ?? "").isEmpty == false },
                hasWordTiming: lines.contains { !$0.words.isEmpty },
                lines: lines
            ))
        }
        return candidates
    }

    private func fetchLrclibCandidates(title: String, artist: String) async -> [OnlineLyricCandidate] {
        guard let q = title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://lrclib.net/api/search?track_name=\(q)") else { return [] }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue("FurinaPlayer-macOS/1.0", forHTTPHeaderField: "User-Agent")

        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }

        var candidates: [OnlineLyricCandidate] = []
        for item in arr.prefix(5) {
            let synced = item["syncedLyrics"] as? String ?? ""
            let plain = item["plainLyrics"] as? String ?? ""
            let raw = !synced.isEmpty ? synced : plain
            guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let parsed = !synced.isEmpty ? LyricParser.parse(lrcContent: synced) : LyricParser.parseAny(content: raw)
            guard !parsed.isEmpty else { continue }

            let cid = (item["id"] as? NSNumber)?.stringValue ?? UUID().uuidString
            candidates.append(OnlineLyricCandidate(
                id: "lrclib-\(cid)",
                provider: "LRCLIB",
                title: item["trackName"] as? String ?? title,
                artist: item["artistName"] as? String ?? artist,
                album: item["albumName"] as? String ?? "",
                durationSeconds: item["duration"] as? Double ?? 0,
                hasTranslation: parsed.contains { ($0.translation ?? "").isEmpty == false },
                hasRomaji: parsed.contains { ($0.romaji ?? "").isEmpty == false },
                hasWordTiming: parsed.contains { !$0.words.isEmpty },
                lines: parsed
            ))
        }
        return candidates
    }

    struct OnlineTrackEnrichment {
        let title: String?
        let artist: String?
        let album: String?
        let artworkData: Data?
        let lyrics: [LyricLineItem]
    }

    /// Queries NetEase & LRCLIB to complete missing metadata, album cover image, and synced lyrics.
    func enrichLocalTrackOnline(
        title: String,
        artist: String,
        album: String,
        durationSeconds: Double,
        needsMetadata: Bool,
        needsArtwork: Bool,
        needsLyrics: Bool,
        settings: AppSettingsModel
    ) async -> OnlineTrackEnrichment? {
        let cleanTitle = normalizeLyricSearchTitle(title)
        guard !cleanTitle.isEmpty else { return nil }
        let isUnknownArtist = artist.isEmpty || artist == "Unknown Artist" || artist == "未知艺术家"
        let query = isUnknownArtist ? cleanTitle : "\(cleanTitle) \(artist)"

        var resolvedTitle: String? = nil
        var resolvedArtist: String? = nil
        var resolvedAlbum: String? = nil
        var resolvedArtData: Data? = nil
        var resolvedLyrics: [LyricLineItem] = []

        if let q = query.addingPercentEncoding(withAllowedCharacters: CharacterSet.urlQueryAllowed),
           let url = URL(string: "https://music.163.com/api/cloudsearch/pc?s=\(q)&type=1&limit=5") {
            var req = URLRequest(url: url)
            req.timeoutInterval = 8
            req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
            req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
            if !settings.neteaseCookie.isEmpty {
                req.setValue(settings.neteaseCookie, forHTTPHeaderField: "Cookie")
            }

            if let (data, _) = try? await URLSession.shared.data(for: req),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let result = obj["result"] as? [String: Any],
               let songs = result["songs"] as? [[String: Any]] {
                let firstSong = songs.min(by: { a, b in
                    let durA = ((a["duration"] as? Double) ?? (a["dt"] as? Double) ?? 0.0) / 1000.0
                    let durB = ((b["duration"] as? Double) ?? (b["dt"] as? Double) ?? 0.0) / 1000.0
                    return abs(durA - durationSeconds) < abs(durB - durationSeconds)
                }) ?? songs.first

                if let firstSong = firstSong {
                    let sid = (firstSong["id"] as? NSNumber)?.stringValue ?? ""
                    let sTitle = (firstSong["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? cleanTitle
                    let arList = (firstSong["artists"] as? [[String: Any]]) ?? (firstSong["ar"] as? [[String: Any]]) ?? []
                    let sArtist = arList.compactMap { $0["name"] as? String }.joined(separator: " / ")
                    let alDict = (firstSong["album"] as? [String: Any]) ?? (firstSong["al"] as? [String: Any])
                    let sAlbum = (alDict?["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let picUrlStr = alDict?["picUrl"] as? String

                    if needsMetadata {
                        if !sTitle.isEmpty { resolvedTitle = sTitle }
                        if !sArtist.isEmpty { resolvedArtist = sArtist }
                        if !sAlbum.isEmpty { resolvedAlbum = sAlbum }
                    }

                    let mockTrack = TrackItem(
                        id: "netease:\(sid)", filePath: "", title: sTitle, artist: sArtist, album: sAlbum,
                        durationSeconds: durationSeconds, sampleRate: 44100, format: "NetEase",
                        artworkData: nil, isFavorite: false, playCount: 0, addedAt: 0,
                        isStreaming: true, providerName: "netease", providerTrackId: sid, artworkURLString: picUrlStr
                    )

                    var coverStr = picUrlStr
                    if needsLyrics || (needsArtwork && (coverStr == nil || coverStr?.isEmpty == true)) {
                        let (lrcLines, fetchedCover) = await fetchStreamingLyricsAndCover(for: mockTrack, settings: settings)
                        if needsLyrics {
                            resolvedLyrics = lrcLines
                        }
                        if let fc = fetchedCover, !fc.isEmpty {
                            coverStr = fc
                        }
                    }

                    if needsArtwork, let cUrlStr = coverStr, let cUrl = URL(string: cUrlStr) {
                        var imgReq = URLRequest(url: cUrl)
                        imgReq.timeoutInterval = 8
                        imgReq.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
                        if let (imgData, _) = try? await URLSession.shared.data(for: imgReq), imgData.count > 128 {
                            resolvedArtData = imgData
                        }
                    }
                }
            }
        }

        if needsLyrics && resolvedLyrics.isEmpty {
            let lrcCandidates = await fetchLrclibCandidates(title: cleanTitle, artist: isUnknownArtist ? "" : artist)
            if let best = lrcCandidates.first {
                resolvedLyrics = best.lines
                if needsMetadata {
                    if resolvedArtist == nil && !best.artist.isEmpty { resolvedArtist = best.artist }
                    if resolvedAlbum == nil && !best.album.isEmpty { resolvedAlbum = best.album }
                }
            }
        }

        if resolvedTitle == nil && resolvedArtist == nil && resolvedAlbum == nil && resolvedArtData == nil && resolvedLyrics.isEmpty {
            return nil
        }
        return OnlineTrackEnrichment(
            title: resolvedTitle,
            artist: resolvedArtist,
            album: resolvedAlbum,
            artworkData: resolvedArtData,
            lyrics: resolvedLyrics
        )
    }

    // MARK: - Unified Search & Album / Artist Detail APIs

    private func normalizeRemoteImageURL(_ raw: String?, suffix: String? = nil) -> String? {
        guard var trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        if trimmed.hasPrefix("//") {
            trimmed = "https:" + trimmed
        } else if trimmed.hasPrefix("http://") {
            trimmed = trimmed.replacingOccurrences(of: "http://", with: "https://")
        }
        if let suffix = suffix, !trimmed.contains("?param="), trimmed.contains("126.net") {
            return trimmed + suffix
        }
        return trimmed
    }

    private func formatEpochDate(_ raw: Any?) -> String {
        guard let num = (raw as? NSNumber)?.doubleValue, num > 0 else {
            if let str = raw as? String {
                return String(str.prefix(10))
            }
            return ""
        }
        let seconds = num > 10_000_000_000 ? num / 1000.0 : num
        let date = Date(timeIntervalSince1970: seconds)
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: date)
    }

    private func neteaseHeaders(cookie: String) -> [String: String] {
        var h: [String: String] = [
            "Referer": "https://music.163.com/",
            "User-Agent": desktopUA
        ]
        if !cookie.isEmpty { h["Cookie"] = cookie }
        return h
    }

    private func qqHeaders(cookie: String) -> [String: String] {
        var h: [String: String] = [
            "Referer": "https://y.qq.com/",
            "Origin": "https://y.qq.com",
            "User-Agent": desktopUA
        ]
        if !cookie.isEmpty { h["Cookie"] = cookie }
        return h
    }

    private func performJSONRequest(
        _ url: URL,
        headers: [String: String] = [:],
        method: String = "GET",
        body: Data? = nil,
        timeout: TimeInterval = 12
    ) async -> [String: Any]? {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.httpBody = body
        req.timeoutInterval = timeout
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }
        guard let (data, _) = try? await URLSession.shared.data(for: req) else { return nil }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return obj
        }
        if let str = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           let open = str.firstIndex(of: "("),
           let close = str.lastIndex(of: ")"),
           open < close {
            let inner = String(str[str.index(after: open)..<close])
            if let innerData = inner.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: innerData) as? [String: Any] {
                return obj
            }
        }
        return nil
    }

    func loadRemoteImage(from urlString: String?, provider: String) async -> NSImage? {
        guard let raw = urlString?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let url = URL(string: raw) else {
            return nil
        }
        let cacheKey = "\(provider)|\(raw)" as NSString
        if let cached = remoteImageCache.object(forKey: cacheKey) {
            return cached
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        switch provider {
        case "netease":
            req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        case "qqmusic":
            req.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        case "bilibili":
            req.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
        default:
            break
        }
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let image = NSImage(data: data),
              image.size.width > 0,
              image.size.height > 0 else {
            return nil
        }
        remoteImageCache.setObject(image, forKey: cacheKey)
        return image
    }

    // MARK: Unified Search Entry Points

    func searchTracks(query: String, platform: String, cookie: String) async -> [TrackItem] {
        switch platform {
        case "netease":
            return await searchNeteaseTracks(query: query, cookie: cookie)
        case "qqmusic":
            return await searchQqMusic(query: query, cookie: cookie)
        case "bilibili":
            return await searchBilibili(query: query, cookie: cookie)
        case "itunes":
            return await searchItunesTracks(query: query)
        default:
            return []
        }
    }

    func searchAlbums(query: String, platform: String, cookie: String) async -> [StreamingAlbumItem] {
        switch platform {
        case "netease":
            return await searchNeteaseAlbums(query: query, cookie: cookie)
        case "qqmusic":
            return await searchQqAlbums(query: query, cookie: cookie)
        case "bilibili":
            return await searchBilibiliAlbums(query: query, cookie: cookie)
        case "itunes":
            return await searchItunesAlbums(query: query)
        default:
            return []
        }
    }

    func searchArtists(query: String, platform: String, cookie: String) async -> [StreamingArtistItem] {
        switch platform {
        case "netease":
            return await searchNeteaseArtists(query: query, cookie: cookie)
        case "qqmusic":
            return await searchQqArtists(query: query, cookie: cookie)
        case "bilibili":
            return await searchBilibiliArtists(query: query, cookie: cookie)
        case "itunes":
            return await searchItunesArtists(query: query)
        default:
            return []
        }
    }

    func fetchAlbumDetail(album: StreamingAlbumItem, cookie: String) async -> StreamingAlbumDetail {
        switch album.provider {
        case "netease":
            return await fetchNeteaseAlbumDetail(album: album, cookie: cookie)
        case "qqmusic":
            return await fetchQqAlbumDetail(album: album, cookie: cookie)
        case "bilibili":
            return await fetchBilibiliAlbumDetail(album: album, cookie: cookie)
        case "itunes":
            return await fetchItunesAlbumDetail(album: album)
        default:
            return StreamingAlbumDetail(album: album, description: "", tracks: [])
        }
    }

    func fetchArtistDetail(artist: StreamingArtistItem, cookie: String) async -> StreamingArtistDetail {
        switch artist.provider {
        case "netease":
            return await fetchNeteaseArtistDetail(artist: artist, cookie: cookie)
        case "qqmusic":
            return await fetchQqArtistDetail(artist: artist, cookie: cookie)
        case "bilibili":
            return await fetchBilibiliArtistDetail(artist: artist, cookie: cookie)
        case "itunes":
            return await fetchItunesArtistDetail(artist: artist)
        default:
            return StreamingArtistDetail(artist: artist, briefDesc: "", hotTracks: [], albums: [])
        }
    }

    // MARK: NetEase Tracks / Albums / Artists

    private func neteaseSearchResult(query: String, type: Int, limit: Int, cookie: String) async -> [String: Any]? {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return nil }
        let endpoints = [
            "https://music.163.com/api/cloudsearch/pc?s=\(encoded)&type=\(type)&limit=\(limit)&offset=0",
            "https://music.163.com/api/search/pc?s=\(encoded)&type=\(type)&limit=\(limit)&offset=0",
            "https://music.163.com/api/search/get/web?s=\(encoded)&type=\(type)&limit=\(limit)&offset=0"
        ]
        let headers = neteaseHeaders(cookie: cookie)
        for endpoint in endpoints {
            guard let url = URL(string: endpoint),
                  let obj = await performJSONRequest(url, headers: headers),
                  let result = obj["result"] as? [String: Any] else {
                continue
            }
            let hasItems = ((result["songs"] as? [[String: Any]])?.isEmpty == false)
                || ((result["albums"] as? [[String: Any]])?.isEmpty == false)
                || ((result["artists"] as? [[String: Any]])?.isEmpty == false)
            if hasItems {
                return result
            }
        }
        return nil
    }

    func searchNeteaseTracks(query: String, cookie: String) async -> [TrackItem] {
        guard let result = await neteaseSearchResult(query: query, type: 1, limit: 30, cookie: cookie),
              let songs = result["songs"] as? [[String: Any]] else {
            return []
        }
        return songs.compactMap { mapNeteaseSong($0) }
    }

    func searchNeteaseAlbums(query: String, cookie: String) async -> [StreamingAlbumItem] {
        if let result = await neteaseSearchResult(query: query, type: 10, limit: 30, cookie: cookie),
           let albums = result["albums"] as? [[String: Any]], !albums.isEmpty {
            return albums.compactMap { mapNeteaseAlbum($0) }
        }
        let tracks = await searchNeteaseTracks(query: query, cookie: cookie)
        return synthesizeAlbums(from: tracks, provider: "netease")
    }

    func searchNeteaseArtists(query: String, cookie: String) async -> [StreamingArtistItem] {
        if let result = await neteaseSearchResult(query: query, type: 100, limit: 30, cookie: cookie),
           let artists = result["artists"] as? [[String: Any]], !artists.isEmpty {
            return artists.compactMap { mapNeteaseArtist($0) }
        }
        let tracks = await searchNeteaseTracks(query: query, cookie: cookie)
        return synthesizeArtists(from: tracks, provider: "netease")
    }

    private func mapNeteaseAlbum(_ raw: [String: Any]) -> StreamingAlbumItem? {
        let aid = (raw["id"] as? NSNumber)?.stringValue ?? (raw["id"] as? String) ?? ""
        let title = (raw["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !aid.isEmpty, !title.isEmpty else { return nil }
        let artistsArr = (raw["artists"] as? [[String: Any]]) ?? (raw["ar"] as? [[String: Any]]) ?? []
        let singleArtist = raw["artist"] as? [String: Any]
        let artistNames = artistsArr.compactMap { $0["name"] as? String }.filter { !$0.isEmpty }
        let artistName = !artistNames.isEmpty
            ? artistNames.joined(separator: " / ")
            : ((singleArtist?["name"] as? String) ?? "Unknown")
        let artistId = (singleArtist?["id"] as? NSNumber)?.stringValue
            ?? (artistsArr.first?["id"] as? NSNumber)?.stringValue
        let cover = normalizeRemoteImageURL(
            (raw["picUrl"] as? String) ?? (raw["blurPicUrl"] as? String),
            suffix: "?param=500y500"
        )
        let trackCount = (raw["size"] as? NSNumber)?.intValue ?? (raw["trackCount"] as? NSNumber)?.intValue ?? 0
        let releaseDate = formatEpochDate(raw["publishTime"])
        let company = (raw["company"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return StreamingAlbumItem(
            id: "netease:album:\(aid)",
            provider: "netease",
            albumId: aid,
            title: title,
            artist: artistName,
            artistId: artistId,
            coverURLString: cover,
            trackCount: trackCount,
            releaseDate: releaseDate,
            company: company
        )
    }

    private func mapNeteaseArtist(_ raw: [String: Any]) -> StreamingArtistItem? {
        let aid = (raw["id"] as? NSNumber)?.stringValue ?? (raw["id"] as? String) ?? ""
        let name = (raw["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !aid.isEmpty, !name.isEmpty else { return nil }
        let avatar = normalizeRemoteImageURL(
            (raw["picUrl"] as? String) ?? (raw["img1v1Url"] as? String),
            suffix: "?param=400y400"
        )
        let albumCount = (raw["albumSize"] as? NSNumber)?.intValue ?? 0
        let trackCount = (raw["musicSize"] as? NSNumber)?.intValue ?? 0
        let aliasList = (raw["alias"] as? [String])?.filter { !$0.isEmpty } ?? []
        return StreamingArtistItem(
            id: "netease:artist:\(aid)",
            provider: "netease",
            artistId: aid,
            name: name,
            avatarURLString: avatar,
            albumCount: albumCount,
            trackCount: trackCount,
            alias: aliasList.joined(separator: " / ")
        )
    }

    func fetchNeteaseAlbumDetail(album: StreamingAlbumItem, cookie: String) async -> StreamingAlbumDetail {
        let headers = neteaseHeaders(cookie: cookie)
        let encodedId = album.albumId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? album.albumId
        let endpoints = [
            "https://music.163.com/api/album/\(encodedId)",
            "https://music.163.com/api/v1/album/\(encodedId)"
        ]
        var albumObj: [String: Any] = [:]
        var rawSongs: [[String: Any]] = []
        for ep in endpoints {
            guard let url = URL(string: ep),
                  let obj = await performJSONRequest(url, headers: headers) else { continue }
            let candidateAlbum = obj["album"] as? [String: Any] ?? [:]
            let candidateSongs = (obj["songs"] as? [[String: Any]]) ?? (candidateAlbum["songs"] as? [[String: Any]]) ?? []
            if !candidateSongs.isEmpty || !candidateAlbum.isEmpty {
                albumObj = candidateAlbum
                rawSongs = candidateSongs
                if !rawSongs.isEmpty { break }
            }
        }
        let mappedAlbum = mapNeteaseAlbum(albumObj) ?? album
        let resolvedAlbum = StreamingAlbumItem(
            id: album.id,
            provider: "netease",
            albumId: album.albumId,
            title: mappedAlbum.title.isEmpty ? album.title : mappedAlbum.title,
            artist: mappedAlbum.artist.isEmpty ? album.artist : mappedAlbum.artist,
            artistId: mappedAlbum.artistId ?? album.artistId,
            coverURLString: mappedAlbum.coverURLString ?? album.coverURLString,
            trackCount: max(mappedAlbum.trackCount, rawSongs.count),
            releaseDate: mappedAlbum.releaseDate.isEmpty ? album.releaseDate : mappedAlbum.releaseDate,
            company: mappedAlbum.company.isEmpty ? album.company : mappedAlbum.company
        )
        let tracks = rawSongs.compactMap {
            mapNeteaseSong($0, fallbackAlbumName: resolvedAlbum.title, fallbackCoverURL: resolvedAlbum.coverURLString)
        }
        let desc = (albumObj["description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return StreamingAlbumDetail(album: resolvedAlbum, description: desc, tracks: tracks)
    }

    func fetchNeteaseArtistDetail(artist: StreamingArtistItem, cookie: String) async -> StreamingArtistDetail {
        let headers = neteaseHeaders(cookie: cookie)
        let encodedId = artist.artistId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? artist.artistId
        let pathId = artist.artistId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? artist.artistId

        async let topSongsResp: [String: Any]? = {
            guard let u = URL(string: "https://music.163.com/api/v1/artist/songs?id=\(encodedId)&offset=0&limit=50&order=hot") else { return nil }
            return await performJSONRequest(u, headers: headers)
        }()
        async let profileResp: [String: Any]? = {
            guard let u = URL(string: "https://music.163.com/api/artist/\(pathId)") else { return nil }
            return await performJSONRequest(u, headers: headers)
        }()
        async let albumsResp: [String: Any]? = {
            guard let u = URL(string: "https://music.163.com/api/artist/albums/\(pathId)?offset=0&limit=30") else { return nil }
            return await performJSONRequest(u, headers: headers)
        }()

        let (topObj, profObj, albObj) = await (topSongsResp, profileResp, albumsResp)
        let artistObj = (profObj?["artist"] as? [String: Any]) ?? [:]
        let mappedArtist = mapNeteaseArtist(artistObj)
        let hotFromProfile = (profObj?["hotSongs"] as? [[String: Any]]) ?? []
        let songsFromV1 = (topObj?["songs"] as? [[String: Any]]) ?? []

        // Prefer songs that carry album cover metadata; merge covers from profile hotSongs when v1 lacks picUrl.
        var coverBySongId: [String: String] = [:]
        for s in hotFromProfile {
            if let sid = (s["id"] as? NSNumber)?.stringValue,
               let al = (s["al"] as? [String: Any]) ?? (s["album"] as? [String: Any]),
               let pic = normalizeRemoteImageURL(al["picUrl"] as? String, suffix: "?param=400y400") {
                coverBySongId[sid] = pic
            }
        }
        let chosenRawSongs = !songsFromV1.isEmpty ? songsFromV1 : hotFromProfile
        var hotTracks = chosenRawSongs.compactMap { s -> TrackItem? in
            let sid = (s["id"] as? NSNumber)?.stringValue ?? ""
            return mapNeteaseSong(s, fallbackCoverURL: coverBySongId[sid])
        }
        if hotTracks.isEmpty {
            hotTracks = await searchNeteaseTracks(query: artist.name, cookie: cookie)
        }

        let rawAlbums = (albObj?["hotAlbums"] as? [[String: Any]]) ?? (albObj?["albums"] as? [[String: Any]]) ?? []
        let albums = rawAlbums.compactMap { mapNeteaseAlbum($0) }
        let briefDesc = (artistObj["briefDesc"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let resolvedArtist = StreamingArtistItem(
            id: artist.id,
            provider: "netease",
            artistId: artist.artistId,
            name: (mappedArtist?.name.isEmpty == false ? mappedArtist?.name : nil) ?? artist.name,
            avatarURLString: mappedArtist?.avatarURLString ?? artist.avatarURLString,
            albumCount: max(mappedArtist?.albumCount ?? 0, albums.count, artist.albumCount),
            trackCount: max(mappedArtist?.trackCount ?? 0, hotTracks.count, artist.trackCount),
            alias: (mappedArtist?.alias.isEmpty == false ? mappedArtist?.alias : nil) ?? artist.alias
        )
        return StreamingArtistDetail(
            artist: resolvedArtist,
            briefDesc: briefDesc,
            hotTracks: hotTracks,
            albums: albums
        )
    }

    // MARK: QQ Music Albums & Artists

    private func qqDesktopSearch(query: String, searchType: Int, limit: Int, cookie: String) async -> [String: Any]? {
        let uin = Self.extractQqUin(from: cookie)
        let uinNum = uin.isEmpty ? "0" : uin
        let bodyObj: [String: Any] = [
            "comm": [
                "cv": 4747474,
                "ct": 24,
                "format": "json",
                "inCharset": "utf-8",
                "outCharset": "utf-8",
                "notice": 0,
                "platform": "yqq.json",
                "needNewCode": 1,
                "uin": uinNum,
                "g_tk": Self.qqGtk(from: cookie)
            ],
            "req_1": [
                "module": "music.search.SearchCgiService",
                "method": "DoSearchForQQMusicDesktop",
                "param": [
                    "query": query,
                    "page_num": 1,
                    "num_per_page": limit,
                    "search_type": searchType
                ]
            ]
        ]
        guard let url = URL(string: "https://u.y.qq.com/cgi-bin/musicu.fcg"),
              let bodyData = try? JSONSerialization.data(withJSONObject: bodyObj) else {
            return nil
        }
        var headers = qqHeaders(cookie: cookie)
        headers["Content-Type"] = "application/json"
        guard let obj = await performJSONRequest(url, headers: headers, method: "POST", body: bodyData),
              let r1 = obj["req_1"] as? [String: Any],
              let data = r1["data"] as? [String: Any],
              let body = data["body"] as? [String: Any] else {
            return nil
        }
        return body
    }

    private func qqSmartbox(query: String, cookie: String) async -> [String: Any]? {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://c.y.qq.com/splcloud/fcgi-bin/smartbox_new.fcg?key=\(encoded)&format=json&inCharset=utf-8&outCharset=utf-8"),
              let obj = await performJSONRequest(url, headers: qqHeaders(cookie: cookie)) else {
            return nil
        }
        return obj["data"] as? [String: Any]
    }

    func searchQqAlbums(query: String, cookie: String) async -> [StreamingAlbumItem] {
        if let body = await qqDesktopSearch(query: query, searchType: 8, limit: 30, cookie: cookie),
           let albumObj = body["album"] as? [String: Any],
           let list = albumObj["list"] as? [[String: Any]], !list.isEmpty {
            let mapped = list.compactMap { mapQqAlbum($0) }
            if !mapped.isEmpty { return mapped }
        }
        if let sb = await qqSmartbox(query: query, cookie: cookie),
           let albumBox = sb["album"] as? [String: Any],
           let items = albumBox["itemlist"] as? [[String: Any]], !items.isEmpty {
            let mapped = items.compactMap { item -> StreamingAlbumItem? in
                let mid = (item["mid"] as? String) ?? ""
                let name = (item["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !mid.isEmpty, !name.isEmpty else { return nil }
                let singer = (item["singer"] as? String) ?? "Unknown"
                let pic = normalizeRemoteImageURL(item["pic"] as? String)
                    ?? "https://y.gtimg.cn/music/photo_new/T002R500x500M000\(mid).jpg"
                return StreamingAlbumItem(
                    id: "qqmusic:album:\(mid)",
                    provider: "qqmusic",
                    albumId: mid,
                    title: name,
                    artist: singer,
                    artistId: nil,
                    coverURLString: pic,
                    trackCount: 0,
                    releaseDate: "",
                    company: ""
                )
            }
            if !mapped.isEmpty { return mapped }
        }
        let tracks = await searchQqMusic(query: query, cookie: cookie)
        return synthesizeAlbums(from: tracks, provider: "qqmusic")
    }

    func searchQqArtists(query: String, cookie: String) async -> [StreamingArtistItem] {
        if let body = await qqDesktopSearch(query: query, searchType: 9, limit: 30, cookie: cookie),
           let singerObj = body["singer"] as? [String: Any],
           let list = singerObj["list"] as? [[String: Any]], !list.isEmpty {
            let mapped = list.compactMap { mapQqArtist($0) }
            if !mapped.isEmpty { return mapped }
        }
        if let sb = await qqSmartbox(query: query, cookie: cookie),
           let singerBox = sb["singer"] as? [String: Any],
           let items = singerBox["itemlist"] as? [[String: Any]], !items.isEmpty {
            let mapped = items.compactMap { item -> StreamingArtistItem? in
                let mid = (item["mid"] as? String) ?? ""
                let name = (item["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !mid.isEmpty, !name.isEmpty else { return nil }
                let pic = normalizeRemoteImageURL(item["pic"] as? String)
                    ?? "https://y.gtimg.cn/music/photo_new/T001R300x300M000\(mid).jpg"
                return StreamingArtistItem(
                    id: "qqmusic:artist:\(mid)",
                    provider: "qqmusic",
                    artistId: mid,
                    name: name,
                    avatarURLString: pic,
                    albumCount: 0,
                    trackCount: 0,
                    alias: ""
                )
            }
            if !mapped.isEmpty { return mapped }
        }
        let tracks = await searchQqMusic(query: query, cookie: cookie)
        return synthesizeArtists(from: tracks, provider: "qqmusic")
    }

    private func mapQqAlbum(_ raw: [String: Any]) -> StreamingAlbumItem? {
        let mid = (raw["albumMID"] as? String)
            ?? (raw["albumMid"] as? String)
            ?? (raw["album_mid"] as? String)
            ?? (raw["mid"] as? String)
            ?? ""
        let title = ((raw["albumName"] as? String) ?? (raw["albumname"] as? String) ?? (raw["name"] as? String))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !mid.isEmpty, !title.isEmpty else { return nil }
        let singerList = (raw["singer_list"] as? [[String: Any]]) ?? (raw["singer"] as? [[String: Any]]) ?? []
        let singerNames = singerList.compactMap { $0["name"] as? String }.filter { !$0.isEmpty }
        let singer = !singerNames.isEmpty
            ? singerNames.joined(separator: " / ")
            : ((raw["singerName"] as? String) ?? (raw["singername"] as? String) ?? "Unknown")
        let singerMid = (raw["singerMID"] as? String)
            ?? (singerList.first?["mid"] as? String)
        let cover = normalizeRemoteImageURL(raw["albumPic"] as? String)
            ?? "https://y.gtimg.cn/music/photo_new/T002R500x500M000\(mid).jpg"
        let songCount = (raw["song_count"] as? NSNumber)?.intValue
            ?? (raw["songCount"] as? NSNumber)?.intValue
            ?? (raw["total"] as? NSNumber)?.intValue
            ?? 0
        let pubTime = (raw["publicTime"] as? String)
            ?? (raw["pub_time"] as? String)
            ?? (raw["publishDate"] as? String)
            ?? ""
        let company = (raw["company"] as? String) ?? ""
        return StreamingAlbumItem(
            id: "qqmusic:album:\(mid)",
            provider: "qqmusic",
            albumId: mid,
            title: title,
            artist: singer,
            artistId: singerMid,
            coverURLString: cover,
            trackCount: songCount,
            releaseDate: String(pubTime.prefix(10)),
            company: company
        )
    }

    private func mapQqArtist(_ raw: [String: Any]) -> StreamingArtistItem? {
        let mid = (raw["singerMID"] as? String)
            ?? (raw["singerMid"] as? String)
            ?? (raw["singer_mid"] as? String)
            ?? (raw["mid"] as? String)
            ?? ""
        let name = ((raw["singerName"] as? String) ?? (raw["singername"] as? String) ?? (raw["name"] as? String))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !mid.isEmpty, !name.isEmpty else { return nil }
        let avatar = normalizeRemoteImageURL((raw["singerPic"] as? String) ?? (raw["pic"] as? String))
            ?? "https://y.gtimg.cn/music/photo_new/T001R300x300M000\(mid).jpg"
        let albumNum = (raw["albumNum"] as? NSNumber)?.intValue ?? (raw["album_num"] as? NSNumber)?.intValue ?? 0
        let songNum = (raw["songNum"] as? NSNumber)?.intValue ?? (raw["song_num"] as? NSNumber)?.intValue ?? 0
        return StreamingArtistItem(
            id: "qqmusic:artist:\(mid)",
            provider: "qqmusic",
            artistId: mid,
            name: name,
            avatarURLString: avatar,
            albumCount: albumNum,
            trackCount: songNum,
            alias: ""
        )
    }

    func fetchQqAlbumDetail(album: StreamingAlbumItem, cookie: String) async -> StreamingAlbumDetail {
        let encodedMid = album.albumId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? album.albumId
        let headers = qqHeaders(cookie: cookie)
        var tracks: [TrackItem] = []
        var title = album.title
        var artist = album.artist
        var releaseDate = album.releaseDate
        var company = album.company
        var desc = ""

        if let url = URL(string: "https://c.y.qq.com/v8/fcg-bin/fcg_v8_album_info_cp.fcg?albummid=\(encodedMid)&format=json&newsong=1"),
           let obj = await performJSONRequest(url, headers: headers),
           let data = obj["data"] as? [String: Any] {
            if let n = data["name"] as? String, !n.isEmpty { title = n }
            if let s = data["singername"] as? String, !s.isEmpty { artist = s }
            if let d = data["aDate"] as? String, !d.isEmpty { releaseDate = String(d.prefix(10)) }
            if let c = data["company"] as? String, !c.isEmpty { company = c }
            if let ds = data["desc"] as? String { desc = ds.trimmingCharacters(in: .whitespacesAndNewlines) }
            let rawList = (data["list"] as? [[String: Any]]) ?? (data["songlist"] as? [[String: Any]]) ?? []
            tracks = rawList.compactMap { row -> TrackItem? in
                guard var t = Self.mapQqSearchRecord(row) else { return nil }
                if t.album.isEmpty { t.album = title }
                if t.artworkURLString == nil {
                    t.artworkURLString = album.coverURLString ?? "https://y.gtimg.cn/music/photo_new/T002R500x500M000\(album.albumId).jpg"
                }
                return t
            }
        }

        if tracks.isEmpty {
            let searchQuery = album.artist.isEmpty ? album.title : "\(album.artist) \(album.title)"
            let fallbackTracks = await searchQqMusic(query: searchQuery, cookie: cookie)
            tracks = fallbackTracks.filter {
                $0.album.localizedCaseInsensitiveContains(album.title) || album.title.localizedCaseInsensitiveContains($0.album)
            }
            if tracks.isEmpty { tracks = Array(fallbackTracks.prefix(12)) }
        }

        let resolvedAlbum = StreamingAlbumItem(
            id: album.id,
            provider: "qqmusic",
            albumId: album.albumId,
            title: title,
            artist: artist,
            artistId: album.artistId,
            coverURLString: album.coverURLString ?? "https://y.gtimg.cn/music/photo_new/T002R500x500M000\(album.albumId).jpg",
            trackCount: max(album.trackCount, tracks.count),
            releaseDate: releaseDate,
            company: company
        )
        return StreamingAlbumDetail(album: resolvedAlbum, description: desc, tracks: tracks)
    }

    func fetchQqArtistDetail(artist: StreamingArtistItem, cookie: String) async -> StreamingArtistDetail {
        let encodedMid = artist.artistId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? artist.artistId
        let headers = qqHeaders(cookie: cookie)

        async let tracksResp: [String: Any]? = {
            guard let u = URL(string: "https://c.y.qq.com/v8/fcg-bin/fcg_v8_singer_track_cp.fcg?singermid=\(encodedMid)&order=listen&begin=0&num=40&format=json") else { return nil }
            return await performJSONRequest(u, headers: headers)
        }()
        async let albumsResp: [String: Any]? = {
            guard let u = URL(string: "https://c.y.qq.com/v8/fcg-bin/fcg_v8_singer_album.fcg?singermid=\(encodedMid)&order=time&begin=0&num=30&format=json") else { return nil }
            return await performJSONRequest(u, headers: headers)
        }()

        let (tObj, aObj) = await (tracksResp, albumsResp)
        let tData = (tObj?["data"] as? [String: Any]) ?? [:]
        let aData = (aObj?["data"] as? [String: Any]) ?? [:]

        let rawTracks = (tData["list"] as? [[String: Any]]) ?? []
        var hotTracks = rawTracks.compactMap { item -> TrackItem? in
            let row = (item["musicData"] as? [String: Any]) ?? item
            return Self.mapQqSearchRecord(row)
        }

        let rawAlbums = (aData["list"] as? [[String: Any]]) ?? []
        var albums = rawAlbums.compactMap { item -> StreamingAlbumItem? in
            let row = (item["album"] as? [String: Any]) ?? item
            return mapQqAlbum(row)
        }

        if hotTracks.isEmpty {
            let searched = await searchQqMusic(query: artist.name, cookie: cookie)
            let filtered = searched.filter { $0.artist.localizedCaseInsensitiveContains(artist.name) }
            hotTracks = filtered.isEmpty ? searched : filtered
        }
        if albums.isEmpty && !hotTracks.isEmpty {
            albums = synthesizeAlbums(from: hotTracks, provider: "qqmusic")
        }

        let singerName = (tData["singer_name"] as? String)
            ?? (aData["singer_name"] as? String)
            ?? artist.name
        let briefDesc = (tData["singer_brief"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let isLikelyQqMid = artist.artistId.count >= 10 && artist.artistId.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        let avatar = artist.avatarURLString
            ?? (isLikelyQqMid ? "https://y.gtimg.cn/music/photo_new/T001R300x300M000\(artist.artistId).jpg" : nil)
            ?? hotTracks.first?.artworkURLString

        let totalTracks = max((tData["total"] as? NSNumber)?.intValue ?? 0, hotTracks.count, artist.trackCount)
        let totalAlbums = max((aData["total"] as? NSNumber)?.intValue ?? 0, albums.count, artist.albumCount)

        let resolvedArtist = StreamingArtistItem(
            id: artist.id,
            provider: "qqmusic",
            artistId: artist.artistId,
            name: singerName.isEmpty ? artist.name : singerName,
            avatarURLString: avatar,
            albumCount: totalAlbums,
            trackCount: totalTracks,
            alias: artist.alias
        )
        return StreamingArtistDetail(
            artist: resolvedArtist,
            briefDesc: briefDesc,
            hotTracks: hotTracks,
            albums: albums
        )
    }

    // MARK: Bilibili Artists (UP Hosts) & Collections

    func searchBilibiliArtists(query: String, cookie: String) async -> [StreamingArtistItem] {
        if let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let url = URL(string: "https://api.bilibili.com/x/web-interface/search/type?search_type=bili_user&keyword=\(encoded)&page=1&page_size=25") {
            let effCookie = await effectiveBilibiliCookie(userCookie: cookie)
            var headers: [String: String] = [
                "Referer": "https://search.bilibili.com/upuser?keyword=\(encoded)",
                "Origin": "https://www.bilibili.com",
                "User-Agent": desktopUA
            ]
            if !effCookie.isEmpty { headers["Cookie"] = effCookie }
            if let obj = await performJSONRequest(url, headers: headers),
               (obj["code"] as? NSNumber)?.intValue == 0,
               let d = obj["data"] as? [String: Any],
               let result = d["result"] as? [[String: Any]], !result.isEmpty {
                let mapped = result.compactMap { row -> StreamingArtistItem? in
                    let mid = (row["mid"] as? NSNumber)?.stringValue ?? (row["mid"] as? String) ?? ""
                    let uname = Self.stripHtmlTags((row["uname"] as? String) ?? "")
                    guard !mid.isEmpty, !uname.isEmpty else { return nil }
                    let upic = normalizeRemoteImageURL(row["upic"] as? String)
                    let usign = (row["usign"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let videos = (row["videos"] as? NSNumber)?.intValue ?? 0
                    return StreamingArtistItem(
                        id: "bilibili:artist:\(mid)",
                        provider: "bilibili",
                        artistId: mid,
                        name: uname,
                        avatarURLString: upic,
                        albumCount: 0,
                        trackCount: videos,
                        alias: usign
                    )
                }
                if !mapped.isEmpty { return mapped }
            }
        }
        let tracks = await searchBilibili(query: query, cookie: cookie)
        return synthesizeArtists(from: tracks, provider: "bilibili")
    }

    func searchBilibiliAlbums(query: String, cookie: String) async -> [StreamingAlbumItem] {
        let tracks = await searchBilibili(query: query, cookie: cookie)
        return tracks.map { t in
            StreamingAlbumItem(
                id: "bilibili:album:\(t.providerTrackId)",
                provider: "bilibili",
                albumId: t.providerTrackId,
                title: t.title,
                artist: t.artist,
                artistId: nil,
                coverURLString: t.artworkURLString,
                trackCount: 1,
                releaseDate: "",
                company: Loc.t("Bilibili 合集 / 分 P", "Bilibili Collection / Parts")
            )
        }
    }

    func fetchBilibiliAlbumDetail(album: StreamingAlbumItem, cookie: String) async -> StreamingAlbumDetail {
        let bvid = album.albumId
        let effCookie = await effectiveBilibiliCookie(userCookie: cookie)
        var headers: [String: String] = [
            "Referer": "https://www.bilibili.com/video/\(bvid)",
            "Origin": "https://www.bilibili.com",
            "User-Agent": desktopUA
        ]
        if !effCookie.isEmpty { headers["Cookie"] = effCookie }

        var tracks: [TrackItem] = []
        var title = album.title
        var artist = album.artist
        var cover = album.coverURLString
        var desc = ""

        if let url = URL(string: "https://api.bilibili.com/x/web-interface/view?bvid=\(bvid)"),
           let obj = await performJSONRequest(url, headers: headers),
           (obj["code"] as? NSNumber)?.intValue == 0,
           let d = obj["data"] as? [String: Any] {
            if let t = d["title"] as? String, !t.isEmpty { title = Self.stripHtmlTags(t) }
            if let owner = d["owner"] as? [String: Any], let name = owner["name"] as? String, !name.isEmpty {
                artist = name
            }
            if let pic = normalizeRemoteImageURL(d["pic"] as? String) { cover = pic }
            if let ds = d["desc"] as? String { desc = ds.trimmingCharacters(in: .whitespacesAndNewlines) }

            if let ugc = d["ugc_season"] as? [String: Any],
               let sections = ugc["sections"] as? [[String: Any]] {
                if let sTitle = ugc["title"] as? String, !sTitle.isEmpty { title = sTitle }
                for sec in sections {
                    let episodes = sec["episodes"] as? [[String: Any]] ?? []
                    for ep in episodes {
                        guard let epBvid = ep["bvid"] as? String, !epBvid.isEmpty else { continue }
                        let epTitle = Self.stripHtmlTags((ep["title"] as? String) ?? title)
                        let arc = ep["arc"] as? [String: Any] ?? [:]
                        let epDur = (arc["duration"] as? NSNumber)?.doubleValue ?? 0
                        let epCover = normalizeRemoteImageURL(arc["pic"] as? String) ?? cover
                        tracks.append(TrackItem(
                            id: "bili:\(epBvid)",
                            filePath: "https://www.bilibili.com/video/\(epBvid)",
                            title: epTitle,
                            artist: artist,
                            album: title,
                            durationSeconds: epDur,
                            sampleRate: 48000,
                            format: "BILI",
                            artworkData: nil,
                            isFavorite: false,
                            playCount: 0,
                            addedAt: Date().timeIntervalSince1970,
                            isStreaming: true,
                            providerName: "bilibili",
                            providerTrackId: epBvid,
                            artworkURLString: epCover,
                            remoteStreamURLString: nil
                        ))
                    }
                }
            }

            if tracks.isEmpty {
                let dur = (d["duration"] as? NSNumber)?.doubleValue ?? 0
                let pages = d["pages"] as? [[String: Any]] ?? []
                if pages.count > 1 {
                    for (idx, p) in pages.enumerated() {
                        let pPart = Self.stripHtmlTags((p["part"] as? String) ?? "P\(idx + 1)")
                        let pDur = (p["duration"] as? NSNumber)?.doubleValue ?? dur
                        tracks.append(TrackItem(
                            id: "bili:\(bvid):p\(idx + 1)",
                            filePath: "https://www.bilibili.com/video/\(bvid)?p=\(idx + 1)",
                            title: pPart,
                            artist: artist,
                            album: title,
                            durationSeconds: pDur,
                            sampleRate: 48000,
                            format: "BILI",
                            artworkData: nil,
                            isFavorite: false,
                            playCount: 0,
                            addedAt: Date().timeIntervalSince1970,
                            isStreaming: true,
                            providerName: "bilibili",
                            providerTrackId: bvid,
                            artworkURLString: cover,
                            remoteStreamURLString: nil
                        ))
                    }
                } else {
                    tracks.append(TrackItem(
                        id: "bili:\(bvid)",
                        filePath: "https://www.bilibili.com/video/\(bvid)",
                        title: title,
                        artist: artist,
                        album: Loc.t("Bilibili 音频", "Bilibili Audio"),
                        durationSeconds: dur,
                        sampleRate: 48000,
                        format: "BILI",
                        artworkData: nil,
                        isFavorite: false,
                        playCount: 0,
                        addedAt: Date().timeIntervalSince1970,
                        isStreaming: true,
                        providerName: "bilibili",
                        providerTrackId: bvid,
                        artworkURLString: cover,
                        remoteStreamURLString: nil
                    ))
                }
            }
        }

        let resolvedAlbum = StreamingAlbumItem(
            id: album.id,
            provider: "bilibili",
            albumId: bvid,
            title: title,
            artist: artist,
            artistId: album.artistId,
            coverURLString: cover,
            trackCount: max(1, tracks.count),
            releaseDate: album.releaseDate,
            company: album.company
        )
        return StreamingAlbumDetail(album: resolvedAlbum, description: desc, tracks: tracks)
    }

    func fetchBilibiliArtistDetail(artist: StreamingArtistItem, cookie: String) async -> StreamingArtistDetail {
        let effCookie = await effectiveBilibiliCookie(userCookie: cookie)
        var headers: [String: String] = [
            "Referer": "https://space.bilibili.com/\(artist.artistId)/video",
            "Origin": "https://space.bilibili.com",
            "User-Agent": desktopUA
        ]
        if !effCookie.isEmpty { headers["Cookie"] = effCookie }

        var hotTracks: [TrackItem] = []
        if let mid = artist.artistId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let url = URL(string: "https://api.bilibili.com/x/space/arc/search?mid=\(mid)&ps=30&tid=0&pn=1&order=click"),
           let obj = await performJSONRequest(url, headers: headers),
           (obj["code"] as? NSNumber)?.intValue == 0,
           let d = obj["data"] as? [String: Any],
           let list = d["list"] as? [String: Any],
           let vlist = list["vlist"] as? [[String: Any]] {
            hotTracks = vlist.compactMap { row -> TrackItem? in
                guard let bvid = row["bvid"] as? String, !bvid.isEmpty,
                      let rawTitle = row["title"] as? String else { return nil }
                let cleanTitle = Self.stripHtmlTags(rawTitle)
                let pic = normalizeRemoteImageURL(row["pic"] as? String)
                let dur = Self.parseColonDuration(row["length"])
                let author = (row["author"] as? String) ?? artist.name
                return TrackItem(
                    id: "bili:\(bvid)",
                    filePath: "https://www.bilibili.com/video/\(bvid)",
                    title: cleanTitle,
                    artist: author,
                    album: Loc.t("Bilibili 音频", "Bilibili Audio"),
                    durationSeconds: dur,
                    sampleRate: 48000,
                    format: "BILI",
                    artworkData: nil,
                    isFavorite: false,
                    playCount: 0,
                    addedAt: Date().timeIntervalSince1970,
                    isStreaming: true,
                    providerName: "bilibili",
                    providerTrackId: bvid,
                    artworkURLString: pic,
                    remoteStreamURLString: nil
                )
            }
        }

        if hotTracks.isEmpty {
            let searched = await searchBilibili(query: artist.name, cookie: cookie)
            let matched = searched.filter { $0.artist.localizedCaseInsensitiveContains(artist.name) }
            hotTracks = matched.isEmpty ? searched : matched
        }

        let albums = hotTracks.prefix(12).map { t in
            StreamingAlbumItem(
                id: "bilibili:album:\(t.providerTrackId)",
                provider: "bilibili",
                albumId: t.providerTrackId,
                title: t.title,
                artist: t.artist,
                artistId: artist.artistId,
                coverURLString: t.artworkURLString,
                trackCount: 1,
                releaseDate: "",
                company: Loc.t("Bilibili 投稿", "Bilibili Upload")
            )
        }
        let resolvedArtist = StreamingArtistItem(
            id: artist.id,
            provider: "bilibili",
            artistId: artist.artistId,
            name: artist.name,
            avatarURLString: artist.avatarURLString ?? hotTracks.first?.artworkURLString,
            albumCount: albums.count,
            trackCount: max(artist.trackCount, hotTracks.count),
            alias: artist.alias
        )
        return StreamingArtistDetail(
            artist: resolvedArtist,
            briefDesc: artist.alias,
            hotTracks: hotTracks,
            albums: albums
        )
    }

    // MARK: Apple / iTunes Tracks / Albums / Artists

    func searchItunesTracks(query: String) async -> [TrackItem] {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://itunes.apple.com/search?term=\(encoded)&media=music&entity=song&limit=25"),
              let obj = await performJSONRequest(url),
              let arr = obj["results"] as? [[String: Any]] else {
            return []
        }
        return arr.compactMap { mapItunesTrack($0) }
    }

    func searchItunesAlbums(query: String) async -> [StreamingAlbumItem] {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://itunes.apple.com/search?term=\(encoded)&media=music&entity=album&limit=30"),
              let obj = await performJSONRequest(url),
              let arr = obj["results"] as? [[String: Any]] else {
            return []
        }
        return arr.compactMap { mapItunesAlbum($0) }
    }

    func searchItunesArtists(query: String) async -> [StreamingArtistItem] {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let artistURL = URL(string: "https://itunes.apple.com/search?term=\(encoded)&media=music&entity=musicArtist&limit=25"),
              let albumURL = URL(string: "https://itunes.apple.com/search?term=\(encoded)&media=music&entity=album&limit=30") else {
            return []
        }
        async let artistsReq = performJSONRequest(artistURL)
        async let albumsReq = performJSONRequest(albumURL)
        let (artistObj, albumObj) = await (artistsReq, albumsReq)

        let albumRows = (albumObj?["results"] as? [[String: Any]]) ?? []
        var coverByArtistId: [String: String] = [:]
        var coverByArtistName: [String: String] = [:]
        var albumCountByArtistId: [String: Int] = [:]
        for row in albumRows {
            let aid = (row["artistId"] as? NSNumber)?.stringValue ?? ""
            let aName = (row["artistName"] as? String)?.lowercased() ?? ""
            let art = (row["artworkUrl100"] as? String)?.replacingOccurrences(of: "100x100bb", with: "500x500bb")
            if !aid.isEmpty {
                albumCountByArtistId[aid, default: 0] += 1
                if let art = art, coverByArtistId[aid] == nil { coverByArtistId[aid] = art }
            }
            if !aName.isEmpty, let art = art, coverByArtistName[aName] == nil {
                coverByArtistName[aName] = art
            }
        }

        let artistRows = (artistObj?["results"] as? [[String: Any]]) ?? []
        let mapped = artistRows.compactMap { row -> StreamingArtistItem? in
            let aid = (row["artistId"] as? NSNumber)?.stringValue ?? ""
            let name = (row["artistName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !aid.isEmpty, !name.isEmpty else { return nil }
            let genre = (row["primaryGenreName"] as? String) ?? ""
            let avatar = coverByArtistId[aid] ?? coverByArtistName[name.lowercased()]
            return StreamingArtistItem(
                id: "itunes:artist:\(aid)",
                provider: "itunes",
                artistId: aid,
                name: name,
                avatarURLString: avatar,
                albumCount: albumCountByArtistId[aid] ?? 0,
                trackCount: 0,
                alias: genre
            )
        }
        if !mapped.isEmpty { return mapped }

        let tracks = await searchItunesTracks(query: query)
        return synthesizeArtists(from: tracks, provider: "itunes")
    }

    private func mapItunesTrack(_ r: [String: Any]) -> TrackItem? {
        guard let tid = (r["trackId"] as? NSNumber)?.intValue ?? (r["trackId"] as? Int),
              let name = r["trackName"] as? String, !name.isEmpty else {
            return nil
        }
        let artist = r["artistName"] as? String ?? "Unknown"
        let album = r["collectionName"] as? String ?? ""
        let durMs = (r["trackTimeMillis"] as? NSNumber)?.doubleValue ?? 30000
        let preview = r["previewUrl"] as? String
        let rawArt = r["artworkUrl100"] as? String
        let art = rawArt?.replacingOccurrences(of: "100x100bb", with: "400x400bb")
        return TrackItem(
            id: "it:\(tid)",
            filePath: preview ?? "",
            title: name,
            artist: artist,
            album: album,
            durationSeconds: durMs / 1000.0,
            sampleRate: 44100,
            format: "AAC",
            artworkData: nil,
            isFavorite: false,
            playCount: 0,
            addedAt: Date().timeIntervalSince1970,
            isStreaming: true,
            providerName: "itunes",
            providerTrackId: "\(tid)",
            artworkURLString: art,
            remoteStreamURLString: preview
        )
    }

    private func mapItunesAlbum(_ r: [String: Any]) -> StreamingAlbumItem? {
        guard let cid = (r["collectionId"] as? NSNumber)?.stringValue,
              let name = (r["collectionName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else {
            return nil
        }
        let artist = (r["artistName"] as? String) ?? "Unknown"
        let artistId = (r["artistId"] as? NSNumber)?.stringValue
        let cover = (r["artworkUrl100"] as? String)?.replacingOccurrences(of: "100x100bb", with: "600x600bb")
        let trackCount = (r["trackCount"] as? NSNumber)?.intValue ?? 0
        let releaseDate = String(((r["releaseDate"] as? String) ?? "").prefix(10))
        let company = (r["copyright"] as? String) ?? (r["primaryGenreName"] as? String) ?? ""
        return StreamingAlbumItem(
            id: "itunes:album:\(cid)",
            provider: "itunes",
            albumId: cid,
            title: name,
            artist: artist,
            artistId: artistId,
            coverURLString: cover,
            trackCount: trackCount,
            releaseDate: releaseDate,
            company: company
        )
    }

    func fetchItunesAlbumDetail(album: StreamingAlbumItem) async -> StreamingAlbumDetail {
        guard let encodedId = album.albumId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://itunes.apple.com/lookup?id=\(encodedId)&entity=song"),
              let obj = await performJSONRequest(url),
              let results = obj["results"] as? [[String: Any]] else {
            return StreamingAlbumDetail(album: album, description: "", tracks: [])
        }
        let collectionRow = results.first { ($0["wrapperType"] as? String) == "collection" }
        let updatedAlbum = collectionRow.flatMap { mapItunesAlbum($0) } ?? album
        let tracks = results.filter { ($0["wrapperType"] as? String) == "track" }.compactMap { mapItunesTrack($0) }
        return StreamingAlbumDetail(album: updatedAlbum, description: "", tracks: tracks)
    }

    func fetchItunesArtistDetail(artist: StreamingArtistItem) async -> StreamingArtistDetail {
        let encodedId = artist.artistId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? artist.artistId
        async let songsResp: [String: Any]? = {
            guard let u = URL(string: "https://itunes.apple.com/lookup?id=\(encodedId)&entity=song&limit=40") else { return nil }
            return await performJSONRequest(u)
        }()
        async let albumsResp: [String: Any]? = {
            guard let u = URL(string: "https://itunes.apple.com/lookup?id=\(encodedId)&entity=album&limit=25") else { return nil }
            return await performJSONRequest(u)
        }()
        let (songsObj, albumsObj) = await (songsResp, albumsResp)
        let songRows = (songsObj?["results"] as? [[String: Any]]) ?? []
        let albumRows = (albumsObj?["results"] as? [[String: Any]]) ?? []

        let artistRow = songRows.first { ($0["wrapperType"] as? String) == "artist" }
            ?? albumRows.first { ($0["wrapperType"] as? String) == "artist" }
        let hotTracks = songRows.filter { ($0["wrapperType"] as? String) == "track" }.compactMap { mapItunesTrack($0) }
        let albums = albumRows.filter { ($0["wrapperType"] as? String) == "collection" }.compactMap { mapItunesAlbum($0) }

        let resolvedArtist = StreamingArtistItem(
            id: artist.id,
            provider: "itunes",
            artistId: artist.artistId,
            name: (artistRow?["artistName"] as? String) ?? artist.name,
            avatarURLString: artist.avatarURLString ?? albums.first?.coverURLString ?? hotTracks.first?.artworkURLString,
            albumCount: max(artist.albumCount, albums.count),
            trackCount: max(artist.trackCount, hotTracks.count),
            alias: (artistRow?["primaryGenreName"] as? String) ?? artist.alias
        )
        return StreamingArtistDetail(
            artist: resolvedArtist,
            briefDesc: resolvedArtist.alias,
            hotTracks: hotTracks,
            albums: albums
        )
    }

    // MARK: Track-Derived Fallbacks

    private func synthesizeAlbums(from tracks: [TrackItem], provider: String) -> [StreamingAlbumItem] {
        var seen = Set<String>()
        var result: [StreamingAlbumItem] = []
        var counts: [String: Int] = [:]
        for t in tracks {
            let name = t.album.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            counts[name.lowercased(), default: 0] += 1
        }
        for t in tracks {
            let albumTitle = t.album.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !albumTitle.isEmpty else { continue }
            let key = albumTitle.lowercased()
            if seen.contains(key) { continue }
            seen.insert(key)
            let extractedMid: String = {
                if let art = t.artworkURLString,
                   let range = art.range(of: "T002R300x300M000") ?? art.range(of: "T002R500x500M000") {
                    let after = art[range.upperBound...]
                    if let dot = after.firstIndex(of: ".") {
                        return String(after[..<dot])
                    }
                }
                return t.providerTrackId
            }()
            result.append(StreamingAlbumItem(
                id: "\(provider):album:\(extractedMid)",
                provider: provider,
                albumId: extractedMid,
                title: albumTitle,
                artist: t.artist,
                artistId: nil,
                coverURLString: t.artworkURLString,
                trackCount: counts[key] ?? 1,
                releaseDate: "",
                company: ""
            ))
        }
        return result
    }

    private func synthesizeArtists(from tracks: [TrackItem], provider: String) -> [StreamingArtistItem] {
        var seen = Set<String>()
        var result: [StreamingArtistItem] = []
        var counts: [String: Int] = [:]
        for t in tracks {
            let key = t.artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !key.isEmpty { counts[key, default: 0] += 1 }
        }
        for t in tracks {
            let name = t.artist.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = name.lowercased()
            guard !name.isEmpty, name != "Unknown", !seen.contains(key) else { continue }
            seen.insert(key)
            result.append(StreamingArtistItem(
                id: "\(provider):artist:\(name)",
                provider: provider,
                artistId: name,
                name: name,
                avatarURLString: t.artworkURLString,
                albumCount: 0,
                trackCount: counts[key] ?? 1,
                alias: ""
            ))
        }
        return result
    }
}

// MARK: - Interactive WebKit Cookie Capture Sheet for QR Login

struct StreamingWebLoginView: NSViewRepresentable {
    let targetURL: URL
    let provider: String // "netease", "qqmusic", "bilibili"
    let onCookiesCaptured: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(provider: provider, onCookiesCaptured: onCookiesCaptured)
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let web = WKWebView(frame: .zero, configuration: config)
        web.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
        web.navigationDelegate = context.coordinator
        web.load(URLRequest(url: targetURL))
        context.coordinator.startPolling(webView: web)
        return web
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        coordinator.stopPolling()
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let provider: String
        let onCookiesCaptured: (String) -> Void
        private var timer: Timer?
        private var captured = false

        init(provider: String, onCookiesCaptured: @escaping (String) -> Void) {
            self.provider = provider
            self.onCookiesCaptured = onCookiesCaptured
        }

        func startPolling(webView: WKWebView) {
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self, weak webView] _ in
                guard let self = self, let webView = webView, !self.captured else { return }
                self.inspectCookies(webView.configuration.websiteDataStore.httpCookieStore)
            }
        }

        func stopPolling() {
            timer?.invalidate()
            timer = nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            inspectCookies(webView.configuration.websiteDataStore.httpCookieStore)
        }

        private func inspectCookies(_ store: WKHTTPCookieStore) {
            store.getAllCookies { [weak self] cookies in
                guard let self = self, !self.captured else { return }
                switch self.provider {
                case "netease":
                    let match = cookies.filter { $0.domain.contains("163.com") }
                    if match.contains(where: { $0.name == "MUSIC_U" && !$0.value.isEmpty }) {
                        let header = match.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                        self.captured = true
                        DispatchQueue.main.async { self.onCookiesCaptured(header) }
                    }
                case "qqmusic":
                    let match = cookies.filter { $0.domain.contains("qq.com") }
                    let hasKey = match.contains { ["qqmusic_key", "qm_keyst", "p_skey"].contains($0.name) && !$0.value.isEmpty }
                    let hasUin = match.contains { ["uin", "p_uin", "wxuin"].contains($0.name) && !$0.value.isEmpty }
                    if hasKey && hasUin {
                        let header = match.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                        self.captured = true
                        DispatchQueue.main.async { self.onCookiesCaptured(header) }
                    }
                case "bilibili":
                    let match = cookies.filter { $0.domain.contains("bilibili.com") }
                    if match.contains(where: { $0.name == "SESSDATA" && !$0.value.isEmpty }) {
                        let header = match.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                        self.captured = true
                        DispatchQueue.main.async { self.onCookiesCaptured(header) }
                    }
                default:
                    break
                }
            }
        }
    }
}
