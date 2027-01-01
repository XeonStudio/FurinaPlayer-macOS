import SwiftUI
import WebKit
import Combine
import AppKit
import FurinaAudioBridge

// MARK: - Custom URL Scheme Handler (serves NowPlayingThemes from Bundle / local workspace)

private final class CoverTaskTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var active: Set<ObjectIdentifier> = []

    func insert(_ id: ObjectIdentifier) {
        lock.lock()
        active.insert(id)
        lock.unlock()
    }

    func contains(_ id: ObjectIdentifier) -> Bool {
        lock.lock()
        let result = active.contains(id)
        lock.unlock()
        return result
    }

    func remove(_ id: ObjectIdentifier) -> Bool {
        lock.lock()
        let removed = active.remove(id) != nil
        lock.unlock()
        return removed
    }
}

final class NowPlayingThemeSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "furina-theme"
    private static let coverAllowedChars = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_.~"))

    private weak var vm: PlayerViewModel?
    private let taskTracker = CoverTaskTracker()

    init(vm: PlayerViewModel? = nil) {
        self.vm = vm
        super.init()
    }

    static func coverURL(for trackId: String, size: Int = 112, revision: Int = 0, mode: NowPlayingLayoutMode = .auditionDaw) -> String {
        let b64 = Data(trackId.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let host = (mode == .pptSlide) ? "powerpoint" : "audition"
        if revision > 0 {
            return "\(scheme)://\(host)/__furina_cover?id=\(b64)&s=\(size)&v=\(revision)"
        }
        return "\(scheme)://\(host)/__furina_cover?id=\(b64)&s=\(size)"
    }

    private static func decodeBase64URL(_ b64url: String) -> String? {
        var b64 = b64url
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem > 0 { b64 += String(repeating: "=", count: 4 - rem) }
        guard let data = Data(base64Encoded: b64) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static var themesRootURL: URL? = {
        let fm = FileManager.default
        if let bundleRes = Bundle.main.resourceURL?.appendingPathComponent("NowPlayingThemes"),
           fm.fileExists(atPath: bundleRes.appendingPathComponent("AuditionDaw/index.html").path) {
            return bundleRes
        }
        let cwdCandidate = URL(fileURLWithPath: fm.currentDirectoryPath)
            .appendingPathComponent("Sources/FurinaPlayerApp/Resources/NowPlayingThemes")
        if fm.fileExists(atPath: cwdCandidate.appendingPathComponent("AuditionDaw/index.html").path) {
            return cwdCandidate
        }
        if let exeDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            var dir = exeDir
            for _ in 0..<5 {
                let candidate = dir.appendingPathComponent("Sources/FurinaPlayerApp/Resources/NowPlayingThemes")
                if fm.fileExists(atPath: candidate.appendingPathComponent("AuditionDaw/index.html").path) {
                    return candidate
                }
                dir.deleteLastPathComponent()
            }
        }
        return nil
    }()

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              let host = url.host else {
            urlSchemeTask.didFailWithError(NSError(domain: NSURLErrorDomain, code: NSURLErrorFileDoesNotExist))
            return
        }

        if host == "cover" || url.path == "/__furina_cover" {
            handleCoverRequest(url: url, urlSchemeTask: urlSchemeTask)
            return
        }

        guard let root = Self.themesRootURL else {
            urlSchemeTask.didFailWithError(NSError(domain: NSURLErrorDomain, code: NSURLErrorFileDoesNotExist))
            return
        }

        let folderName = (host == "powerpoint") ? "PowerPointTheme" : "AuditionDaw"
        var relPath = url.path
        while relPath.hasPrefix("/") { relPath.removeFirst() }
        if relPath.isEmpty { relPath = "index.html" }

        let baseDir = root.appendingPathComponent(folderName).standardizedFileURL
        let fileURL = baseDir.appendingPathComponent(relPath).standardizedFileURL
        guard fileURL.path.hasPrefix(baseDir.path),
              let data = try? Data(contentsOf: fileURL) else {
            let resp = HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil)!
            urlSchemeTask.didReceive(resp)
            urlSchemeTask.didFinish()
            return
        }

        let ext = fileURL.pathExtension.lowercased()
        let mime: String
        switch ext {
        case "html", "htm": mime = "text/html; charset=utf-8"
        case "css": mime = "text/css; charset=utf-8"
        case "js": mime = "application/javascript; charset=utf-8"
        case "png": mime = "image/png"
        case "jpg", "jpeg": mime = "image/jpeg"
        case "webp": mime = "image/webp"
        case "gif": mime = "image/gif"
        case "svg": mime = "image/svg+xml"
        case "woff2": mime = "font/woff2"
        case "woff": mime = "font/woff"
        case "ttf": mime = "font/ttf"
        case "otf": mime = "font/otf"
        case "json": mime = "application/json; charset=utf-8"
        default: mime = "application/octet-stream"
        }

        let headers: [String: String] = [
            "Content-Type": mime,
            "Content-Length": "\(data.count)",
            "Cache-Control": "no-cache"
        ]
        if let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers) {
            urlSchemeTask.didReceive(resp)
        }
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        _ = taskTracker.remove(ObjectIdentifier(urlSchemeTask))
    }

    private func handleCoverRequest(url: URL, urlSchemeTask: WKURLSchemeTask) {
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let trackId: String
        if let encodedId = comps?.queryItems?.first(where: { $0.name == "id" })?.value,
           let decoded = Self.decodeBase64URL(encodedId) {
            trackId = decoded
        } else {
            var rawPath = url.path
            while rawPath.hasPrefix("/") { rawPath.removeFirst() }
            trackId = rawPath
        }
        let sizeParam = comps?.queryItems?.first(where: { $0.name == "s" })?.value.flatMap(Int.init) ?? 112
        let targetDim = max(48, min(600, sizeParam))

        let key = ObjectIdentifier(urlSchemeTask)
        let tracker = taskTracker
        tracker.insert(key)

        let cachedImage: NSImage?
        let track: TrackItem?
        if let vm = vm {
            if let img = vm.artworkCache[trackId] {
                cachedImage = img
            } else if vm.currentTrack?.id == trackId, let cur = vm.currentArtwork {
                cachedImage = cur
            } else if vm.featuredTrack?.id == trackId, let feat = vm.featuredArtwork {
                cachedImage = feat
            } else {
                cachedImage = nil
            }
            if vm.currentTrack?.id == trackId {
                track = vm.currentTrack
            } else {
                track = vm.playbackQueue.first(where: { $0.id == trackId })
                    ?? vm.tracks.first(where: { $0.id == trackId })
            }
        } else {
            cachedImage = nil
            track = nil
        }

        Task.detached(priority: .userInitiated) {
            guard tracker.contains(key) else { return }

            var sourceImage = cachedImage
            if sourceImage == nil, !trackId.isEmpty {
                if let diskData = SettingsStore.shared.loadCachedArtwork(for: trackId),
                   let img = NSImage(data: diskData) {
                    sourceImage = img
                } else if let tr = track, tr.isStreaming,
                          let artStr = tr.artworkURLString, !artStr.isEmpty,
                          let remoteURL = URL(string: artStr) {
                    var req = URLRequest(url: remoteURL)
                    req.timeoutInterval = 8
                    req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
                    switch tr.providerName {
                    case "netease": req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
                    case "qqmusic": req.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
                    case "bilibili": req.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
                    default: break
                    }
                    if let (netData, _) = try? await URLSession.shared.data(for: req),
                       let img = NSImage(data: netData) {
                        sourceImage = img
                    }
                }
            }

            guard tracker.contains(key) else { return }
            let jpgData = sourceImage.flatMap { Self.renderJPEGData(from: $0, maxDimension: targetDim) }

            await MainActor.run {
                guard tracker.remove(key) else { return }

                if let data = jpgData, !data.isEmpty {
                    let headers: [String: String] = [
                        "Content-Type": "image/jpeg",
                        "Content-Length": "\(data.count)",
                        "Cache-Control": "max-age=300",
                        "Access-Control-Allow-Origin": "*"
                    ]
                    if let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers) {
                        urlSchemeTask.didReceive(resp)
                    }
                    urlSchemeTask.didReceive(data)
                    urlSchemeTask.didFinish()
                } else if let resp = HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: ["Access-Control-Allow-Origin": "*"]) {
                    urlSchemeTask.didReceive(resp)
                    urlSchemeTask.didFinish()
                } else {
                    urlSchemeTask.didFinish()
                }
            }
        }
    }

    nonisolated private static func renderJPEGData(from image: NSImage, maxDimension: Int) -> Data? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let srcW = cg.width
        let srcH = cg.height
        guard srcW > 0 && srcH > 0 else { return nil }
        let target = CGFloat(maxDimension)
        let scale = min(1.0, target / CGFloat(max(srcW, srcH)))
        let outW = max(1, Int((CGFloat(srcW) * scale).rounded()))
        let outH = max(1, Int((CGFloat(srcH) * scale).rounded()))

        let finalCG: CGImage
        if outW == srcW && outH == srcH {
            finalCG = cg
        } else if let ctx = CGContext(
            data: nil,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) {
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: outW, height: outH))
            finalCG = ctx.makeImage() ?? cg
        } else {
            finalCG = cg
        }

        let rep = NSBitmapImageRep(cgImage: finalCG)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.84])
    }
}

