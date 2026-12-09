import Foundation
import AppKit
import SwiftUI
import CoreImage
import WebKit

struct StreamingPlaylistSummary: Identifiable, Hashable {
    let id: String
    let provider: String // "netease", "qqmusic", "bilibili"
    let title: String
    let trackCount: Int
    let coverURLString: String?
    let creator: String
    let isOwned: Bool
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
            return (-1, "无效二维码 Key", nil)
        }
        var req = URLRequest(url: url)
        req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return (-1, "网络轮询失败", nil)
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
        let nick = (profile?["nickname"] as? String) ?? "网易云用户 \(uidNum.stringValue)"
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

    private func mapNeteaseSong(_ s: [String: Any]) -> TrackItem? {
        guard let idNum = s["id"] as? NSNumber else { return nil }
        let sid = idNum.stringValue
        let name = s["name"] as? String ?? "Unknown"
        let ar = (s["ar"] as? [[String: Any]]) ?? (s["artists"] as? [[String: Any]]) ?? []
        let artist = ar.compactMap { $0["name"] as? String }.joined(separator: " / ")
        let al = (s["al"] as? [String: Any]) ?? (s["album"] as? [String: Any]) ?? [:]
        let album = al["name"] as? String ?? ""
        let cover = (al["picUrl"] as? String).map { $0.replacingOccurrences(of: "http://", with: "https://") + "?param=400y400" }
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
            return (-1, "无效 Key", nil, nil)
        }
        guard let (data, resp) = try? await URLSession.shared.data(from: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = obj["data"] as? [String: Any] else {
            return (-1, "轮询失败", nil, nil)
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
                creator: "Bilibili 收藏夹",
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
                album: "Bilibili 收藏夹",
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
