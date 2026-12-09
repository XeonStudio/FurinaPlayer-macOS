import SwiftUI
import WebKit
import Combine
import AppKit
import FurinaAudioBridge

// MARK: - Custom URL Scheme Handler (serves NowPlayingThemes from Bundle / local workspace)

final class NowPlayingThemeSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "furina-theme"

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
              let host = url.host,
              let root = Self.themesRootURL else {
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
        case "svg": mime = "image/svg+xml"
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

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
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
        config.setURLSchemeHandler(NowPlayingThemeSchemeHandler(), forURLScheme: NowPlayingThemeSchemeHandler.scheme)
        let uc = WKUserContentController()
        let bridgeScript = """
        (function() {
          const listeners = [];
          window.chrome = window.chrome || {};
          window.chrome.webview = {
            postMessage: function(msg) {
              try {
                const str = (typeof msg === 'string') ? msg : JSON.stringify(msg);
                window.webkit.messageHandlers.furinaHost.postMessage(str);
              } catch (e) {}
            },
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
        private var coverDataUrlCache: [String: String] = [:]

        private static let pptPresetFileURL: URL? = {
            guard let appSup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
            let dir = appSup.appendingPathComponent("FurinaPlayer", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir.appendingPathComponent("ppt_preset.json")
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
            let urlStr = (mode == .pptSlide)
                ? "\(NowPlayingThemeSchemeHandler.scheme)://powerpoint/index.html?v=2.0.0"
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
                    self.sendFullState()
                }
                .store(in: &cancellables)

            vm.$isPlaying
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    guard let self = self, self.dawReady else { return }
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
                    self.sendCover()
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
            let type = json["type"] as? String ?? ""

            switch type {
            case "furinaplayer:workshop-ui:ready":
                dawReady = true
                lastEnvelopeTrackKey = ""
                sendFullState()
                sendPptPreset()
                sendSystemFonts()

            case "furinaplayer:audition:getQueue", "furinaplayer:powerpoint:getQueue":
                sendQueue()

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
                    vm.commitSeek(to: sec)
                }
            case "setVolume":
                if let vol = (payload["volume"] as? NSNumber)?.doubleValue {
                    let norm = vol > 1.0 ? vol / 100.0 : vol
                    vm.setVolume(Float(max(0.0, min(1.0, norm))))
                }
            case "cycleRepeat":
                vm.isRepeatEnabled.toggle()
                sendPlaybackState()
            case "setRepeat":
                if let mode = payload["mode"] as? String {
                    vm.isRepeatEnabled = (mode != "off")
                    sendPlaybackState()
                }
            case "toggleShuffle":
                vm.isShuffleEnabled.toggle()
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
                sendLyrics()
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

        private func sendFullState() {
            let track = vm.currentTrack ?? vm.tracks.first
            let tid = track?.id ?? ""
            let coverUrl = resizedCoverDataUrl(for: track) ?? ""

            postToWeb([
                "protocolVersion": 1,
                "type": "furinaplayer:workshop-ui:init",
                "language": "zh-CN",
                "appearance": [
                    "accent": currentMode == .pptSlide ? "#c43e1c" : "#00e5ff",
                    "accentText": "#000000",
                    "tone": "dark",
                    "language": "zh-CN"
                ]
            ])

            if !coverUrl.isEmpty {
                postToWeb(["type": "furinaplayer:powerpoint:coverData", "coverDataUrl": coverUrl, "trackId": tid])
                postToWeb(["type": "furinaplayer:audition:coverData", "coverDataUrl": coverUrl, "trackId": tid])
            }

            let dur = vm.duration > 0 ? vm.duration : (track?.durationSeconds ?? 0)
            postToWeb([
                "protocolVersion": 1,
                "type": "furinaplayer:workshop-ui:state",
                "language": "zh-CN",
                "playback": [
                    "state": vm.isPlaying ? "playing" : "paused",
                    "currentTrackId": tid,
                    "positionSeconds": vm.currentTime,
                    "volume": Double(vm.settings.volume),
                    "repeatMode": vm.isRepeatEnabled ? "all" : "off",
                    "shuffle": vm.isShuffleEnabled
                ],
                "currentTrack": [
                    "id": tid,
                    "title": track?.title ?? "等待播放…",
                    "artist": track?.artist ?? "",
                    "album": track?.album ?? "",
                    "durationSeconds": dur,
                    "coverUrl": coverUrl
                ]
            ])

            sendAudioStatus()
            sendLyrics()
            sendQueue()
            sendEnvelope(force: false)
            sendClockSnapshot()
        }

        private func sendPlaybackState() {
            let tid = (vm.currentTrack ?? vm.tracks.first)?.id ?? ""
            postToWeb([
                "protocolVersion": 1,
                "type": "furinaplayer:workshop-ui:state",
                "language": "zh-CN",
                "playback": [
                    "state": vm.isPlaying ? "playing" : "paused",
                    "currentTrackId": tid,
                    "volume": Double(vm.settings.volume),
                    "repeatMode": vm.isRepeatEnabled ? "all" : "off",
                    "shuffle": vm.isShuffleEnabled
                ]
            ])
        }

        private func sendCover() {
            let track = vm.currentTrack ?? vm.tracks.first
            let tid = track?.id ?? ""
            guard let url = resizedCoverDataUrl(for: track), !url.isEmpty else { return }
            postToWeb(["type": "furinaplayer:powerpoint:coverData", "coverDataUrl": url, "trackId": tid])
            postToWeb(["type": "furinaplayer:audition:coverData", "coverDataUrl": url, "trackId": tid])
        }

        private func sendLyrics() {
            let track = vm.currentTrack ?? vm.tracks.first
            guard let track = track else { return }
            if vm.currentTrack?.id != track.id && lastLyricsTrackId != track.id {
                lastLyricsTrackId = track.id
                let lines = LyricParser.loadSidecarLyrics(for: track.fileURL)
                pushLyricsPayload(track: track, lines: lines)
                return
            }
            pushLyricsPayload(track: track, lines: vm.currentLyrics)
        }

        private func pushLyricsPayload(track: TrackItem, lines: [LyricLineItem]) {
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
            let dur = vm.duration > 0 ? vm.duration : track.durationSeconds
            postToWeb([
                "protocolVersion": 1,
                "type": "furinaplayer:workshop-ui:lyrics",
                "trackId": track.id,
                "lyrics": [
                    "kind": lineObjs.isEmpty ? "empty" : "synced",
                    "mode": "line",
                    "title": track.title,
                    "artist": track.artist,
                    "album": track.album,
                    "durationSeconds": dur,
                    "lines": lineObjs
                ]
            ])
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

        private func sendQueue() {
            let list = vm.playbackQueue.isEmpty ? vm.tracks : vm.playbackQueue
            let curTid = (vm.currentTrack ?? list.first)?.id ?? ""
            var items: [[String: Any]] = []
            for (i, t) in list.prefix(120).enumerated() {
                let qid = "q_\(i)"
                let cover = resizedCoverDataUrl(for: t) ?? ""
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

            postToWeb(["type": "furinaplayer:audition:queueData", "items": items])
            postToWeb(["type": "furinaplayer:powerpoint:queueData", "items": items])
            let curQid = items.first(where: { ($0["id"] as? String) == curTid })?["queueId"] as? String ?? items.first?["queueId"] as? String ?? ""
            postToWeb([
                "protocolVersion": 1,
                "type": "furinaplayer:workshop-ui:state",
                "language": "zh-CN",
                "queue": [
                    "items": items,
                    "currentQueueId": curQid
                ]
            ])
        }

        private func sendEnvelope(force: Bool) {
            guard currentMode == .auditionDaw,
                  let track = vm.currentTrack ?? vm.tracks.first,
                  !track.isStreaming else { return }
            let key = "\(track.id)|\(track.filePath)"
            if !force && key == lastEnvelopeTrackKey { return }
            lastEnvelopeTrackKey = key

            let bridge = vm.audioBridge
            let url = track.fileURL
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
            sendClockSnapshot()

            let track = vm.currentTrack ?? vm.tracks.first
            let tid = track?.id ?? ""
            let playing = vm.isPlaying
            let peakDb = playing ? Double(max(vm.peakLeftDb, vm.peakRightDb)) : -90.0
            let rmsDb = playing ? Double(0.5 * (vm.rmsLeftDb + vm.rmsRightDb)) : -90.0
            let balance = playing ? Double(vm.stereoBalance) : 0.0
            let correlation = playing ? Double(vm.phaseCorrelation) : 1.0
            let energy = playing ? max(0.0, min(1.0, (rmsDb + 60.0) / 60.0)) : 0.0
            let bands: [Float] = playing ? vm.spectrumBins : []
            let vectorPoints: [Float] = playing ? vm.vectorPoints : []

            postToWeb([
                "protocolVersion": 1,
                "type": "furinaplayer:workshop-ui:audio",
                "trackId": tid,
                "levels": [
                    "peakDb": peakDb,
                    "rmsDb": rmsDb,
                    "truePeakDb": playing ? Double(vm.truePeakDb) : -90.0,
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
            if let track = vm.tracks.first(where: { $0.id == trackId }) ?? vm.playbackQueue.first(where: { $0.id == trackId }),
               let dataUrl = resizedCoverDataUrl(for: track) {
                postToWeb([
                    "type": "furinaplayer:powerpoint:queueCoverItem",
                    "trackId": trackId,
                    "queueId": queueId,
                    "rawUrl": rawUrl,
                    "coverDataUrl": dataUrl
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
                "coverUrl": resizedCoverDataUrl(for: t) ?? ""
            ]
        }

        private func resizedCoverDataUrl(for track: TrackItem?) -> String? {
            guard let track = track else { return nil }
            if let cached = coverDataUrlCache[track.id] { return cached }
            guard let img = vm.artworkCache[track.id] ?? vm.currentArtwork else { return nil }
            let targetSize = NSSize(width: 480, height: 480)
            let resized = NSImage(size: targetSize)
            resized.lockFocus()
            NSGraphicsContext.current?.imageInterpolation = .high
            img.draw(in: NSRect(origin: .zero, size: targetSize), from: NSRect(origin: .zero, size: img.size), operation: .copy, fraction: 1.0)
            resized.unlockFocus()
            guard let tiff = resized.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let jpg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.86]) else { return nil }
            let urlStr = "data:image/jpeg;base64," + jpg.base64EncodedString()
            coverDataUrlCache[track.id] = urlStr
            return urlStr
        }
    }
}