// MARK: - NSViewRepresentable WKWebView Host

struct NowPlayingWebHostView: NSViewRepresentable {
    @ObservedObject var vm: PlayerViewModel
    let mode: NowPlayingLayoutMode

    func makeCoordinator() -> Coordinator {
        Coordinator(vm: vm)
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(NowPlayingThemeSchemeHandler(vm: vm), forURLScheme: NowPlayingThemeSchemeHandler.scheme)
        let uc = WKUserContentController()
        let bridgeScript = """
        (function() {
          const listeners = [];
          let isDispatchingFromHost = false;
          const origPostMessage = window.postMessage.bind(window);
          function forwardToNative(msg) {
            try {
              const str = (typeof msg === 'string') ? msg : JSON.stringify(msg);
              window.webkit.messageHandlers.furinaHost.postMessage(str);
            } catch (e) {}
          }
          window.postMessage = function(msg, targetOrigin, transfer) {
            if (!isDispatchingFromHost && msg && typeof msg === 'object' && typeof msg.type === 'string' &&
                msg.type.indexOf('furinaplayer:stage-ui:') !== 0 &&
                (msg.type.indexOf('echo:') === 0 ||
                 msg.type.indexOf('furinaplayer:workshop-ui:') === 0 ||
                 msg.type.indexOf('furinaplayer:powerpoint:') === 0 ||
                 msg.type.indexOf('furinaplayer:audition:') === 0 ||
                 msg.type.indexOf('furinaplayer:vst3:') === 0 ||
                 msg.type.indexOf('furina:') === 0)) {
              forwardToNative(msg);
              return;
            }
            return origPostMessage(msg, targetOrigin, transfer);
          };
          window.chrome = window.chrome || {};
          window.chrome.webview = {
            postMessage: forwardToNative,
            addEventListener: function(type, fn) {
              if (type === 'message' && typeof fn === 'function' && listeners.indexOf(fn) === -1) {
                listeners.push(fn);
              }
            },
            removeEventListener: function(type, fn) {
              const idx = listeners.indexOf(fn);
              if (idx >= 0) listeners.splice(idx, 1);
            }
          };
          window.__furinaHostDispatch = function(obj) {
            const ev = { data: obj, source: window };
            for (let i = 0; i < listeners.length; i++) {
              try { listeners[i](ev); } catch (e) {}
            }
            isDispatchingFromHost = true;
            try {
              window.dispatchEvent(new MessageEvent('message', { data: obj, source: window }));
            } catch (e) {} finally {
              isDispatchingFromHost = false;
            }
          };
        })();
        """
        uc.addUserScript(WKUserScript(source: bridgeScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        uc.add(context.coordinator, name: "furinaHost")
        config.userContentController = uc

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        context.coordinator.attach(webView: webView, initialMode: mode)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.syncMode(mode, on: webView)
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.teardown()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "furinaHost")
    }

    // MARK: - Bidirectional Coordinator

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        private let vm: PlayerViewModel
        private weak var webView: WKWebView?
        private var currentMode: NowPlayingLayoutMode?
        private var dawReady = false
        private var meterTimer: Timer?
        private var cancellables: Set<AnyCancellable> = []
        private var lastEnvelopeTrackKey: String = ""
        private var lastLyricsTrackId: String = ""
        private var lastSentQueueSignature: String = ""
        private var sentPausedTelemetryForTrackId: String? = nil
        private var lastPptTelemetryAt: TimeInterval = 0
        private var coverRevisions: [String: Int] = [:]
        private var liveStreamPeakHistory: [Float] = []
        private var liveStreamRmsHistory: [Float] = []
        private var liveStreamSpecCols: [[UInt8]] = []
        private var lastLiveEnvelopePushAt: TimeInterval = 0

        private static let pptPresetFileURL: URL? = {
            guard let appSup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
            let dir = appSup.appendingPathComponent("FurinaPlayer", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir.appendingPathComponent("ppt_preset.json")
        }()

        private static let pptLyricsFontFileURL: URL? = {
            guard let appSup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
            let dir = appSup.appendingPathComponent("FurinaPlayer", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir.appendingPathComponent("ppt_lyrics_font.json")
        }()

        init(vm: PlayerViewModel) {
            self.vm = vm
            super.init()
            subscribeToViewModel()
        }

        func attach(webView: WKWebView, initialMode: NowPlayingLayoutMode) {
            self.webView = webView
            webView.navigationDelegate = self
            vm.activeNowPlayingWebView = webView
            syncMode(initialMode, on: webView)
            startTelemetryTimer()
        }

        func teardown() {
            meterTimer?.invalidate()
            meterTimer = nil
            cancellables.removeAll()
            if vm.activeNowPlayingWebView === webView {
                vm.activeNowPlayingWebView = nil
            }
        }

        func syncMode(_ mode: NowPlayingLayoutMode, on webView: WKWebView) {
            vm.activeNowPlayingWebView = webView
            guard mode == .auditionDaw || mode == .pptSlide else { return }
            if currentMode == mode { return }
            currentMode = mode
            dawReady = false
            lastEnvelopeTrackKey = ""
            lastSentQueueSignature = ""
            sentPausedTelemetryForTrackId = nil
            lastPptTelemetryAt = 0
            let urlStr = (mode == .pptSlide)
                ? "\(NowPlayingThemeSchemeHandler.scheme)://powerpoint/index.html?v=4.0.0"
                : "\(NowPlayingThemeSchemeHandler.scheme)://audition/index.html?v=2.0.0"
            if let url = URL(string: urlStr) {
                webView.load(URLRequest(url: url))
            }
        }

        private func subscribeToViewModel() {
            vm.$currentTrack
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    guard let self = self, self.dawReady else { return }
                    self.liveStreamPeakHistory.removeAll()
                    self.liveStreamRmsHistory.removeAll()
                    self.liveStreamSpecCols.removeAll()
                    self.lastEnvelopeTrackKey = ""
                    self.sentPausedTelemetryForTrackId = nil
                    self.sendFullState()
                }
                .store(in: &cancellables)

            vm.$activeLocalAudioURL
                .receive(on: DispatchQueue.main)
                .sink { [weak self] url in
                    guard let self = self, self.dawReady, url != nil else { return }
                    self.lastEnvelopeTrackKey = ""
                    self.sendEnvelope(force: true)
                    self.sendAudioStatus()
                }
                .store(in: &cancellables)

            vm.$isPlaying
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    guard let self = self, self.dawReady else { return }
                    self.sentPausedTelemetryForTrackId = nil
                    self.sendPlaybackState()
                }
                .store(in: &cancellables)

            vm.$playbackQueue
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    guard let self = self, self.dawReady else { return }
                    self.sendQueue()
                }
                .store(in: &cancellables)

            vm.$currentLyrics
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    guard let self = self, self.dawReady else { return }
                    self.sendLyrics()
                }
                .store(in: &cancellables)

            vm.$artworkCache
                .debounce(for: .milliseconds(80), scheduler: DispatchQueue.main)
                .sink { [weak self] _ in
                    guard let self = self, self.dawReady else { return }
                    if let tid = (self.vm.currentTrack ?? self.vm.tracks.first)?.id {
                        self.coverRevisions[tid, default: 0] += 1
                    }
                    self.sendCover()
                }
                .store(in: &cancellables)

            vm.$currentArtwork
                .debounce(for: .milliseconds(50), scheduler: DispatchQueue.main)
                .sink { [weak self] img in
                    guard let self = self, self.dawReady, img != nil else { return }
                    if let tid = (self.vm.currentTrack ?? self.vm.tracks.first)?.id {
                        self.coverRevisions[tid, default: 0] += 1
                    }
                    self.sendCover()
                }
                .store(in: &cancellables)

            vm.$settings
                .map(\.language)
                .removeDuplicates()
                .receive(on: DispatchQueue.main)
                .sink { [weak self] lang in
                    guard let self = self, self.dawReady else { return }
                    self.sendLanguageUpdate(lang)
                }
                .store(in: &cancellables)
        }

        private func startTelemetryTimer() {
            meterTimer?.invalidate()
            meterTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
                self?.pushLiveTelemetry()
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // If ready message wasn't sent synchronously before navigation end, allow full state after short settle
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                guard let self = self else { return }
                if !self.dawReady {
                    self.dawReady = true
                    self.sendFullState()
                    self.sendPptPreset()
                    self.sendSystemFonts()
                }
            }
        }

        // MARK: - Inbound JS -> Native

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let raw = message.body as? String,
                  let data = raw.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            let rawType = json["type"] as? String ?? ""
            let type = rawType.hasPrefix("echo:")
                ? "furinaplayer:" + String(rawType.dropFirst(5))
                : rawType

            switch type {
            case "furinaplayer:workshop-ui:ready":
                dawReady = true
                lastEnvelopeTrackKey = ""
                sendFullState()
                sendPptPreset()
                sendSystemFonts()

            case "furinaplayer:workshop-ui:ping":
                postToWeb(["type": "furinaplayer:workshop-ui:pong", "protocolVersion": 1])

            case "furinaplayer:audition:getQueue", "furinaplayer:powerpoint:getQueue":
                sendQueue(force: true)

            case "furinaplayer:audition:getCover", "furinaplayer:powerpoint:getCover":
                sendCover()

            case "furinaplayer:audition:getLyrics", "furinaplayer:powerpoint:getLyrics":
                sendLyrics()

            case "furinaplayer:audition:getAudioStatus", "furinaplayer:powerpoint:getAudioStatus":
                sendAudioStatus()

            case "furinaplayer:audition:getEnvelope":
                lastEnvelopeTrackKey = ""
                sendEnvelope(force: true)

            case "furinaplayer:powerpoint:getPreset":
                sendPptPreset()

            case "furinaplayer:powerpoint:savePreset":
                if let preset = json["preset"],
                   let url = Self.pptPresetFileURL,
                   let data = try? JSONSerialization.data(withJSONObject: preset, options: []) {
                    try? data.write(to: url)
                }

            case "furinaplayer:powerpoint:saveLyricsFont":
                if let fontSettings = json["settings"] ?? json["fontSettings"],
                   let url = Self.pptLyricsFontFileURL,
                   let data = try? JSONSerialization.data(withJSONObject: fontSettings, options: []) {
                    try? data.write(to: url)
                }

            case "furinaplayer:powerpoint:toggleFullscreen":
                if let wantFull = json["fullscreen"] as? Bool, let win = webView?.window {
                    let isFull = win.styleMask.contains(.fullScreen)
                    if wantFull != isFull {
                        win.toggleFullScreen(nil)
                    }
                }

            case "furinaplayer:powerpoint:getPlaylistItems":
                let plId = json["playlistId"] as? String ?? ""
                let tracks = vm.tracks.filter { $0.album == plId }.map(serializeTrackDict)
                postToWeb(["type": "furinaplayer:powerpoint:playlistItems", "playlistId": plId, "items": tracks])

            case "furinaplayer:powerpoint:importPlaylist":
                let plId = json["playlistId"] as? String ?? ""
                let mode = json["mode"] as? String ?? "replace"
                let items = vm.tracks.filter { $0.album == plId }
                if !items.isEmpty {
                    vm.importStreamingPlaylistToQueue(items, replaceQueue: mode == "replace", playFirst: mode == "replace")
                }
                postToWeb(["type": "furinaplayer:powerpoint:importTracksResult", "ok": !items.isEmpty, "count": items.count])

            case "furinaplayer:powerpoint:getSystemFonts":
                sendSystemFonts()

            case "furinaplayer:powerpoint:getFullLibrary":
                sendFullLibraryToPpt()

            case "furinaplayer:powerpoint:getPlaylists":
                sendPlaylistsToPpt()

            case "furinaplayer:powerpoint:requestCover":
                let tid = json["trackId"] as? String ?? ""
                let qid = json["queueId"] as? String ?? ""
                let rawUrl = json["url"] as? String ?? ""
                resolveAndPushQueueCover(trackId: tid, queueId: qid, rawUrl: rawUrl)

            case "furinaplayer:powerpoint:playTrack":
                let tid = json["trackId"] as? String ?? ""
                let qid = json["queueId"] as? String ?? ""
                playTrackByWebId(trackId: tid, queueId: qid)

            case "furinaplayer:powerpoint:searchTracks":
                let q = (json["query"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let matches = vm.tracks.filter {
                    q.isEmpty || $0.title.localizedCaseInsensitiveContains(q) || $0.artist.localizedCaseInsensitiveContains(q)
                }.prefix(40).map(serializeTrackDict)
                postToWeb(["type": "furinaplayer:powerpoint:searchResults", "query": q, "tracks": Array(matches)])

            case "furinaplayer:powerpoint:getAlbumTracks":
                let albId = json["albumId"] as? String ?? ""
                let tracks = vm.tracks.filter { $0.album == albId }.map(serializeTrackDict)
                postToWeb(["type": "furinaplayer:powerpoint:albumItems", "albumId": albId, "items": tracks])

            case "furinaplayer:powerpoint:importAlbum":
                let albId = json["albumId"] as? String ?? ""
                let mode = json["mode"] as? String ?? "replace"
                let items = vm.tracks.filter { $0.album == albId }
                if !items.isEmpty {
                    vm.importStreamingPlaylistToQueue(items, replaceQueue: mode == "replace", playFirst: mode == "replace")
                }

            case "furinaplayer:powerpoint:copyText":
                if let text = json["text"] as? String, !text.isEmpty {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }

            case "furinaplayer:vst3:toggleRack", "furinaplayer:powerpoint:toggleVstRack",
                 "furinaplayer:vst3:openPluginManager", "furinaplayer:powerpoint:openVstManager":
                vm.selectedTab = .dsp
                vm.selectedDspSection = SoundGainSection.plugins.rawValue

            case "furina:switchLyricsMode":
                let m = (json["mode"] as? String ?? "").lowercased()
                vm.nowPlayingLayout = (m == "powerpoint") ? .pptSlide : .auditionDaw

            case "furinaplayer:powerpoint:command":
                let action = json["action"] as? String ?? ""
                handleCommand(action, requestId: "", payload: json)

            case "furinaplayer:workshop-ui:command":
                let reqId = json["requestId"] as? String ?? ""
                let cmd = json["command"] as? String ?? ""
                let payload = json["payload"] as? [String: Any] ?? [:]
                handleCommand(cmd, requestId: reqId, payload: payload)

            default:
                break
            }
        }

        private func handleCommand(_ cmd: String, requestId: String, payload: [String: Any]) {
            switch cmd {
            case "playPause":
                vm.togglePlayPause()
                sendPlaybackState()
            case "play":
                if !vm.isPlaying { vm.togglePlayPause() }
                sendPlaybackState()
            case "pause":
                if vm.isPlaying { vm.togglePlayPause() }
                sendPlaybackState()
            case "previous":
                vm.playPrevious()
            case "next":
                vm.playNext()
            case "stop":
                if vm.isPlaying { vm.togglePlayPause() }
                vm.commitSeek(to: 0)
                sendPlaybackState()
            case "seek":
                if let sec = (payload["positionSeconds"] as? NSNumber)?.doubleValue ?? (payload["time"] as? NSNumber)?.doubleValue {
                    sentPausedTelemetryForTrackId = nil
                    vm.commitSeek(to: sec)
                }
            case "setVolume":
                if let vol = (payload["volume"] as? NSNumber)?.doubleValue {
                    let norm = vol > 1.0 ? vol / 100.0 : vol
                    vm.setVolume(Float(max(0.0, min(1.0, norm))))
                }
            case "cycleRepeat":
                vm.cyclePlaybackMode()
                sendPlaybackState()
            case "setRepeat":
                if let mode = payload["mode"] as? String {
                    switch mode {
                    case "one": vm.playbackMode = .singleLoop
                    case "all": vm.playbackMode = .listLoop
                    default: vm.playbackMode = .sequential
                    }
                    sendPlaybackState()
                }
            case "toggleShuffle":
                vm.playbackMode = (vm.playbackMode == .shuffle) ? .listLoop : .shuffle
                sendPlaybackState()
            case "playIndex":
                if let idx = (payload["index"] as? NSNumber)?.intValue {
                    let list = vm.playbackQueue.isEmpty ? vm.tracks : vm.playbackQueue
                    if list.indices.contains(idx) {
                        vm.playTrack(list[idx])
                    }
                }
            case "queue:playTrack", "queue:playItem":
                let tid = (payload["trackId"] as? String) ?? ((payload["trackId"] as? NSNumber)?.stringValue ?? "")
                let qid = payload["queueId"] as? String ?? ""
                playTrackByWebId(trackId: tid, queueId: qid)
            case "queue:enqueueTrack":
                let tid = (payload["trackId"] as? String) ?? ((payload["trackId"] as? NSNumber)?.stringValue ?? "")
                if let match = vm.tracks.first(where: { $0.id == tid }),
                   !vm.playbackQueue.contains(where: { $0.id == match.id }) {
                    vm.playbackQueue.append(match)
                }
            case "lyrics:get":
                if let (track, lines) = resolveLyricsAndTrack() {
                    let payloadDict = buildCurrentLyricsDict(track: track, lines: lines)
                    sendLyrics(resolvedTrack: track, resolvedLines: lines, prebuiltDict: payloadDict)
                    if !requestId.isEmpty {
                        postToWeb([
                            "protocolVersion": 1,
                            "type": "furinaplayer:workshop-ui:result",
                            "requestId": requestId,
                            "ok": true,
                            "lyrics": payloadDict
                        ])
                        return
                    }
                }
            case "vst3:toggleRack", "vst3:openPluginManager":
                vm.selectedTab = .dsp
                vm.selectedDspSection = SoundGainSection.plugins.rawValue
            case "switchLyricsMode":
                let m = (payload["mode"] as? String ?? "").lowercased()
                vm.nowPlayingLayout = (m == "powerpoint") ? .pptSlide : .auditionDaw
            default:
                break
            }

            if !requestId.isEmpty {
                postToWeb([
                    "protocolVersion": 1,
                    "type": "furinaplayer:workshop-ui:result",
                    "requestId": requestId,
                    "ok": true
                ])
            }
        }

        private func playTrackByWebId(trackId: String, queueId: String) {
            let list = vm.playbackQueue.isEmpty ? vm.tracks : vm.playbackQueue
            if !trackId.isEmpty, let trk = list.first(where: { $0.id == trackId }) ?? vm.tracks.first(where: { $0.id == trackId }) {
                vm.playTrack(trk)
                return
            }
            if !queueId.isEmpty, let lastPart = queueId.split(separator: "_").last, let idx = Int(lastPart), list.indices.contains(idx) {
                vm.playTrack(list[idx])
            }
        }

        // MARK: - Outbound Native -> JS

        private func postToWeb(_ obj: [String: Any]) {
            guard let webView = webView,
                  let data = try? JSONSerialization.data(withJSONObject: obj, options: []),
                  let jsonStr = String(data: data, encoding: .utf8) else { return }
            let js = "window.__furinaHostDispatch && window.__furinaHostDispatch(\(jsonStr));"
            DispatchQueue.main.async {
                webView.evaluateJavaScript(js, completionHandler: nil)
            }
        }

        private func syncPptLanguage(_ lang: String) {
            guard currentMode == .pptSlide, let webView = webView else { return }
            let pptLang = lang.lowercased().hasPrefix("en") ? "en" : "zh-CN"
            let js = "window.__pptSetLanguage && window.__pptSetLanguage('\(pptLang)', false);"
            DispatchQueue.main.async {
                webView.evaluateJavaScript(js, completionHandler: nil)
            }
        }

        private func sendLanguageUpdate(_ lang: String) {
            postToWeb([
                "protocolVersion": 1,
                "type": "furinaplayer:workshop-ui:appearance",
                "language": lang,
                "appearance": [
                    "accent": currentMode == .pptSlide ? "#c43e1c" : "#00e5ff",
                    "accentText": "#000000",
                    "tone": "dark",
                    "language": lang
                ]
            ])
            syncPptLanguage(lang)
            if vm.currentTrack == nil && vm.tracks.isEmpty {
                sendFullState()
            }
        }

        private func sendFullState() {
            let track = vm.currentTrack ?? vm.tracks.first
            let tid = track?.id ?? ""
            let coverUrl = stageCoverURL(for: track)
            let lang = vm.settings.language

            postToWeb([
                "protocolVersion": 1,
                "type": "furinaplayer:workshop-ui:init",
                "language": lang,
                "appearance": [
                    "accent": currentMode == .pptSlide ? "#c43e1c" : "#00e5ff",
                    "accentText": "#000000",
                    "tone": "dark",
                    "language": lang
                ]
            ])
            syncPptLanguage(lang)

            if !coverUrl.isEmpty {
                if currentMode == .pptSlide {
                    postToWeb(["type": "furinaplayer:powerpoint:coverData", "coverDataUrl": coverUrl, "trackId": tid])
                } else if currentMode == .auditionDaw {
                    postToWeb(["type": "furinaplayer:audition:coverData", "coverDataUrl": coverUrl, "trackId": tid])
                }
            }

            let dur = vm.duration > 0 ? vm.duration : (track?.durationSeconds ?? 0)
            postToWeb([
                "protocolVersion": 1,
                "type": "furinaplayer:workshop-ui:state",
                "language": lang,
                "playback": [
                    "state": vm.isPlaying ? "playing" : "paused",
                    "currentTrackId": tid,
                    "positionSeconds": vm.currentTime,
                    "volume": Double(vm.settings.volume),
                    "repeatMode": vm.playbackMode == .singleLoop ? "one" : (vm.playbackMode == .listLoop ? "all" : "off"),
                    "shuffle": vm.playbackMode == .shuffle
                ],
                "currentTrack": [
                    "id": tid,
                    "title": track?.title ?? Loc.t("等待播放…", "Waiting for playback..."),
                    "artist": track?.artist ?? "",
                    "album": track?.album ?? "",
                    "durationSeconds": dur,
                    "coverUrl": coverUrl
                ]
            ])

            sendAudioStatus()
            sendLyrics()
            sendQueue(force: true)
            if currentMode == .auditionDaw {
                sendEnvelope(force: false)
            }
            sendClockSnapshot()
        }

        private func sendPlaybackState() {
            let tid = (vm.currentTrack ?? vm.tracks.first)?.id ?? ""
            postToWeb([
                "protocolVersion": 1,
                "type": "furinaplayer:workshop-ui:state",
                "language": vm.settings.language,
                "playback": [
                    "state": vm.isPlaying ? "playing" : "paused",
                    "currentTrackId": tid,
                    "volume": Double(vm.settings.volume),
                    "repeatMode": vm.playbackMode == .singleLoop ? "one" : (vm.playbackMode == .listLoop ? "all" : "off"),
                    "shuffle": vm.playbackMode == .shuffle
                ]
            ])
        }

        private func sendCover() {
            let track = vm.currentTrack ?? vm.tracks.first
            let tid = track?.id ?? ""
            let url = stageCoverURL(for: track)
            guard !url.isEmpty else { return }
            if currentMode == .pptSlide {
                postToWeb(["type": "furinaplayer:powerpoint:coverData", "coverDataUrl": url, "trackId": tid])
            } else if currentMode == .auditionDaw {
                postToWeb(["type": "furinaplayer:audition:coverData", "coverDataUrl": url, "trackId": tid])
            }
        }

        private func resolveLyricsAndTrack() -> (TrackItem, [LyricLineItem])? {
            guard let track = vm.currentTrack ?? vm.featuredTrack ?? vm.tracks.first else { return nil }
            let lines: [LyricLineItem]
            if vm.currentTrack?.id == track.id && !vm.currentLyrics.isEmpty {
                lines = vm.currentLyrics
            } else if vm.currentTrack == nil && !vm.currentLyrics.isEmpty {
                lines = vm.currentLyrics
            } else if !track.isStreaming {
                lines = LyricParser.loadLyrics(for: track.fileURL)
                if lines.isEmpty && lastLyricsTrackId != track.id {
                    lastLyricsTrackId = track.id
                }
            } else {
                lines = vm.currentLyrics
                if lines.isEmpty {
                    vm.ensureLyricsLoadedIfNeeded(for: track)
                }
            }
            return (track, lines)
        }

        private func buildCurrentLyricsDict(track: TrackItem, lines: [LyricLineItem]) -> [String: Any] {
            let lineObjs: [[String: Any]] = lines.map { l in
                var dict: [String: Any] = [
                    "timeMs": Int64(l.timeSeconds * 1000.0),
                    "text": l.text
                ]
                if let tr = l.translation, !tr.isEmpty {
                    dict["translation"] = tr
                }
                return dict
            }
            let hasTiming = lines.contains { $0.timeSeconds > 0.05 }
            let dur = vm.duration > 0 ? vm.duration : track.durationSeconds
            return [
                "kind": lineObjs.isEmpty ? "empty" : (hasTiming ? "synced" : "plain"),
                "mode": hasTiming ? "line" : "plain",
                "title": track.title,
                "artist": track.artist,
                "album": track.album,
                "durationSeconds": dur,
                "lines": lineObjs
            ]
        }

        private func sendLyrics(resolvedTrack: TrackItem? = nil, resolvedLines: [LyricLineItem]? = nil, prebuiltDict: [String: Any]? = nil) {
            let track: TrackItem
            let lines: [LyricLineItem]
            if let rt = resolvedTrack, let rl = resolvedLines {
                track = rt
                lines = rl
            } else if let resolved = resolveLyricsAndTrack() {
                track = resolved.0
                lines = resolved.1
            } else {
                return
            }
            let lyricsDict = prebuiltDict ?? buildCurrentLyricsDict(track: track, lines: lines)
            lastLyricsTrackId = track.id
            postToWeb([
                "protocolVersion": 1,
                "type": "furinaplayer:workshop-ui:lyrics",
                "trackId": track.id,
                "lyrics": lyricsDict
            ])
            if currentMode == .pptSlide {
                postToWeb([
                    "type": "furinaplayer:powerpoint:lyricsData",
                    "trackId": track.id,
                    "lyrics": lyricsDict
                ])
            } else if currentMode == .auditionDaw {
                postToWeb([
                    "type": "furinaplayer:audition:lyricsData",
                    "trackId": track.id,
                    "lyrics": lyricsDict
                ])
            }
        }

        private func sendAudioStatus() {
            let track = vm.currentTrack ?? vm.tracks.first
            let codec = track?.format ?? "FLAC"
            let fileSr = Int(track?.sampleRate ?? 48000)
            let activeSr = Int(vm.audioBridge.currentSampleRate > 0 ? vm.audioBridge.currentSampleRate : Double(fileSr))
            let outSr = Int(vm.targetOutputSampleRate > 0 ? vm.targetOutputSampleRate : Double(activeSr))
            let devName = vm.devices.first(where: { $0.id == vm.settings.selectedDeviceID })?.name
                ?? vm.devices.first(where: \.isDefault)?.name
                ?? "CoreAudio Output"
            let outMode = vm.settings.outputMode == .coreAudioExclusive ? "CoreAudio Exclusive (Hog)" : "CoreAudio Shared"

            if currentMode == .pptSlide {
                postToWeb([
                    "type": "furinaplayer:powerpoint:audioStatus",
                    "status": [
                        "codec": codec,
                        "sampleRate": outSr,
                        "fileSampleRate": fileSr,
                        "bitDepth": 32,
                        "bitrate": codec == "FLAC" ? 1411 : 320,
                        "channels": 2,
                        "outputDevice": outMode
                    ]
                ])
            } else if currentMode == .auditionDaw {
                postToWeb([
                    "type": "furinaplayer:audition:audioStatus",
                    "status": [
                        "codec": codec,
                        "sampleRate": outSr,
                        "fileSampleRate": fileSr,
                        "actualDeviceSampleRate": outSr,
                        "bitrate": codec == "FLAC" ? 1411000 : 320000,
                        "bitDepth": 32,
                        "channels": 2,
                        "outputDeviceName": devName,
                        "outputMode": outMode
                    ]
                ])
            }
        }

        private func sendQueue(force: Bool = false) {
            let list = vm.playbackQueue.isEmpty ? vm.tracks : vm.playbackQueue
            let curTid = (vm.currentTrack ?? list.first)?.id ?? ""
            let prefixList = Array(list.prefix(120))
            let sig = "\(currentMode?.rawValue ?? "")|\(curTid)|\(prefixList.map(\.id).joined(separator: ","))"
            if !force && sig == lastSentQueueSignature {
                return
            }
            lastSentQueueSignature = sig

            var items: [[String: Any]] = []
            items.reserveCapacity(prefixList.count)
            let activeMode = currentMode ?? .auditionDaw
            for (i, t) in prefixList.enumerated() {
                let qid = "q_\(i)"
                let cover = NowPlayingThemeSchemeHandler.coverURL(for: t.id, size: 112, mode: activeMode)
                items.append([
                    "queueId": qid,
                    "id": t.id,
                    "trackId": t.id,
                    "title": t.title,
                    "artist": t.artist,
                    "album": t.album,
                    "durationSeconds": t.durationSeconds,
                    "coverUrl": cover,
                    "coverThumb": cover,
                    "rawCoverUrl": t.artworkURLString ?? ""
                ])
            }

            if currentMode == .auditionDaw {
                postToWeb(["type": "furinaplayer:audition:queueData", "items": items])
            } else if currentMode == .pptSlide {
                postToWeb(["type": "furinaplayer:powerpoint:queueData", "items": items])
            }
            let curQid = items.first(where: { ($0["id"] as? String) == curTid })?["queueId"] as? String ?? items.first?["queueId"] as? String ?? ""
            postToWeb([
                "protocolVersion": 1,
                "type": "furinaplayer:workshop-ui:state",
                "language": vm.settings.language,
                "queue": [
                    "items": items,
                    "currentQueueId": curQid
                ]
            ])
        }

        private func sendEnvelope(force: Bool) {
            guard currentMode == .auditionDaw,
                  let track = vm.currentTrack ?? vm.tracks.first else { return }
            let targetURL: URL? = vm.activeLocalAudioURL ?? (track.isStreaming ? nil : track.fileURL)
            guard let url = targetURL else { return }
            let key = "\(track.id)|\(url.path)"
            if !force && key == lastEnvelopeTrackKey { return }
            lastEnvelopeTrackKey = key

            let bridge = vm.audioBridge
            let tid = track.id
            Task.detached(priority: .userInitiated) { [weak self] in
                guard let env = bridge.computeAuditionEnvelope(at: url, bucketCount: 4096) else { return }
                let msg: [String: Any] = [
                    "protocolVersion": 1,
                    "type": "furinaplayer:audition:envelopeData",
                    "trackId": tid,
                    "p": env.peak.map { $0.floatValue },
                    "r": env.rms.map { $0.floatValue },
                    "lMin": env.leftMin.map { $0.floatValue },
                    "lMax": env.leftMax.map { $0.floatValue },
                    "rMin": env.rightMin.map { $0.floatValue },
                    "rMax": env.rightMax.map { $0.floatValue },
                    "specCols": Int(env.specCols),
                    "specBins": Int(env.specBins),
                    "sampleRate": Int(env.sampleRate),
                    "specL": env.specLeftBase64,
                    "specR": env.specRightBase64
                ]
                await MainActor.run { [weak self] in
                    self?.postToWeb(msg)
                }
            }
        }

        private func sendClockSnapshot() {
            let track = vm.currentTrack ?? vm.tracks.first
            let tid = track?.id ?? ""
            let dur = vm.duration > 0 ? vm.duration : (track?.durationSeconds ?? 0)
            let nowMs = Date().timeIntervalSince1970 * 1000.0
            postToWeb([
                "protocolVersion": 1,
                "type": "furinaplayer:workshop-ui:clock",
                "positionSeconds": vm.currentTime,
                "durationSeconds": dur,
                "clock": [
                    "state": vm.isPlaying ? "playing" : "paused",
                    "positionSeconds": vm.currentTime,
                    "durationSeconds": dur,
                    "sampledAtMs": nowMs,
                    "playbackRate": 1.0,
                    "currentTrackId": tid
                ]
            ])
        }

        private func pushLiveTelemetry() {
            guard dawReady, currentMode == .auditionDaw || currentMode == .pptSlide else { return }

            let track = vm.currentTrack ?? vm.tracks.first
            let tid = track?.id ?? ""
            let playing = vm.isPlaying

            if !playing {
                if sentPausedTelemetryForTrackId == tid {
                    return
                }
                sentPausedTelemetryForTrackId = tid
                sendClockSnapshot()
                postToWeb([
                    "protocolVersion": 1,
                    "type": "furinaplayer:workshop-ui:audio",
                    "trackId": tid,
                    "levels": [
                        "peakDb": -90.0,
                        "rmsDb": -90.0,
                        "truePeakDb": -90.0,
                        "balance": 0.0,
                        "correlation": 1.0
                    ],
                    "spectrum": [
                        "bands": [Float](),
                        "energy": 0.0,
                        "balance": 0.0,
                        "correlation": 1.0,
                        "vectorPoints": [Float]()
                    ]
                ])
                return
            }

            sentPausedTelemetryForTrackId = nil
            let nowSec = Date().timeIntervalSince1970

            if currentMode == .pptSlide {
                guard nowSec - lastPptTelemetryAt >= 0.095 else { return }
                lastPptTelemetryAt = nowSec
                sendClockSnapshot()
                let peakDb = Double(max(vm.peakLeftDb, vm.peakRightDb))
                let rmsDb = Double(0.5 * (vm.rmsLeftDb + vm.rmsRightDb))
                let balance = Double(vm.stereoBalance)
                let correlation = Double(vm.phaseCorrelation)
                let energy = max(0.0, min(1.0, (rmsDb + 60.0) / 60.0))
                postToWeb([
                    "protocolVersion": 1,
                    "type": "furinaplayer:workshop-ui:audio",
                    "trackId": tid,
                    "levels": [
                        "peakDb": peakDb,
                        "rmsDb": rmsDb,
                        "truePeakDb": Double(vm.truePeakDb),
                        "balance": balance,
                        "correlation": correlation
                    ],
                    "spectrum": [
                        "bands": [Float](),
                        "energy": energy,
                        "balance": balance,
                        "correlation": correlation,
                        "vectorPoints": [Float]()
                    ]
                ])
                return
            }

            sendClockSnapshot()

            let peakDb = Double(max(vm.peakLeftDb, vm.peakRightDb))
            let rmsDb = Double(0.5 * (vm.rmsLeftDb + vm.rmsRightDb))
            let balance = Double(vm.stereoBalance)
            let correlation = Double(vm.phaseCorrelation)
            let energy = max(0.0, min(1.0, (rmsDb + 60.0) / 60.0))
            let bands: [Float] = vm.spectrumBins
            let vectorPoints: [Float] = vm.vectorPoints

            postToWeb([
                "protocolVersion": 1,
                "type": "furinaplayer:workshop-ui:audio",
                "trackId": tid,
                "levels": [
                    "peakDb": peakDb,
                    "rmsDb": rmsDb,
                    "truePeakDb": Double(vm.truePeakDb),
                    "balance": balance,
                    "correlation": correlation
                ],
                "spectrum": [
                    "bands": bands,
                    "energy": energy,
                    "balance": balance,
                    "correlation": correlation,
                    "vectorPoints": vectorPoints
                ]
            ])

            // When playing an uncached remote AVPlayer stream (no local file for full pre-scan),
            // synthesize a live rolling waveform + spectrogram envelope feed from real-time Insight telemetry.
            if let track = track,
               track.isStreaming,
               vm.activeLocalAudioURL == nil {
                let pkLin = Float(min(1.0, max(0.01, pow(10.0, peakDb / 20.0))))
                let rmLin = Float(min(1.0, max(0.005, pow(10.0, rmsDb / 20.0))))
                liveStreamPeakHistory.append(pkLin)
                liveStreamRmsHistory.append(rmLin)
                if liveStreamPeakHistory.count > 256 { liveStreamPeakHistory.removeFirst() }
                if liveStreamRmsHistory.count > 256 { liveStreamRmsHistory.removeFirst() }

                let colBins: [UInt8] = (0..<64).map { b in
                    let v = b < bands.count ? bands[b] : 0
                    return UInt8(min(255, max(0, Int(v * 255.0))))
                }
                liveStreamSpecCols.append(colBins)
                if liveStreamSpecCols.count > 256 { liveStreamSpecCols.removeFirst() }

                if nowSec - lastLiveEnvelopePushAt >= 1.0 && liveStreamPeakHistory.count >= 4 {
                    lastLiveEnvelopePushAt = nowSec
                    let cols = liveStreamSpecCols.count
                    var flatSpec = Data(capacity: cols * 64)
                    for c in liveStreamSpecCols { flatSpec.append(contentsOf: c) }
                    let specB64 = flatSpec.base64EncodedString()
                    postToWeb([
                        "protocolVersion": 1,
                        "type": "furinaplayer:audition:envelopeData",
                        "trackId": tid,
                        "p": liveStreamPeakHistory,
                        "r": liveStreamRmsHistory,
                        "lMin": liveStreamPeakHistory,
                        "lMax": liveStreamPeakHistory,
                        "rMin": liveStreamPeakHistory,
                        "rMax": liveStreamPeakHistory,
                        "specCols": cols,
                        "specBins": 64,
                        "sampleRate": Int(max(44100.0, vm.activeSampleRate)),
                        "specL": specB64,
                        "specR": specB64
                    ])
                }
            }
        }

        private func sendPptPreset() {
            guard let url = Self.pptPresetFileURL,
                  let data = try? Data(contentsOf: url),
                  let obj = try? JSONSerialization.jsonObject(with: data) else { return }
            postToWeb(["type": "furinaplayer:powerpoint:presetData", "preset": obj])
        }

        private func sendSystemFonts() {
            let fonts = NSFontManager.shared.availableFontFamilies.sorted()
            postToWeb(["type": "furinaplayer:powerpoint:systemFonts", "fonts": fonts])
        }

        private func sendFullLibraryToPpt() {
            let items = vm.tracks.prefix(200).map(serializeTrackDict)
            postToWeb(["type": "furinaplayer:powerpoint:fullLibrary", "tracks": items])
        }

        private func sendPlaylistsToPpt() {
            let albumNames = Array(Set(vm.tracks.map(\.album)).filter { !$0.isEmpty }).sorted()
            let albums = albumNames.map { ["id": $0, "name": $0, "title": $0] }
            let folders = vm.settings.libraryFolders.map { ["path": $0, "name": ($0 as NSString).lastPathComponent] }
            postToWeb(["type": "furinaplayer:powerpoint:playlists", "playlists": [], "albums": albums, "folders": folders])
        }

        private func resolveAndPushQueueCover(trackId: String, queueId: String, rawUrl: String) {
            let match = vm.tracks.first(where: { $0.id == trackId }) ?? vm.playbackQueue.first(where: { $0.id == trackId })
            if let track = match {
                vm.preloadArtwork(for: track)
                let coverUrl = NowPlayingThemeSchemeHandler.coverURL(
                    for: track.id,
                    size: 112,
                    mode: currentMode ?? .pptSlide
                )
                postToWeb([
                    "type": "furinaplayer:powerpoint:queueCoverItem",
                    "trackId": trackId,
                    "queueId": queueId,
                    "rawUrl": rawUrl,
                    "coverDataUrl": coverUrl
                ])
            }
        }

        private func serializeTrackDict(_ t: TrackItem) -> [String: Any] {
            [
                "id": t.id,
                "trackId": t.id,
                "title": t.title,
                "artist": t.artist,
                "album": t.album,
                "durationSeconds": t.durationSeconds,
                "coverUrl": NowPlayingThemeSchemeHandler.coverURL(for: t.id, size: 112, mode: currentMode ?? .auditionDaw)
            ]
        }

        private func hasAvailableArtwork(for track: TrackItem?) -> Bool {
            guard let track = track else { return false }
            if vm.artworkCache[track.id] != nil { return true }
            if vm.currentTrack?.id == track.id && vm.currentArtwork != nil { return true }
            if vm.featuredTrack?.id == track.id && vm.featuredArtwork != nil { return true }
            return false
        }

        private func stageCoverURL(for track: TrackItem?) -> String {
            guard let track = track, hasAvailableArtwork(for: track) else { return "" }
            return NowPlayingThemeSchemeHandler.coverURL(
                for: track.id,
                size: 480,
                revision: coverRevisions[track.id] ?? 0,
                mode: currentMode ?? .auditionDaw
            )
        }
    }
}
