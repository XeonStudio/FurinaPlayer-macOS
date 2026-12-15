import Foundation
import Combine
import AppKit
import ImageIO
import SwiftUI
import AVFoundation
import MediaPlayer
import WebKit
import FurinaCoreDSP
import FurinaAudioBridge

struct OpraProfileItem: Identifiable, Hashable {
    let id: Int32
    let vendor: String
    let model: String
    let source: String
    let preampDb: Float
    let bands: [Float]
}

struct SrcProfileItem: Identifiable, Hashable {
    let id: Int32
    let code: String
    let name: String
    let family: String
    let description: String
    let referenceTaps: Int32
    let attenuationDb: Float
    let isMinimumPhase: Bool
}

final class AudioMeterTelemetry: ObservableObject {
    @Published var peakLeftDb: Float = -60.0
    @Published var peakRightDb: Float = -60.0
    @Published var rmsLeftDb: Float = -60.0
    @Published var rmsRightDb: Float = -60.0
    @Published var truePeakDb: Float = -60.0
    @Published var stereoBalance: Float = 0.0
    @Published var momentaryLufs: Float = -60.0
    @Published var phaseCorrelation: Float = 1.0
    @Published var clippingRisk: Bool = false
    @Published var limiterProtecting: Bool = false
    @Published var sdmStabilityRecoveries: Int32 = 0
    @Published var sdmPeakFeedbackState: Float = 0.0
    @Published var spectrumBins: [Float] = [Float](repeating: 0.0, count: 64)
    @Published var scopeLeft: [Float] = [Float](repeating: 0.0, count: 256)
    @Published var scopeRight: [Float] = [Float](repeating: 0.0, count: 256)
    var vectorPoints: [Float] = [Float](repeating: 0.0, count: 128)
}

@MainActor
final class PlaybackClockState: ObservableObject {
    @Published var currentTime: Double = 0.0
    @Published var duration: Double = 0.0
}

struct EqUndoSnapshot: Equatable {
    var preampDb: Float
    var tiltDb: Float
    var strengthPct: Float
    var bands10: [Float]
    var parametricBands: [ParametricEqBandModel]
}

final class PlayerViewModel: ObservableObject {
    @Published var selectedTab: AppTab = .home
    @Published var nowPlayingLayout: NowPlayingLayoutMode = .liquidGlass
    @Published var selectedDspSection: String = "eq"

    @Published var tracks: [TrackItem] = []
    @Published var searchQuery: String = ""
    @Published var searchMatchMode: SearchMatchMode = .fuzzy
    @Published var albumSearchQuery: String = ""
    @Published var albumSearchMatchMode: SearchMatchMode = .fuzzy
    @Published var libraryImportProgress: Double? = nil
    @Published var libraryImportSummary: LibraryImportSummary? = nil
    @Published var integrityReport: LibraryIntegrityReport? = nil
    @Published var isCheckingIntegrity: Bool = false
    @Published var onlineEnrichProgress: OnlineEnrichProgress = OnlineEnrichProgress()
    @Published var cacheSizeBytes: Int64 = SettingsStore.shared.calculateCacheSizeBytes()
    @Published var currentTrack: TrackItem?
    @Published var currentArtwork: NSImage?
    @Published var featuredTrack: TrackItem?
    @Published var featuredArtwork: NSImage?
    @Published var artworkCache: [String: NSImage] = [:]
    @Published var currentLyrics: [LyricLineItem] = []
    @Published var activeLyricIndex: Int?
    @Published var playbackQueue: [TrackItem] = []
    @Published var playHistory: [PlayHistoryEntry] = []
    @Published var weeklyEcho: WeeklyEchoStats = WeeklyEchoStats()
    @Published var playbackMode: PlaybackLoopMode = .listLoop

    var isShuffleEnabled: Bool {
        get { playbackMode == .shuffle }
        set { setPlaybackMode(newValue ? .shuffle : .listLoop) }
    }

    var isRepeatEnabled: Bool {
        get { playbackMode == .listLoop || playbackMode == .singleLoop }
        set { setPlaybackMode(newValue ? .listLoop : .sequential) }
    }

    @Published var isPlaying: Bool = false
    let clockState = MainActor.assumeIsolated { PlaybackClockState() }
    var currentTime: Double {
        get { MainActor.assumeIsolated { clockState.currentTime } }
        set { MainActor.assumeIsolated { clockState.currentTime = newValue } }
    }
    var duration: Double {
        get { MainActor.assumeIsolated { clockState.duration } }
        set { MainActor.assumeIsolated { clockState.duration = newValue } }
    }
    @Published var activeSampleRate: Double = 48000.0
    @Published var statusMessage: String = ""

    @Published var devices: [AudioDeviceItem] = []
    @Published var settings: AppSettingsModel
    @Published var opraProfiles: [OpraProfileItem] = []
    @Published var srcProfiles: [SrcProfileItem] = []

    let telemetry = AudioMeterTelemetry()

    // Non-published pass-through telemetry accessors so UI screens don't re-layout 30x/sec
    var peakLeftDb: Float { telemetry.peakLeftDb }
    var peakRightDb: Float { telemetry.peakRightDb }
    var rmsLeftDb: Float { telemetry.rmsLeftDb }
    var rmsRightDb: Float { telemetry.rmsRightDb }
    var truePeakDb: Float { telemetry.truePeakDb }
    var stereoBalance: Float { telemetry.stereoBalance }
    var momentaryLufs: Float { telemetry.momentaryLufs }
    var phaseCorrelation: Float { telemetry.phaseCorrelation }
    var clippingRisk: Bool { telemetry.clippingRisk }
    var limiterProtecting: Bool { telemetry.limiterProtecting }
    var sdmStabilityRecoveries: Int32 { telemetry.sdmStabilityRecoveries }
    var sdmPeakFeedbackState: Float { telemetry.sdmPeakFeedbackState }
    var spectrumBins: [Float] { telemetry.spectrumBins }
    var scopeLeft: [Float] { telemetry.scopeLeft }
    var scopeRight: [Float] { telemetry.scopeRight }
    var vectorPoints: [Float] { telemetry.vectorPoints }

    @Published var dspActive: Bool = false
    @Published var eqCurveDb: [Float] = [Float](repeating: 0.0, count: 256)
    @Published var opraCurveAdjustedDb: [Float] = [Float](repeating: 0.0, count: 64)
    @Published var opraCurveOriginalDb: [Float] = [Float](repeating: 0.0, count: 64)
    @Published var roomCurveDb: [Float] = [Float](repeating: 0.0, count: 64)
    @Published var userPlaylists: [StreamingPlaylistSummary] = []
    @Published var selectedStreamingQuality: String = "lossless"
    @Published var srcCurveDb: [Float] = [Float](repeating: 0.0, count: 128)
    @Published var srcImpulse: [Float] = [Float](repeating: 0.0, count: 64)
    @Published var srcPassRippleDb: Float = 0.0
    @Published var srcStopAttenDb: Float = 145.0
    @Published var srcGroupDelayMs: Float = 5.0
    @Published var srcAnalyzedTaps: Int32 = 511
    @Published var srcIsMinPhase: Bool = false
    @Published var targetOutputSampleRate: Double = 48000.0
    @Published var srcActive: Bool = false

    @Published var sdmNtfCurveDb: [Float] = [Float](repeating: -100.0, count: 96)
    @Published var sdmProfileName: String = "FurinaPlayer SDM NTF7 Adaptive"
    @Published var sdmRecommendedHeadroomDb: Float = 3.5
    @Published var sdmRealtimeBudgetRatio: Float = 0.25
    @Published var sdmPoleRadius: Float = 0.87
    @Published var sdmNativeRateHz: Float = 5644800.0
    @Published var sdmIs512FsBand: Bool = false
    @Published var roomIrLoaded: Bool = false
    @Published var roomIrTaps: Int32 = 0

    @Published var petWindowVisible: Bool = false
    @Published var petPreviewState: PetAnimationState? = nil
    @Published var petClickTriggerCounter: Int = 0
    @Published var snapshotOpraVendorId: String? = nil
    @Published var snapshotSettingsCategory: String? = nil
    @Published var snapshotOpenToolbox: Bool = false
    @Published var isBufferingStream: Bool = false
    @Published var activeLocalAudioURL: URL? = nil
    @Published var isProcessProtectionActive: Bool = false
    @Published var effectiveColorScheme: ColorScheme = .dark
    @Published var sleepTimerRemainingSeconds: Int? = nil
    @Published var stopAfterCurrentTrack: Bool = false
    @Published var onlineLyricCandidates: [StreamingAccountClient.OnlineLyricCandidate] = []
    @Published var isSearchingOnlineLyrics: Bool = false
    @Published var matchedLyricSourceLabel: String = ""
    @Published var mixAssistantResult: MixAssistantAnalysisResult? = nil
    @Published var isMixAssistantAnalyzing: Bool = false
    @Published var mixAssistantAbBypass: Bool = false
    @Published var eqUndoStack: [EqUndoSnapshot] = []
    @Published var eqRedoStack: [EqUndoSnapshot] = []
    weak var activeNowPlayingWebView: WKWebView?

    static let petSettingsDidChangeNotification = Notification.Name("FurinaPetSettingsDidChange")
    static let petResetPositionNotification = Notification.Name("FurinaPetResetPosition")

    let pluginHost = PluginHostManager()
    let audioBridge = FurinaAudioEngineBridge()
    let opraCatalog = OpraCatalogService()
    let workbenchService: LocalTagMetadataService = MainActor.assumeIsolated { LocalTagMetadataService() }
    private let libraryStore = LibraryStore()
    private var mixAssistantSavedBeforeAb: ([Float], [ParametricEqBandModel], Float)? = nil
    private var streamingPlayer: AVPlayer?
    private var streamingEndObserver: NSObjectProtocol?
    private var playingStreamingTrack = false
    private var streamingPlayGeneration: Int = 0
    private var attemptedStreamingLyricsTrackIds: Set<String> = []
    private var inFlightLyricsTaskTrackIds: Set<String> = []
    private var inFlightArtworkIds: Set<String> = []
    private var artworkLruOrder: [String] = []
    private static let maxArtworkCacheEntries = 80
    private var timer: Timer?
    private var sleepCountdownTimer: Timer?
    private var petSaveWorkItem: DispatchWorkItem?
    private var isSeeking = false
    private var processProtectionToken: NSObjectProtocol?
    private var appearanceObserver: NSObjectProtocol?
    private var effectiveAppearanceObserver: NSKeyValueObservation?

    init() {
        var loaded = SettingsStore.shared.load()
        // Prioritize Liquid Glass by default on macOS versions supporting NSVisualEffectView
        if !FileManager.default.fileExists(atPath: SettingsStore.shared.settingsFileURL.path) {
            loaded.preferLiquidGlass = LiquidGlassSupport.isSupported
        }
        self.settings = loaded
        self.playbackMode = loaded.playbackMode
        Loc.language = loaded.language

        self.tracks = libraryStore.fetchAllTracks()
        self.playbackQueue = self.tracks
        self.featuredTrack = self.tracks.first
        if let ft = self.featuredTrack, !ft.isStreaming {
            self.currentLyrics = LyricParser.loadLyrics(for: ft.fileURL)
            self.activeLyricIndex = LyricParser.activeIndex(in: self.currentLyrics, at: 0)
            self.activeLocalAudioURL = ft.fileURL
        }
        refreshStatsAndHistory()
        for t in self.tracks {
            preloadArtwork(for: t)
        }
        Task {
            let repaired = await libraryStore.reparseMissingMetadata(for: self.tracks)
            await MainActor.run {
                if repaired != self.tracks {
                    self.tracks = repaired
                    self.playbackQueue = repaired
                    if let curId = self.currentTrack?.id, let upd = repaired.first(where: { $0.id == curId }) {
                        self.currentTrack = upd
                    }
                    if let featId = self.featuredTrack?.id, let upd = repaired.first(where: { $0.id == featId }) {
                        self.featuredTrack = upd
                    }
                }
                for t in self.tracks {
                    self.preloadArtwork(for: t)
                }
            }
        }
        refreshAudioDevices()
        loadOpraCatalog()
        opraCatalog.loadCatalogIfNeeded(fallbackCProfiles: self.opraProfiles)
        loadSrcCatalog()
        syncDspConfigToEngine()
        audioBridge.volume = loaded.volume
        audioBridge.playbackRate = loaded.playbackRate
        audioBridge.pitchSemitones = loaded.pitchSemitones
        audioBridge.crossfadeEnabled = loaded.crossfadeEnabled
        audioBridge.fadeDurationSeconds = loaded.crossfadeSeconds
        Task { await refreshAllUserPlaylists() }

        audioBridge.onPlaybackEnded = { [weak self] in
            self?.handlePlaybackEnded()
        }

        setupRemoteCommands()
        startMeterTimer()
        applyAppearanceMode(loaded.appearanceMode, persist: false)
        appearanceObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshEffectiveAppearance()
        }
        effectiveAppearanceObserver = NSApp.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.refreshEffectiveAppearance()
            }
        }
        updateProcessProtection()
    }

    deinit {
        timer?.invalidate()
        sleepCountdownTimer?.invalidate()
        if let token = processProtectionToken {
            ProcessInfo.processInfo.endActivity(token)
        }
        if let obs = appearanceObserver {
            DistributedNotificationCenter.default().removeObserver(obs)
        }
        effectiveAppearanceObserver?.invalidate()
        if let endObs = streamingEndObserver {
            NotificationCenter.default.removeObserver(endObs)
        }
        audioBridge.setKeepAwake(false)
    }

    var filteredTracks: [TrackItem] {
        tracks.filter { Self.matchesTrackSearch($0, query: searchQuery, mode: searchMatchMode) }
    }

    static func matchesTrackSearch(_ track: TrackItem, query: String, mode: SearchMatchMode) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let q = trimmed.lowercased()
        let title = track.title.lowercased()
        let artist = track.artist.lowercased()
        let album = track.album.lowercased()

        switch mode {
        case .exact:
            return title == q || artist == q || album == q
        case .fuzzy:
            let tokens = q.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            if tokens.count > 1 {
                let haystack = "\(title) \(artist) \(album)"
                return tokens.allSatisfy { haystack.contains($0) }
            }
            if title.contains(q) || artist.contains(q) || album.contains(q) {
                return true
            }
            return fuzzySubsequenceMatch(pattern: q, in: title) ||
                   fuzzySubsequenceMatch(pattern: q, in: artist) ||
                   fuzzySubsequenceMatch(pattern: q, in: album)
        }
    }

    private static func fuzzySubsequenceMatch(pattern: String, in text: String) -> Bool {
        guard !pattern.isEmpty, pattern.count <= text.count else { return pattern.isEmpty }
        var pIdx = pattern.startIndex
        for ch in text {
            if ch == pattern[pIdx] {
                pIdx = pattern.index(after: pIdx)
                if pIdx == pattern.endIndex {
                    return true
                }
            }
        }
        return false
    }

    var uniqueArtistsCount: Int {
        Set(tracks.map { $0.artist }).count
    }

    var uniqueAlbumsCount: Int {
        Set(tracks.map { $0.album }).count
    }

    var artistRankings: [ArtistRankingItem] {
        var counts: [String: (tracks: Int, plays: Int)] = [:]
        for t in tracks {
            let cur = counts[t.artist] ?? (0, 0)
            counts[t.artist] = (cur.tracks + 1, cur.plays + t.playCount)
        }
        return counts.map { ArtistRankingItem(artist: $0.key, trackCount: $0.value.tracks, playCount: $0.value.plays) }
            .sorted { ($0.playCount, $0.trackCount) > ($1.playCount, $1.trackCount) }
    }

    func refreshStatsAndHistory() {
        self.playHistory = libraryStore.fetchHistory(limit: 100)
        self.weeklyEcho = libraryStore.computeWeeklyEchoStats()
    }

    private static func decodeDownsampledImage(from data: Data, maxDimension: CGFloat = 600) -> NSImage? {
        guard !data.isEmpty else { return nil }
        let sourceOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        if let src = CGImageSourceCreateWithData(data as CFData, sourceOpts as CFDictionary) {
            let thumbOpts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxDimension
            ]
            if let cgImg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) {
                return NSImage(cgImage: cgImg, size: NSSize(width: cgImg.width, height: cgImg.height))
            }
        }
        guard let fallback = NSImage(data: data) else { return nil }
        let w = fallback.size.width
        let h = fallback.size.height
        if w <= maxDimension && h <= maxDimension {
            return fallback
        }
        let scale = maxDimension / max(w, h)
        let targetW = max(1, Int((w * scale).rounded()))
        let targetH = max(1, Int((h * scale).rounded()))
        guard let cg = fallback.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let ctx = CGContext(
                data: nil,
                width: targetW,
                height: targetH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return fallback
        }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
        guard let scaled = ctx.makeImage() else { return fallback }
        return NSImage(cgImage: scaled, size: NSSize(width: targetW, height: targetH))
    }

    private func touchArtworkLru(_ trackId: String) {
        artworkLruOrder.removeAll { $0 == trackId }
        artworkLruOrder.append(trackId)
    }

    private func storeArtworkInCache(_ img: NSImage, for trackId: String) {
        touchArtworkLru(trackId)
        artworkCache[trackId] = img
        guard artworkCache.count > Self.maxArtworkCacheEntries else { return }
        let protectedIds = Set([currentTrack?.id, featuredTrack?.id].compactMap { $0 })
        var idx = 0
        while artworkCache.count > Self.maxArtworkCacheEntries && idx < artworkLruOrder.count {
            let candidate = artworkLruOrder[idx]
            if protectedIds.contains(candidate) {
                idx += 1
                continue
            }
            artworkLruOrder.remove(at: idx)
            artworkCache.removeValue(forKey: candidate)
        }
    }

    func preloadArtwork(for track: TrackItem) {
        if let cached = artworkCache[track.id] {
            touchArtworkLru(track.id)
            if self.currentTrack?.id == track.id && self.currentArtwork == nil {
                self.currentArtwork = cached
                self.updateNowPlayingPlaybackInfo()
            }
            if self.featuredTrack?.id == track.id && self.featuredArtwork == nil {
                self.featuredArtwork = cached
            }
            return
        }
        guard !inFlightArtworkIds.contains(track.id) else { return }
        inFlightArtworkIds.insert(track.id)

        if track.isStreaming, let artStr = track.artworkURLString, !artStr.isEmpty, let url = URL(string: artStr) {
            Task { [weak self] in
                var decoded: NSImage? = nil
                var req = URLRequest(url: url)
                req.timeoutInterval = 10
                req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
                switch track.providerName {
                case "netease": req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
                case "qqmusic": req.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
                case "bilibili": req.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
                default: break
                }
                if let (data, _) = try? await URLSession.shared.data(for: req) {
                    decoded = Self.decodeDownsampledImage(from: data, maxDimension: 600)
                }
                let finalImg = decoded
                await MainActor.run { [weak self] in
                    guard let self = self else { return }
                    self.inFlightArtworkIds.remove(track.id)
                    guard let img = finalImg else { return }
                    self.storeArtworkInCache(img, for: track.id)
                    if self.featuredTrack?.id == track.id {
                        self.featuredArtwork = img
                    }
                    if self.currentTrack?.id == track.id {
                        self.currentArtwork = img
                        self.updateNowPlayingPlaybackInfo()
                    }
                }
            }
            return
        }
        Task { [weak self] in
            guard let self = self else { return }
            var decoded: NSImage? = nil
            if let cachedDisk = SettingsStore.shared.loadCachedArtwork(for: track.id) {
                decoded = Self.decodeDownsampledImage(from: cachedDisk, maxDimension: 600)
            }
            if decoded == nil, let data = await self.libraryStore.loadArtwork(for: track.filePath) {
                decoded = Self.decodeDownsampledImage(from: data, maxDimension: 600)
            }
            let finalImg = decoded
            await MainActor.run { [weak self] in
                guard let self = self else { return }
                self.inFlightArtworkIds.remove(track.id)
                guard let img = finalImg else { return }
                self.storeArtworkInCache(img, for: track.id)
                if self.featuredTrack?.id == track.id {
                    self.featuredArtwork = img
                }
                if self.currentTrack?.id == track.id {
                    self.currentArtwork = img
                    self.updateNowPlayingPlaybackInfo()
                }
            }
        }
    }

    func pickAnotherFeaturedTrack() {
        guard !tracks.isEmpty else { return }
        let candidates = tracks.filter { $0.id != featuredTrack?.id }
        let chosen = candidates.randomElement() ?? tracks[0]
        featuredTrack = chosen
        featuredArtwork = artworkCache[chosen.id]
        preloadArtwork(for: chosen)
    }

    func cyclePlaybackMode() {
        setPlaybackMode(playbackMode.nextMode)
    }

    func setPlaybackMode(_ mode: PlaybackLoopMode) {
        playbackMode = mode
        settings.playbackMode = mode
        SettingsStore.shared.save(settings)
        statusMessage = Loc.t("播放模式：\(mode.localizedTitle)", "Playback mode: \(mode.localizedTitle)")
    }

    func shuffleAllAndPlay() {
        guard !tracks.isEmpty else { return }
        setPlaybackMode(.shuffle)
        let shuffled = tracks.shuffled()
        playbackQueue = shuffled
        if let first = shuffled.first {
            playTrack(first)
        }
    }

    func toggleFavorite(track: TrackItem) {
        let newState = libraryStore.toggleFavorite(trackId: track.id)
        if let idx = tracks.firstIndex(where: { $0.id == track.id }) {
            tracks[idx].isFavorite = newState
        }
        if currentTrack?.id == track.id {
            currentTrack?.isFavorite = newState
        }
        if featuredTrack?.id == track.id {
            featuredTrack?.isFavorite = newState
        }
    }

    func refreshAudioDevices() {
        let raw = audioBridge.enumerateOutputDevices()
        self.devices = raw.map {
            AudioDeviceItem(id: $0.deviceID, uid: $0.uid, name: $0.name, sampleRate: $0.sampleRate, isDefault: $0.isDefault)
        }
    }

    var preferredSwiftUIScheme: ColorScheme? {
        // Always return an explicit ColorScheme matched to effectiveColorScheme so switching
        // into .auto (Follow System) never leaves SwiftUI stuck on a prior manual scheme.
        effectiveColorScheme
    }

    var isLightAppearance: Bool {
        effectiveColorScheme == .light
    }

    var currentOutputDevice: AudioDeviceItem? {
        if settings.selectedDeviceID != 0,
           let matched = devices.first(where: { $0.id == settings.selectedDeviceID }) {
            return matched
        }
        return devices.first(where: \.isDefault) ?? devices.first
    }

    var activeOutputDeviceName: String {
        if let dev = currentOutputDevice {
            return settings.selectedDeviceID == 0
                ? "\(dev.name) (\(Loc.t("系统默认", "Default")))"
                : dev.name
        }
        return Loc.t("系统默认设备", "System Default")
    }

    func applyAppearanceMode(_ mode: AppAppearanceMode, persist: Bool = true) {
        settings.appearanceMode = mode
        if persist {
            SettingsStore.shared.save(settings)
        }
        switch mode {
        case .auto:
            NSApp.appearance = nil
        case .dark:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        case .light:
            NSApp.appearance = NSAppearance(named: .aqua)
        }
        for win in NSApp.windows {
            win.appearance = NSApp.appearance
        }
        refreshEffectiveAppearance()
        if mode == .auto {
            DispatchQueue.main.async { [weak self] in
                self?.refreshEffectiveAppearance()
            }
        }
        if persist {
            statusMessage = Loc.t("外观模式：\(mode.localizedTitle)", "Appearance: \(mode.localizedTitle)")
        }
    }

    func cycleAppearanceMode() {
        applyAppearanceMode(settings.appearanceMode.nextMode)
    }

    func refreshEffectiveAppearance() {
        switch settings.appearanceMode {
        case .dark:
            effectiveColorScheme = .dark
        case .light:
            effectiveColorScheme = .light
        case .auto:
            let globalStyle = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleInterfaceStyle"] as? String
            if let style = globalStyle, !style.isEmpty {
                effectiveColorScheme = (style.caseInsensitiveCompare("Dark") == .orderedSame) ? .dark : .light
            } else if NSApp.appearance == nil {
                // On macOS Light mode AppleInterfaceStyle is absent; verify effectiveAppearance once AppKit settles.
                let match = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
                effectiveColorScheme = (match == .darkAqua) ? .dark : .light
            } else {
                effectiveColorScheme = .light
            }
        }
    }

    func setUiScale(_ scale: Double) {
        let clamped = min(max(scale, 0.80), 1.35)
        settings.uiScale = (clamped * 100.0).rounded() / 100.0
        SettingsStore.shared.save(settings)
    }

    func setPlaybackRate(_ rate: Float) {
        let clamped = min(max(rate, 0.5), 2.0)
        settings.playbackRate = clamped
        audioBridge.playbackRate = clamped
        if playingStreamingTrack, let sp = streamingPlayer, isPlaying {
            sp.rate = clamped
        }
        SettingsStore.shared.save(settings)
        statusMessage = String(format: Loc.t("播放速度：%.2fx", "Playback speed: %.2fx"), clamped)
    }

    func setPitchSemitones(_ semitones: Float) {
        let clamped = min(max(semitones, -12.0), 12.0)
        settings.pitchSemitones = clamped
        audioBridge.pitchSemitones = clamped
        SettingsStore.shared.save(settings)
        statusMessage = String(format: Loc.t("音调偏移：%+.1f 半音", "Pitch shift: %+.1f st"), clamped)
    }

    func toggleVolumeLock() {
        settings.volumeLocked.toggle()
        SettingsStore.shared.save(settings)
        statusMessage = settings.volumeLocked
            ? Loc.t("音量已锁定 (\(Int(settings.volume * 100))%)", "Volume locked (\(Int(settings.volume * 100))%)")
            : Loc.t("音量已解锁", "Volume unlocked")
    }

    func setCrossfadeEnabled(_ enabled: Bool) {
        settings.crossfadeEnabled = enabled
        audioBridge.crossfadeEnabled = enabled
        audioBridge.fadeDurationSeconds = settings.crossfadeSeconds
        SettingsStore.shared.save(settings)
        statusMessage = enabled
            ? Loc.t("切换音乐淡入淡出已开启", "Track fade in/out enabled")
            : Loc.t("切换音乐淡入淡出已关闭", "Track fade in/out disabled")
    }

    func setCrossfadeSeconds(_ seconds: Float) {
        let clamped = min(max(seconds, 0.15), 4.0)
        settings.crossfadeSeconds = clamped
        audioBridge.fadeDurationSeconds = clamped
        SettingsStore.shared.save(settings)
    }

    func toggleMonoAudio() {
        settings.dsp.channelMonoMode = (settings.dsp.channelMonoMode == 1) ? 0 : 1
        saveAndSyncDsp()
        statusMessage = (settings.dsp.channelMonoMode == 1)
            ? Loc.t("已切换至单声道求和输出", "Mono audio enabled")
            : Loc.t("已恢复立体声输出", "Stereo audio restored")
    }

    func startSleepTimer(minutes: Int) {
        stopAfterCurrentTrack = false
        let secs = max(60, minutes * 60)
        sleepTimerRemainingSeconds = secs
        sleepCountdownTimer?.invalidate()
        sleepCountdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] t in
            guard let self = self else { t.invalidate(); return }
            guard let rem = self.sleepTimerRemainingSeconds else { t.invalidate(); return }
            if rem <= 1 {
                t.invalidate()
                self.sleepTimerRemainingSeconds = nil
                self.pausePlaybackSmoothlyForTimer()
            } else {
                self.sleepTimerRemainingSeconds = rem - 1
            }
        }
        statusMessage = Loc.t("音乐定时关闭：\(minutes) 分钟后暂停", "Sleep timer set for \(minutes) min")
    }

    func toggleStopAfterCurrentTrack() {
        if stopAfterCurrentTrack {
            stopAfterCurrentTrack = false
            statusMessage = Loc.t("已取消播完当前曲目暂停", "Canceled stop after track")
        } else {
            cancelSleepTimer(silent: true)
            stopAfterCurrentTrack = true
            statusMessage = Loc.t("将在当前曲目播放完毕后自动暂停", "Will pause after current track")
        }
    }

    func cancelSleepTimer(silent: Bool = false) {
        sleepCountdownTimer?.invalidate()
        sleepCountdownTimer = nil
        sleepTimerRemainingSeconds = nil
        stopAfterCurrentTrack = false
        if !silent {
            statusMessage = Loc.t("已关闭音乐播放定时器", "Sleep timer canceled")
        }
    }

    private func pausePlaybackSmoothlyForTimer() {
        if playingStreamingTrack, let sp = streamingPlayer {
            sp.pause()
            isPlaying = false
        } else if isPlaying {
            audioBridge.pause { [weak self] in
                self?.isPlaying = false
                self?.audioBridge.setKeepAwake(false)
                self?.updateProcessProtection()
                self?.updateNowPlayingPlaybackInfo()
            }
            return
        }
        updateProcessProtection()
        updateNowPlayingPlaybackInfo()
        statusMessage = Loc.t("定时任务触发：已暂停播放", "Sleep timer reached: paused")
    }

    func saveDesktopLyricsSettings() {
        SettingsStore.shared.save(settings)
        NotificationCenter.default.post(name: NSNotification.Name("FurinaDesktopLyricsChanged"), object: nil)
    }

    func toggleDesktopLyrics() {
        settings.desktopLyrics.enabled.toggle()
        saveDesktopLyricsSettings()
    }

    func toggleDesktopLyricsLock() {
        settings.desktopLyrics.locked.toggle()
        saveDesktopLyricsSettings()
        statusMessage = settings.desktopLyrics.locked
            ? Loc.t("桌面歌词已锁定（鼠标穿透）", "Desktop lyrics locked (click-through)")
            : Loc.t("桌面歌词已解锁，可拖动定位", "Desktop lyrics unlocked")
    }

    func searchOnlineLyrics(customQuery: String? = nil) {
        guard let targetTrack = currentTrack ?? featuredTrack ?? tracks.first else { return }
        let queryTitle = (customQuery?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? customQuery!.trimmingCharacters(in: .whitespacesAndNewlines)
            : targetTrack.title
        let artist = (customQuery?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? ""
            : targetTrack.artist
        let dur = duration > 0 ? duration : targetTrack.durationSeconds
        let snapSettings = settings
        let tid = targetTrack.id
        isSearchingOnlineLyrics = true
        Task {
            let results = await StreamingAccountClient.shared.searchOnlineLyricsCandidates(
                title: queryTitle,
                artist: artist,
                durationSeconds: dur,
                settings: snapSettings
            )
            await MainActor.run {
                self.isSearchingOnlineLyrics = false
                self.onlineLyricCandidates = results
                if let best = results.first,
                   self.currentLyrics.isEmpty,
                   (self.currentTrack?.id == tid || (self.currentTrack == nil && self.featuredTrack?.id == tid)) {
                    self.applyOnlineLyricCandidate(best)
                }
            }
        }
    }

    func applyOnlineLyricCandidate(_ candidate: StreamingAccountClient.OnlineLyricCandidate) {
        currentLyrics = candidate.lines
        activeLyricIndex = LyricParser.activeIndex(in: candidate.lines, at: currentTime)
        matchedLyricSourceLabel = "\(candidate.provider) · \(candidate.title)"
        if let targetId = (currentTrack ?? featuredTrack)?.id {
            SettingsStore.shared.saveCachedLyrics(candidate.lines, for: targetId)
            cacheSizeBytes = SettingsStore.shared.calculateCacheSizeBytes()
        }
        statusMessage = Loc.t("已匹配在线歌词：\(candidate.title) (\(candidate.provider))", "Matched lyrics: \(candidate.title) (\(candidate.provider))")
    }

    func setProcessProtectionEnabled(_ enabled: Bool) {
        settings.processProtectionEnabled = enabled
        SettingsStore.shared.save(settings)
        updateProcessProtection()
        statusMessage = enabled
            ? Loc.t("已启用音频播放进程保护 (App Nap 免疫 / 低延迟)", "Audio process protection enabled")
            : Loc.t("已关闭音频播放进程保护", "Audio process protection disabled")
    }

    func setKeepAwakeDuringPlayback(_ enabled: Bool) {
        settings.keepAwakeDuringPlayback = enabled
        SettingsStore.shared.save(settings)
        audioBridge.setKeepAwake(enabled && isPlaying)
        updateProcessProtection()
    }

    func updateProcessProtection() {
        let shouldProtect = settings.processProtectionEnabled
        if shouldProtect && processProtectionToken == nil {
            var opts: ProcessInfo.ActivityOptions = [.userInitiated, .latencyCritical]
            if settings.keepAwakeDuringPlayback {
                opts.insert(.idleSystemSleepDisabled)
            }
            processProtectionToken = ProcessInfo.processInfo.beginActivity(
                options: opts,
                reason: "FurinaPlayer Real-Time CoreAudio & DSP Process Protection"
            )
            isProcessProtectionActive = true
        } else if !shouldProtect, let token = processProtectionToken {
            ProcessInfo.processInfo.endActivity(token)
            processProtectionToken = nil
            isProcessProtectionActive = false
        }
    }

    func selectAudioDevice(_ deviceID: UInt32) {
        settings.selectedDeviceID = deviceID
        SettingsStore.shared.save(settings)
        refreshAudioDevices()
        hotReopenCurrentAudioOutputIfNeeded()
        statusMessage = Loc.t("输出设备已切换至：\(activeOutputDeviceName)", "Switched output to \(activeOutputDeviceName)")
    }

    func setOutputMode(_ mode: MacOutputMode) {
        settings.outputMode = mode
        SettingsStore.shared.save(settings)
        hotReopenCurrentAudioOutputIfNeeded()
        statusMessage = Loc.t("输出模式已切换：\(mode.localizedTitle)", "Output mode: \(mode.localizedTitle)")
    }

    private func hotReopenCurrentAudioOutputIfNeeded() {
        guard !playingStreamingTrack,
              let url = activeLocalAudioURL ?? currentTrack?.fileURL,
              FileManager.default.fileExists(atPath: url.path) else {
            syncDspConfigToEngine()
            return
        }
        let wasPlaying = isPlaying
        let resumeTime = currentTime
        let exclusive = (settings.outputMode == .coreAudioExclusive)
        do {
            try audioBridge.openFile(at: url, exclusiveMode: exclusive, deviceID: settings.selectedDeviceID)
            if resumeTime > 0.2 {
                audioBridge.seek(toSeconds: resumeTime)
            }
            activeSampleRate = audioBridge.currentSampleRate
            syncDspConfigToEngine()
            if wasPlaying {
                isPlaying = audioBridge.play()
                audioBridge.setKeepAwake(settings.keepAwakeDuringPlayback)
            }
        } catch {
            statusMessage = Loc.t("切换音频输出失败: \(error.localizedDescription)", "Audio output switch error: \(error.localizedDescription)")
        }
    }

    func loadOpraCatalog() {
        let count = furina_opra_count()
        var list: [OpraProfileItem] = []
        for i in 0..<count {
            var p = FurinaOpraProfile()
            if furina_opra_get(i, &p) {
                let vendor = withUnsafePointer(to: &p.vendor) { $0.withMemoryRebound(to: CChar.self, capacity: 64) { String(cString: $0) } }
                let model = withUnsafePointer(to: &p.model) { $0.withMemoryRebound(to: CChar.self, capacity: 96) { String(cString: $0) } }
                let source = withUnsafePointer(to: &p.source) { $0.withMemoryRebound(to: CChar.self, capacity: 48) { String(cString: $0) } }
                let bands = withUnsafePointer(to: &p.bands) { ptr -> [Float] in
                    ptr.withMemoryRebound(to: Float.self, capacity: 10) { buf in
                        Array(UnsafeBufferPointer(start: buf, count: 10))
                    }
                }
                list.append(OpraProfileItem(id: i, vendor: vendor, model: model, source: source, preampDb: p.preampDb, bands: bands))
            }
        }
        self.opraProfiles = list
    }

    func loadSrcCatalog() {
        let count = furina_src_profile_count()
        var list: [SrcProfileItem] = []
        for i in 0..<count {
            var info = FurinaSrcProfileInfo()
            if furina_src_profile_get(i, &info) {
                let code = withUnsafePointer(to: &info.id) { $0.withMemoryRebound(to: CChar.self, capacity: 48) { String(cString: $0) } }
                let name = withUnsafePointer(to: &info.name) { $0.withMemoryRebound(to: CChar.self, capacity: 64) { String(cString: $0) } }
                let family = withUnsafePointer(to: &info.family) { $0.withMemoryRebound(to: CChar.self, capacity: 32) { String(cString: $0) } }
                let desc = withUnsafePointer(to: &info.description) { $0.withMemoryRebound(to: CChar.self, capacity: 160) { String(cString: $0) } }
                list.append(SrcProfileItem(
                    id: i, code: code, name: name, family: family, description: desc,
                    referenceTaps: info.referenceTaps, attenuationDb: info.attenuationDb, isMinimumPhase: info.isMinimumPhase
                ))
            }
        }
        self.srcProfiles = list
    }

    func loadRoomIR(from url: URL) {
        var taps: Int32 = 0
        do {
            try audioBridge.loadRoomIR(from: url, tapCountOut: &taps)
            settings.dsp.roomIrEnabled = true
            settings.dsp.roomCorrectionEnabled = true
            settings.dsp.roomIrName = url.lastPathComponent
            roomIrLoaded = true
            roomIrTaps = taps
            statusMessage = Loc.t("已载入房间脉冲响应：\(url.lastPathComponent) (\(taps) taps)", "Loaded Room IR: \(url.lastPathComponent) (\(taps) taps)")
            saveAndSyncDsp()
        } catch {
            statusMessage = Loc.t("无法载入房间脉冲文件：\(error.localizedDescription)", "Failed to load IR: \(error.localizedDescription)")
        }
    }

    func clearRoomIR() {
        if let dsp = audioBridge.dspEngine {
            furina_dsp_clear_room_ir(dsp)
        }
        settings.dsp.roomIrEnabled = false
        settings.dsp.roomIrName = ""
        roomIrLoaded = false
        roomIrTaps = 0
        saveAndSyncDsp()
    }

    func importApoEq(from url: URL, targetIsOpra: Bool) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            statusMessage = Loc.t("无法读取 EQ 文本文件", "Failed to read EQ text file")
            return
        }
        var preamp: Float = 0.0
        var bands = [Float](repeating: 0.0, count: 10)
        let ok = text.withCString { cStr in
            bands.withUnsafeMutableBufferPointer { buf in
                furina_dsp_parse_apo_eq(cStr, &preamp, buf.baseAddress)
            }
        }
        if ok {
            if targetIsOpra {
                settings.dsp.opraEnabled = true
                settings.dsp.opraSelectedVendor = "AutoEq / APO"
                settings.dsp.opraSelectedModel = url.deletingPathExtension().lastPathComponent
                settings.dsp.opraPreampDb = preamp
                settings.dsp.opraBands = bands
            } else {
                pushEqUndoSnapshot()
                settings.dsp.eqEnabled = true
                settings.dsp.preampDb = preamp
                settings.dsp.eqBands = bands
                syncParametric10FromGraphic()
                applyEqAutoPreampIfEnabled()
            }
            statusMessage = Loc.t("已导入 AutoEq / APO 曲线：\(url.lastPathComponent)", "Imported APO EQ: \(url.lastPathComponent)")
            saveAndSyncDsp()
        } else {
            statusMessage = Loc.t("未识别到有效的 Filter 行", "No valid Filter lines found")
        }
    }

    func applyOpraProfile(_ profile: OpraProfileItem) {
        settings.dsp.opraEnabled = true
        settings.dsp.opraAdvanced = false
        settings.dsp.opraSelectedVendor = profile.vendor
        settings.dsp.opraSelectedModel = profile.model
        settings.dsp.opraPreampDb = profile.preampDb
        settings.dsp.opraBands = profile.bands
        let key = "\(profile.vendor)|\(profile.model)"
        settings.opraRecent.removeAll { $0 == key }
        settings.opraRecent.insert(key, at: 0)
        if settings.opraRecent.count > 12 { settings.opraRecent = Array(settings.opraRecent.prefix(12)) }
        saveAndSyncDsp()
    }

    func applyOpraJsonPreset(_ preset: OpraJsonPresetItem, enable: Bool = true) {
        settings.dsp.opraEnabled = enable
        settings.dsp.opraAdvanced = true
        settings.dsp.opraSelectedVendor = preset.vendorName
        settings.dsp.opraSelectedVendorId = preset.vendorId
        settings.dsp.opraSelectedProductId = preset.productId
        settings.dsp.opraSelectedPresetId = preset.id
        settings.dsp.opraSelectedModel = preset.productName
        settings.dsp.opraPreampDb = preset.preampDb
        settings.dsp.opraParametricBands = preset.bands.map {
            ParametricEqBandModel(enabled: true, filterType: $0.filterType, freqHz: $0.freqHz, gainDb: $0.gainDb, q: $0.q, scope: 0)
        }
        let key = "\(preset.vendorName)|\(preset.productName)"
        settings.opraRecent.removeAll { $0 == key }
        settings.opraRecent.insert(key, at: 0)
        if settings.opraRecent.count > 20 { settings.opraRecent = Array(settings.opraRecent.prefix(20)) }
        saveAndSyncDsp()
    }

    func toggleOpraProductFavorite(vendorName: String, productName: String) {
        let key = "\(vendorName)|\(productName)"
        if let idx = settings.opraFavorites.firstIndex(of: key) {
            settings.opraFavorites.remove(at: idx)
        } else {
            settings.opraFavorites.append(key)
        }
        SettingsStore.shared.save(settings)
        objectWillChange.send()
    }

    func isOpraProductFavorite(vendorName: String, productName: String) -> Bool {
        settings.opraFavorites.contains("\(vendorName)|\(productName)")
    }

    func toggleOpraFavorite(_ profile: OpraProfileItem) {
        let key = "\(profile.vendor)|\(profile.model)"
        if let idx = settings.opraFavorites.firstIndex(of: key) {
            settings.opraFavorites.remove(at: idx)
        } else {
            settings.opraFavorites.append(key)
        }
        SettingsStore.shared.save(settings)
        objectWillChange.send()
    }

    func isOpraFavorite(_ profile: OpraProfileItem) -> Bool {
        settings.opraFavorites.contains("\(profile.vendor)|\(profile.model)")
    }

    func moveDspModule(fromIndex: Int, direction: Int) {
        let target = fromIndex + direction
        guard settings.dsp.moduleOrder.indices.contains(fromIndex),
              settings.dsp.moduleOrder.indices.contains(target) else { return }
        settings.dsp.moduleOrder.swapAt(fromIndex, target)
        saveAndSyncDsp()
    }

    func resetDspModuleOrder() {
        settings.dsp.moduleOrder = [0, 1, 2, 3, 4, 5]
        saveAndSyncDsp()
    }

    // MARK: - Desktop Pet Notifications

    func triggerPetClickPreview() {
        petPreviewState = nil
        petClickTriggerCounter &+= 1
    }

    func setPetPreviewState(_ state: PetAnimationState?) {
        petPreviewState = state
        notifyPetSettingsChanged()
    }

    func notifyPetSettingsChanged() {
        NotificationCenter.default.post(name: Self.petSettingsDidChangeNotification, object: nil)
        petSaveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            SettingsStore.shared.save(self.settings)
        }
        petSaveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: item)
    }

    func requestPetResetPosition() {
        settings.desktopPet.savedFrame = nil
        SettingsStore.shared.save(settings)
        NotificationCenter.default.post(name: Self.petResetPositionNotification, object: nil)
    }

    // MARK: - EQ Undo / Redo, Bidirectional Sync, Auto Preamp & User Presets

    private func currentEqSnapshot() -> EqUndoSnapshot {
        EqUndoSnapshot(
            preampDb: settings.dsp.preampDb,
            tiltDb: settings.dsp.eqTiltDb,
            strengthPct: settings.dsp.eqStrengthPercent,
            bands10: settings.dsp.eqBands,
            parametricBands: settings.dsp.parametricBands
        )
    }

    private func applyEqSnapshot(_ snapshot: EqUndoSnapshot) {
        settings.dsp.preampDb = snapshot.preampDb
        settings.dsp.eqTiltDb = snapshot.tiltDb
        settings.dsp.eqStrengthPercent = snapshot.strengthPct
        settings.dsp.eqBands = snapshot.bands10
        settings.dsp.parametricBands = snapshot.parametricBands
        saveAndSyncDsp()
    }

    func pushEqUndoSnapshot() {
        let snap = currentEqSnapshot()
        if eqUndoStack.last == snap { return }
        eqUndoStack.append(snap)
        if eqUndoStack.count > 40 {
            eqUndoStack.removeFirst(eqUndoStack.count - 40)
        }
        eqRedoStack.removeAll()
    }

    func undoEq() {
        guard let previous = eqUndoStack.popLast() else { return }
        eqRedoStack.append(currentEqSnapshot())
        applyEqSnapshot(previous)
    }

    func redoEq() {
        guard let next = eqRedoStack.popLast() else { return }
        eqUndoStack.append(currentEqSnapshot())
        applyEqSnapshot(next)
    }

    func syncGraphic10FromParametric() {
        settings.dsp.eqBands = EqPresetCatalog.sync10BandsFromParametric(settings.dsp.parametricBands)
    }

    func syncParametric10FromGraphic() {
        settings.dsp.parametricBands = EqPresetCatalog.syncParametric10FromBands(
            settings.dsp.eqBands,
            existing: settings.dsp.parametricBands
        )
    }

    func applyEqAutoPreampIfEnabled() {
        guard settings.dsp.eqAutoPreamp else { return }
        settings.dsp.preampDb = EqPresetCatalog.recommendedAutoPreamp(
            bands10: settings.dsp.eqBands,
            parametric: settings.dsp.parametricBands
        )
    }

    func saveUserEqPreset(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let preset = UserEqPresetModel(
            name: trimmed,
            preampDb: settings.dsp.preampDb,
            bands10: settings.dsp.eqBands,
            parametricBands: settings.dsp.parametricBands
        )
        if let idx = settings.dsp.userEqPresets.firstIndex(where: { $0.name == trimmed }) {
            var updated = preset
            updated.id = settings.dsp.userEqPresets[idx].id
            settings.dsp.userEqPresets[idx] = updated
        } else {
            settings.dsp.userEqPresets.append(preset)
        }
        SettingsStore.shared.save(settings)
        statusMessage = Loc.t("已保存 EQ 预设：\(trimmed)", "Saved EQ preset: \(trimmed)")
    }

    func applyUserEqPreset(_ preset: UserEqPresetModel) {
        pushEqUndoSnapshot()
        settings.dsp.eqEnabled = true
        settings.dsp.preampDb = preset.preampDb
        if preset.bands10.count == 10 {
            settings.dsp.eqBands = preset.bands10
        }
        if !preset.parametricBands.isEmpty {
            settings.dsp.parametricBands = preset.parametricBands
        } else {
            syncParametric10FromGraphic()
        }
        applyEqAutoPreampIfEnabled()
        saveAndSyncDsp()
        statusMessage = Loc.t("已应用 EQ 预设：\(preset.name)", "Applied EQ preset: \(preset.name)")
    }

    func deleteUserEqPreset(id: String) {
        settings.dsp.userEqPresets.removeAll { $0.id == id }
        SettingsStore.shared.save(settings)
    }

    // MARK: - Mix Assistant & Audiometry Compensation

    func runMixAssistantAnalysis() {
        guard !isMixAssistantAnalyzing else { return }
        isMixAssistantAnalyzing = true
        let fileURL = (currentTrack?.isStreaming == true) ? activeLocalAudioURL : (currentTrack?.fileURL ?? activeLocalAudioURL)
        let liveSpectrum = spectrumBins
        let mixSettings = settings.dsp.mixAssistant
        let opraActive = settings.dsp.opraEnabled
        let opraModel = [settings.dsp.opraSelectedVendor, settings.dsp.opraSelectedModel]
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = MixAssistantAnalyzer.analyzeAudioAndSolve(
                fileURL: fileURL,
                liveSpectrum64: liveSpectrum,
                settings: mixSettings,
                opraActive: opraActive,
                opraModelName: opraModel
            )
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.mixAssistantResult = result
                self.isMixAssistantAnalyzing = false
                self.statusMessage = Loc.t(
                    "智能混音分析完成：\(result.detectedGenreName) → \(result.targetName)",
                    "Mix Assistant complete: \(result.detectedGenreName) → \(result.targetName)"
                )
            }
        }
    }

    func applyMixAssistantSolution() {
        guard let result = mixAssistantResult else { return }
        pushEqUndoSnapshot()
        settings.dsp.eqBands = result.bands10
        settings.dsp.parametricBands = result.parametricBands
        settings.dsp.preampDb = result.preampDb
        settings.dsp.eqEnabled = true
        mixAssistantAbBypass = false
        mixAssistantSavedBeforeAb = nil
        saveAndSyncDsp()
        statusMessage = Loc.t(
            "已应用智能混音方案：\(result.targetName)",
            "Applied Mix Assistant: \(result.targetName)"
        )
    }

    func toggleMixAssistantAB() {
        if !mixAssistantAbBypass {
            mixAssistantSavedBeforeAb = (
                settings.dsp.eqBands,
                settings.dsp.parametricBands,
                settings.dsp.preampDb
            )
            settings.dsp.eqBands = [Float](repeating: 0.0, count: 10)
            settings.dsp.parametricBands = DspSettingsModel.defaultTenBandParametricNodes()
            settings.dsp.preampDb = 0.0
            mixAssistantAbBypass = true
            saveAndSyncDsp()
            statusMessage = Loc.t("Mix Assistant A/B：已切换为旁路对比", "Mix Assistant A/B: Bypassed")
        } else {
            if let saved = mixAssistantSavedBeforeAb {
                settings.dsp.eqBands = saved.0
                settings.dsp.parametricBands = saved.1
                settings.dsp.preampDb = saved.2
            } else if let result = mixAssistantResult {
                settings.dsp.eqBands = result.bands10
                settings.dsp.parametricBands = result.parametricBands
                settings.dsp.preampDb = result.preampDb
            }
            mixAssistantSavedBeforeAb = nil
            mixAssistantAbBypass = false
            saveAndSyncDsp()
            statusMessage = Loc.t("Mix Assistant A/B：已恢复方案输出", "Mix Assistant A/B: Active")
        }
    }

    func resetMixAssistant() {
        mixAssistantResult = nil
        mixAssistantAbBypass = false
        mixAssistantSavedBeforeAb = nil
        settings.dsp.mixAssistant = MixAssistantSettingsModel()
        SettingsStore.shared.save(settings)
        statusMessage = Loc.t("已重置智能混音助手设置", "Mix Assistant reset")
    }

    func applyAudiometryCompensation(result: HearingAnalysisResult) {
        pushEqUndoSnapshot()
        settings.audiometry.goldenEarScore = result.goldenEarScore
        settings.audiometry.gradeLabel = result.gradeLabel
        settings.audiometry.summaryText = result.summaryText
        settings.audiometry.recommendedPreampDb = result.recommendedPreampDb
        settings.audiometry.recommendedBands10 = result.recommendedBands10

        settings.dsp.eqEnabled = true
        settings.dsp.eqBands = result.recommendedBands10
        syncParametric10FromGraphic()
        settings.dsp.preampDb = result.recommendedPreampDb
        saveAndSyncDsp()
        statusMessage = Loc.t(
            "已将纯音测听补偿曲线应用至均衡器（\(result.gradeLabel)）",
            "Applied hearing compensation EQ (\(result.gradeLabel))"
        )
    }

    // MARK: - Tag Workbench Library Sync

    func workbenchApplyLibraryUpdates(editedTracks: [TrackItem]) {
        guard !editedTracks.isEmpty else { return }
        for edited in editedTracks {
            libraryStore.updateTrackMetadata(
                trackId: edited.id,
                title: edited.title,
                artist: edited.artist,
                album: edited.album
            )
            artworkCache.removeValue(forKey: edited.id)
            artworkLruOrder.removeAll { $0 == edited.id }
            if let artData = edited.artworkData, !artData.isEmpty,
               let img = Self.decodeDownsampledImage(from: artData, maxDimension: 600) {
                storeArtworkInCache(img, for: edited.id)
            } else {
                try? FileManager.default.removeItem(at: SettingsStore.shared.cachedArtworkURL(for: edited.id))
            }

            if let idx = tracks.firstIndex(where: { $0.id == edited.id }) {
                var merged = tracks[idx]
                merged.title = edited.title
                merged.artist = edited.artist
                merged.album = edited.album
                tracks[idx] = merged
            }
            if let qIdx = playbackQueue.firstIndex(where: { $0.id == edited.id }) {
                var merged = playbackQueue[qIdx]
                merged.title = edited.title
                merged.artist = edited.artist
                merged.album = edited.album
                playbackQueue[qIdx] = merged
            }
            if var cur = currentTrack, cur.id == edited.id {
                cur.title = edited.title
                cur.artist = edited.artist
                cur.album = edited.album
                currentTrack = cur
                currentArtwork = artworkCache[cur.id]
                var reloadedLyrics = LyricParser.loadLyrics(for: cur.fileURL)
                if reloadedLyrics.isEmpty, let cached = SettingsStore.shared.loadCachedLyrics(for: cur.id) {
                    reloadedLyrics = cached
                }
                currentLyrics = reloadedLyrics
                activeLyricIndex = LyricParser.activeIndex(in: reloadedLyrics, at: currentTime)
                updateNowPlayingPlaybackInfo()
            }
            if var feat = featuredTrack, feat.id == edited.id {
                feat.title = edited.title
                feat.artist = edited.artist
                feat.album = edited.album
                featuredTrack = feat
                featuredArtwork = artworkCache[feat.id]
            }
        }
        cacheSizeBytes = SettingsStore.shared.calculateCacheSizeBytes()
        statusMessage = Loc.t(
            "已同步标签工作台更新至曲库（\(editedTracks.count) 首）",
            "Synced \(editedTracks.count) track updates to library"
        )
    }

    func saveAndSyncDsp() {
        SettingsStore.shared.save(settings)
        syncDspConfigToEngine()
    }

    func buildCurrentDspConfig() -> FurinaDspConfig {
        var cfg = FurinaDspConfig()
        let effectiveSr = max(8000, Int32(audioBridge.targetOutputSampleRate > 0 ? audioBridge.targetOutputSampleRate : audioBridge.currentSampleRate))
        furina_dsp_default_config(&cfg, effectiveSr)

        cfg.eqEnabled = settings.dsp.eqEnabled
        cfg.preampDb = settings.dsp.preampDb
        cfg.parametricEqAdvanced = settings.dsp.parametricEqAdvanced
        cfg.eqTiltDb = settings.dsp.eqTiltDb
        cfg.eqStrengthPercent = settings.dsp.eqStrengthPercent
        let sourceParametric = settings.dsp.parametricBands.isEmpty
            ? EqPresetCatalog.syncParametric10FromBands(settings.dsp.eqBands, existing: [])
            : settings.dsp.parametricBands
        let pBands = Array(sourceParametric.prefix(16))
        cfg.parametricBandCount = Int32(pBands.count)
        withUnsafeMutablePointer(to: &cfg.parametricBands) { ptr in
            ptr.withMemoryRebound(to: FurinaParametricBand.self, capacity: 16) { buf in
                for i in 0..<pBands.count {
                    buf[i] = FurinaParametricBand(
                        enabled: pBands[i].enabled,
                        filterType: pBands[i].filterType,
                        freqHz: pBands[i].freqHz,
                        gainDb: pBands[i].gainDb,
                        q: pBands[i].q,
                        scope: pBands[i].scope
                    )
                }
            }
        }
        withUnsafeMutablePointer(to: &cfg.eqBands) { ptr in
            ptr.withMemoryRebound(to: Float.self, capacity: 10) { buf in
                for i in 0..<min(10, settings.dsp.eqBands.count) {
                    buf[i] = settings.dsp.eqBands[i]
                }
            }
        }

        cfg.opraEnabled = settings.dsp.opraEnabled
        cfg.opraPreampDb = settings.dsp.opraPreampDb
        cfg.opraAdvanced = settings.dsp.opraAdvanced
        cfg.opraVoicingAdjusted = settings.dsp.opraVoicingAdjusted
        let oBands = Array(settings.dsp.opraParametricBands.prefix(16))
        cfg.opraBandCount = Int32(oBands.count)
        withUnsafeMutablePointer(to: &cfg.opraParametricBands) { ptr in
            ptr.withMemoryRebound(to: FurinaParametricBand.self, capacity: 16) { buf in
                for i in 0..<oBands.count {
                    buf[i] = FurinaParametricBand(
                        enabled: oBands[i].enabled,
                        filterType: oBands[i].filterType,
                        freqHz: oBands[i].freqHz,
                        gainDb: oBands[i].gainDb,
                        q: oBands[i].q,
                        scope: oBands[i].scope
                    )
                }
            }
        }
        withUnsafeMutablePointer(to: &cfg.opraBands) { ptr in
            ptr.withMemoryRebound(to: Float.self, capacity: 10) { buf in
                for i in 0..<min(10, settings.dsp.opraBands.count) {
                    buf[i] = settings.dsp.opraBands[i]
                }
            }
        }

        cfg.headroomEnabled = settings.dsp.headroomEnabled
        cfg.headroomDb = settings.dsp.headroomDb
        cfg.compressorEnabled = settings.dsp.compressorEnabled
        cfg.compThresholdDb = settings.dsp.compThresholdDb
        cfg.compRatio = settings.dsp.compRatio
        cfg.compAttackMs = settings.dsp.compAttackMs
        cfg.compReleaseMs = settings.dsp.compReleaseMs
        cfg.compMakeupDb = settings.dsp.compMakeupDb
        cfg.stereoWidthEnabled = settings.dsp.stereoWidthEnabled
        cfg.stereoWidth = settings.dsp.stereoWidth
        cfg.crossfeedEnabled = settings.dsp.crossfeedEnabled
        cfg.crossfeedLevel = settings.dsp.crossfeedLevel
        cfg.crossfeedCutoffHz = settings.dsp.crossfeedCutoffHz
        cfg.limiterEnabled = settings.dsp.limiterEnabled
        cfg.limiterCeilingDb = settings.dsp.limiterCeilingDb
        cfg.channelBalance = settings.dsp.channelBalance
        cfg.invertPhaseLeft = settings.dsp.invertPhaseLeft
        cfg.invertPhaseRight = settings.dsp.invertPhaseRight
        cfg.deEsserEnabled = settings.dsp.deEsserEnabled
        cfg.deEsserFreqHz = settings.dsp.deEsserFreqHz
        cfg.deEsserThresholdDb = settings.dsp.deEsserThresholdDb
        cfg.deEsserAmount = settings.dsp.deEsserAmount
        cfg.multibandEnabled = settings.dsp.multibandEnabled
        cfg.multibandThresholdDb = settings.dsp.multibandThresholdDb
        cfg.multibandRatio = settings.dsp.multibandRatio
        cfg.multibandLowGainDb = settings.dsp.multibandLowGainDb
        cfg.multibandMidGainDb = settings.dsp.multibandMidGainDb
        cfg.multibandHighGainDb = settings.dsp.multibandHighGainDb
        // Neoverb 3-Engine Pro
        let nv = settings.dsp.neoverb
        cfg.neoverb.enabled = nv.enabled
        cfg.neoverb.presetIndex = Int32(NeoverbPresetCatalog.presets.firstIndex(where: { $0.name == nv.presetName }) ?? 0)
        cfg.neoverb.blendX = nv.blendX
        cfg.neoverb.blendY = nv.blendY

        cfg.neoverb.reflectionsSpace = nv.reflectionsSpace
        cfg.neoverb.reflectionsTimeMs = nv.reflectionsTimeMs
        cfg.neoverb.reflectionsSize = nv.reflectionsSize
        cfg.neoverb.reflectionsDiffusion = nv.reflectionsDiffusion
        cfg.neoverb.reflectionsAngle = nv.reflectionsAngle
        cfg.neoverb.reflectionsLowpassHz = nv.reflectionsLowpassHz

        cfg.neoverb.plateSpace = nv.plateSpace
        cfg.neoverb.plateType = nv.plateType
        cfg.neoverb.plateSize = nv.plateSize
        cfg.neoverb.plateDiffusion = nv.plateDiffusion
        cfg.neoverb.plateAttackPct = nv.plateAttackPct
        cfg.neoverb.plateCrossoverHz = nv.plateCrossoverHz
        cfg.neoverb.plateHiLoBalance = nv.plateHiLoBalance
        cfg.neoverb.plateDampingHz = nv.plateDampingHz
        cfg.neoverb.plateSyncEnabled = nv.plateSyncEnabled

        cfg.neoverb.hallSpace = nv.hallSpace
        cfg.neoverb.hallType = nv.hallType
        cfg.neoverb.hallSize = nv.hallSize
        cfg.neoverb.hallDiffusion = nv.hallDiffusion
        cfg.neoverb.hallAttackPct = nv.hallAttackPct
        cfg.neoverb.hallCrossoverHz = nv.hallCrossoverHz
        cfg.neoverb.hallHiLoBalance = nv.hallHiLoBalance
        cfg.neoverb.hallDampingHz = nv.hallDampingHz
        cfg.neoverb.hallSyncEnabled = nv.hallSyncEnabled

        cfg.neoverb.modMode = nv.modMode
        cfg.neoverb.modRateHz = nv.modRateHz
        cfg.neoverb.modDepthPct = nv.modDepthPct
        cfg.neoverb.preDelayMs = nv.preDelayMs
        cfg.neoverb.smoothPct = nv.smoothPct
        cfg.neoverb.dryWetPct = nv.dryWetPct
        cfg.neoverb.levelDb = nv.levelDb

        cfg.neoverb.preEqEnabled = nv.preEqEnabled
        withUnsafeMutablePointer(to: &cfg.neoverb.preEqBands) { ptr in
            ptr.withMemoryRebound(to: FurinaParametricBand.self, capacity: 3) { buf in
                for i in 0..<min(3, nv.preEqBands.count) {
                    let b = nv.preEqBands[i]
                    buf[i] = FurinaParametricBand(
                        enabled: b.enabled,
                        filterType: b.filterType,
                        freqHz: b.freqHz,
                        gainDb: b.gainDb,
                        q: b.q,
                        scope: b.scope
                    )
                }
            }
        }
        cfg.neoverb.reverbEqEnabled = nv.reverbEqEnabled
        withUnsafeMutablePointer(to: &cfg.neoverb.reverbEqBands) { ptr in
            ptr.withMemoryRebound(to: FurinaParametricBand.self, capacity: 3) { buf in
                for i in 0..<min(3, nv.reverbEqBands.count) {
                    let b = nv.reverbEqBands[i]
                    buf[i] = FurinaParametricBand(
                        enabled: b.enabled,
                        filterType: b.filterType,
                        freqHz: b.freqHz,
                        gainDb: b.gainDb,
                        q: b.q,
                        scope: b.scope
                    )
                }
            }
        }
        cfg.neoverb.autoCutEnabled = nv.autoCutEnabled
        cfg.neoverb.unmaskEnabled = nv.unmaskEnabled
        cfg.neoverb.unmaskAmountPct = nv.unmaskAmountPct

        cfg.reverbEnabled = nv.enabled || settings.dsp.reverbEnabled
        cfg.reverbRoomSize = settings.dsp.reverbRoomSize
        cfg.reverbDamping = settings.dsp.reverbDamping
        cfg.reverbMix = settings.dsp.reverbMix
        withUnsafeMutablePointer(to: &cfg.moduleOrder) { ptr in
            ptr.withMemoryRebound(to: Int32.self, capacity: 6) { buf in
                for i in 0..<min(6, settings.dsp.moduleOrder.count) {
                    buf[i] = settings.dsp.moduleOrder[i]
                }
            }
        }

        // SRC
        cfg.srcEnabled = settings.dsp.srcEnabled
        cfg.srcTargetSampleRate = settings.dsp.srcTargetSampleRate
        cfg.srcMultiplier = settings.dsp.srcMultiplier
        cfg.srcFilter1xIndex = settings.dsp.srcFilter1xIndex
        cfg.srcFilterNxIndex = settings.dsp.srcFilterNxIndex
        cfg.srcQuality = settings.dsp.srcQuality
        cfg.srcDitherMode = settings.dsp.srcDitherMode
        cfg.srcAbCompareBypass = settings.dsp.srcAbCompareBypass
        cfg.upsampleFactor = settings.dsp.srcEnabled ? max(1, settings.dsp.srcMultiplier) : 1

        // SDM
        cfg.sdmEnabled = settings.dsp.sdmEnabled
        cfg.sdmTargetDsdRate = settings.dsp.sdmTargetDsdRate
        cfg.sdmQualityProfile = settings.dsp.sdmQualityProfile
        cfg.sdmOrder = settings.dsp.sdmOrder
        cfg.sdmExtraLoopMode = settings.dsp.sdmExtraLoopMode
        cfg.sdmSoundProfile = settings.dsp.sdmSoundProfile
        cfg.sdmDopPassthrough = settings.dsp.sdmDopPassthrough
        cfg.sdmDsd512PreMod = settings.dsp.sdmDsd512PreMod
        cfg.sdmLiveAudition = settings.dsp.sdmLiveAudition

        // Sound Effects
        cfg.soundEffectEnabled = settings.dsp.soundEffectEnabled
        cfg.soundEffectPreset = settings.dsp.soundEffectPreset
        cfg.soundEffectMix = settings.dsp.soundEffectMix

        // Room Correction
        cfg.roomCorrectionEnabled = settings.dsp.roomCorrectionEnabled
        cfg.roomTrimDb = settings.dsp.roomTrimDb
        cfg.roomLowTiltDb = settings.dsp.roomLowTiltDb
        cfg.roomHighTiltDb = settings.dsp.roomHighTiltDb
        withUnsafeMutablePointer(to: &cfg.roomModeFreqs) { ptr in
            ptr.withMemoryRebound(to: Float.self, capacity: 6) { buf in
                for i in 0..<min(6, settings.dsp.roomModeFreqs.count) { buf[i] = settings.dsp.roomModeFreqs[i] }
            }
        }
        withUnsafeMutablePointer(to: &cfg.roomModeGainsDb) { ptr in
            ptr.withMemoryRebound(to: Float.self, capacity: 6) { buf in
                for i in 0..<min(6, settings.dsp.roomModeGainsDb.count) { buf[i] = settings.dsp.roomModeGainsDb[i] }
            }
        }
        withUnsafeMutablePointer(to: &cfg.roomModeQs) { ptr in
            ptr.withMemoryRebound(to: Float.self, capacity: 6) { buf in
                for i in 0..<min(6, settings.dsp.roomModeQs.count) { buf[i] = settings.dsp.roomModeQs[i] }
            }
        }
        cfg.roomIrEnabled = settings.dsp.roomIrEnabled

        // Virtual Stage
        cfg.virtualStageEnabled = settings.dsp.virtualStageEnabled
        cfg.virtualStageStrength = settings.dsp.virtualStageStrength
        cfg.virtualStageAzimuth = settings.dsp.virtualStageAzimuth
        cfg.virtualStageReflection = settings.dsp.virtualStageReflection
        cfg.virtualStageHrtf = settings.dsp.virtualStageHrtf

        // Stereo Field & Channel Matrix
        cfg.stereoFieldEnabled = settings.dsp.stereoFieldEnabled
        cfg.stereoCenterGainDb = settings.dsp.stereoCenterGainDb
        cfg.stereoSideGainDb = settings.dsp.stereoSideGainDb
        cfg.stereoMonoBassHz = settings.dsp.stereoMonoBassHz
        cfg.channelMatrixEnabled = settings.dsp.channelMatrixEnabled
        cfg.matrixLL = settings.dsp.matrixLL
        cfg.matrixRL = settings.dsp.matrixRL
        cfg.matrixLR = settings.dsp.matrixLR
        cfg.matrixRR = settings.dsp.matrixRR
        cfg.channelMonoMode = settings.dsp.channelMonoMode
        cfg.swapLeftRight = settings.dsp.swapLeftRight
        return cfg
    }

    func syncDspConfigToEngine() {
        let exclusive = settings.outputMode == .coreAudioExclusive
        audioBridge.configureSrcEnabled(
            settings.dsp.srcEnabled,
            targetSampleRate: settings.dsp.srcTargetSampleRate,
            multiplier: settings.dsp.srcMultiplier,
            filter1xIdx: settings.dsp.srcFilter1xIndex,
            filterNxIdx: settings.dsp.srcFilterNxIndex,
            quality: settings.dsp.srcQuality,
            ditherMode: settings.dsp.srcDitherMode,
            abCompareBypass: settings.dsp.srcAbCompareBypass,
            exclusiveMode: exclusive,
            deviceID: settings.selectedDeviceID
        )
        self.targetOutputSampleRate = audioBridge.targetOutputSampleRate
        self.srcActive = audioBridge.isSrcActive

        guard let dsp = audioBridge.dspEngine else { return }
        var cfg = buildCurrentDspConfig()
        furina_dsp_update_config(dsp, &cfg)

        var curve = [Float](repeating: 0.0, count: 256)
        curve.withUnsafeMutableBufferPointer { ptr in
            furina_dsp_eval_eq_curve(&cfg, ptr.baseAddress, 256)
        }
        self.eqCurveDb = curve

        var opraAdj = [Float](repeating: 0.0, count: 64)
        var opraOrig = [Float](repeating: 0.0, count: 64)
        opraAdj.withUnsafeMutableBufferPointer { adjPtr in
            opraOrig.withUnsafeMutableBufferPointer { origPtr in
                furina_dsp_eval_opra_curve(&cfg, adjPtr.baseAddress, origPtr.baseAddress, 64)
            }
        }
        self.opraCurveAdjustedDb = opraAdj
        self.opraCurveOriginalDb = opraOrig

        var roomCurve = [Float](repeating: 0.0, count: 64)
        roomCurve.withUnsafeMutableBufferPointer { ptr in
            furina_dsp_eval_room_curve(&cfg, ptr.baseAddress, 64)
        }
        self.roomCurveDb = roomCurve

        let activeFilterIdx = Int32(audioBridge.currentSampleRate < 50000 ? settings.dsp.srcFilter1xIndex : settings.dsp.srcFilterNxIndex)
        var srcAna = FurinaSrcAnalysis()
        furina_src_eval_analysis(activeFilterIdx, settings.dsp.srcQuality, Int32(max(8000, audioBridge.currentSampleRate)), &srcAna)
        self.srcCurveDb = withUnsafePointer(to: &srcAna.magDb) { $0.withMemoryRebound(to: Float.self, capacity: 128) { Array(UnsafeBufferPointer(start: $0, count: 128)) } }
        self.srcImpulse = withUnsafePointer(to: &srcAna.impulse) { $0.withMemoryRebound(to: Float.self, capacity: 64) { Array(UnsafeBufferPointer(start: $0, count: 64)) } }
        self.srcPassRippleDb = srcAna.passbandRippleDb
        self.srcStopAttenDb = srcAna.stopbandAttenuationDb
        self.srcGroupDelayMs = srcAna.groupDelayMs
        self.srcAnalyzedTaps = srcAna.analyzedTaps
        self.srcIsMinPhase = srcAna.isMinimumPhase

        var sdmTel = FurinaSdmTelemetry()
        furina_sdm_eval_telemetry(&cfg, &sdmTel)
        self.sdmNtfCurveDb = withUnsafePointer(to: &sdmTel.ntfCurveDb) { $0.withMemoryRebound(to: Float.self, capacity: 96) { Array(UnsafeBufferPointer(start: $0, count: 96)) } }
        self.sdmProfileName = withUnsafePointer(to: &sdmTel.profileName) { $0.withMemoryRebound(to: CChar.self, capacity: 80) { String(cString: $0) } }
        self.sdmRecommendedHeadroomDb = sdmTel.recommendedHeadroomDb
        self.sdmRealtimeBudgetRatio = sdmTel.realtimeBudgetRatio
        self.sdmPoleRadius = sdmTel.poleRadius
        self.sdmNativeRateHz = sdmTel.nativeSampleRateHz
        self.sdmIs512FsBand = sdmTel.isExtended512FsBand
    }

    func importFolders(_ urls: [URL]) {
        let paths = urls.map { LibraryStore.canonicalPath(for: $0.path) }
        for p in paths where !settings.libraryFolders.contains(p) {
            settings.libraryFolders.append(p)
        }
        SettingsStore.shared.save(settings)
        let dedup = settings.deduplicateOnImport
        libraryImportProgress = 0.01
        statusMessage = Loc.t("正在并发扫描曲库目录...", "Scanning library folders...")
        Task {
            let (scanned, summary) = await libraryStore.scanFolders(paths, deduplicate: dedup) { done, total in
                Task { @MainActor in
                    self.libraryImportProgress = total > 0 ? Double(done) / Double(total) : 1.0
                }
            }
            await MainActor.run {
                self.libraryImportProgress = nil
                self.libraryImportSummary = summary
                self.tracks = scanned
                if self.playbackQueue.isEmpty { self.playbackQueue = scanned }
                if self.featuredTrack == nil { self.featuredTrack = scanned.first }
                for t in scanned.prefix(80) { self.preloadArtwork(for: t) }
                self.statusMessage = Loc.t(
                    "扫描完成：新增 \(summary.importedCount) 首 · 更新 \(summary.updatedCount) · 去重跳过 \(summary.duplicateSkippedCount)",
                    "Scan complete: +\(summary.importedCount) added, \(summary.updatedCount) updated, \(summary.duplicateSkippedCount) duplicates skipped"
                )
            }
        }
    }

    func rescanAllWatchedFolders() {
        let folders = settings.libraryFolders
        guard !folders.isEmpty else {
            statusMessage = Loc.t("请先添加至少一个音乐库文件夹", "Add at least one watched folder first")
            return
        }
        let dedup = settings.deduplicateOnImport
        libraryImportProgress = 0.01
        statusMessage = Loc.t("正在全面扫描 \(folders.count) 个曲库目录...", "Rescanning \(folders.count) folders...")
        Task {
            let (scanned, summary) = await libraryStore.scanFolders(folders, deduplicate: dedup) { done, total in
                Task { @MainActor in
                    self.libraryImportProgress = total > 0 ? Double(done) / Double(total) : 1.0
                }
            }
            await MainActor.run {
                self.libraryImportProgress = nil
                self.libraryImportSummary = summary
                self.tracks = scanned
                if self.playbackQueue.isEmpty { self.playbackQueue = scanned }
                if self.featuredTrack == nil { self.featuredTrack = scanned.first }
                for t in scanned.prefix(80) { self.preloadArtwork(for: t) }
                self.statusMessage = Loc.t(
                    "曲库扫描完成：总计 \(scanned.count) 首（新增 \(summary.importedCount) · 跳过重复 \(summary.duplicateSkippedCount)）",
                    "Rescan done: \(scanned.count) tracks (+\(summary.importedCount), skipped \(summary.duplicateSkippedCount) dupes)"
                )
            }
        }
    }

    func removeWatchedFolder(_ path: String) {
        let canon = LibraryStore.canonicalPath(for: path)
        settings.libraryFolders.removeAll { LibraryStore.canonicalPath(for: $0) == canon }
        SettingsStore.shared.save(settings)
        statusMessage = Loc.t("已从扫描列表移除目录：\((path as NSString).lastPathComponent)", "Removed folder: \((path as NSString).lastPathComponent)")
    }

    func importFiles(_ urls: [URL]) {
        let dedup = settings.deduplicateOnImport
        libraryImportProgress = 0.05
        Task {
            let (updated, summary) = await libraryStore.importSingleFiles(urls, deduplicate: dedup) { done, total in
                Task { @MainActor in
                    self.libraryImportProgress = total > 0 ? Double(done) / Double(total) : 1.0
                }
            }
            await MainActor.run {
                self.libraryImportProgress = nil
                self.libraryImportSummary = summary
                self.tracks = updated
                for t in updated.prefix(60) { self.preloadArtwork(for: t) }
                if let firstURL = urls.first {
                    let canon = LibraryStore.canonicalPath(for: firstURL.path)
                    if let match = updated.first(where: { LibraryStore.canonicalPath(for: $0.filePath) == canon }) {
                        self.playTrack(match)
                    }
                }
                if summary.duplicateSkippedCount > 0 {
                    self.statusMessage = Loc.t("导入完成：新增 \(summary.importedCount) 首，已自动剔除 \(summary.duplicateSkippedCount) 首重复歌曲", "Imported \(summary.importedCount), skipped \(summary.duplicateSkippedCount) duplicates")
                }
            }
        }
    }

    func enrichMissingLibraryOnline(includeMetadata: Bool = true, includeArtwork: Bool = true, includeLyrics: Bool = true) {
        guard !onlineEnrichProgress.isRunning else { return }
        let snapshotTracks = tracks.filter { !$0.isStreaming }
        guard !snapshotTracks.isEmpty else {
            statusMessage = Loc.t("当前没有可补全的本地歌曲", "No local tracks to enrich")
            return
        }
        let snapSettings = settings
        onlineEnrichProgress = OnlineEnrichProgress(
            isRunning: true,
            processed: 0,
            total: snapshotTracks.count,
            enrichedArtworkCount: 0,
            enrichedMetadataCount: 0,
            enrichedLyricsCount: 0,
            currentTrackTitle: ""
        )
        statusMessage = Loc.t("正在联网补全封面、元数据与歌词...", "Enriching metadata, covers and lyrics online...")

        Task {
            var artAdded = 0
            var metaAdded = 0
            var lrcAdded = 0

            for (idx, track) in snapshotTracks.enumerated() {
                let needsMeta = includeMetadata && (track.artist == "Unknown Artist" || track.artist == "未知艺术家" || track.artist.isEmpty || track.album == "Unknown Album" || track.album == "未知专辑" || track.album.isEmpty)
                let cachedArt = SettingsStore.shared.hasCachedArtwork(for: track.id) || self.artworkCache[track.id] != nil
                var needsArt = includeArtwork && !cachedArt
                if needsArt && FileManager.default.fileExists(atPath: track.filePath) {
                    if let emb = await AudioMetadataReader.extractArtwork(url: track.fileURL),
                       let img = Self.decodeDownsampledImage(from: emb, maxDimension: 600) {
                        await MainActor.run { self.storeArtworkInCache(img, for: track.id) }
                        needsArt = false
                    }
                }
                let hasLocalLrc = SettingsStore.shared.hasCachedLyrics(for: track.id) || !LyricParser.loadLyrics(for: track.fileURL).isEmpty
                let needsLrc = includeLyrics && !hasLocalLrc

                await MainActor.run {
                    self.onlineEnrichProgress.processed = idx + 1
                    self.onlineEnrichProgress.currentTrackTitle = track.title
                }

                if !(needsMeta || needsArt || needsLrc) {
                    continue
                }

                if let res = await StreamingAccountClient.shared.enrichLocalTrackOnline(
                    title: track.title,
                    artist: track.artist,
                    album: track.album,
                    durationSeconds: track.durationSeconds,
                    needsMetadata: needsMeta,
                    needsArtwork: needsArt,
                    needsLyrics: needsLrc,
                    settings: snapSettings
                ) {
                    if needsMeta, (res.artist != nil || res.album != nil || res.title != nil) {
                        let newTitle = res.title ?? track.title
                        let newArtist = res.artist ?? track.artist
                        let newAlbum = res.album ?? track.album
                        libraryStore.updateTrackMetadata(trackId: track.id, title: newTitle, artist: newArtist, album: newAlbum)
                        metaAdded += 1
                    }
                    if let artData = res.artworkData, let img = Self.decodeDownsampledImage(from: artData, maxDimension: 600) {
                        SettingsStore.shared.saveCachedArtwork(artData, for: track.id)
                        artAdded += 1
                        await MainActor.run {
                            self.storeArtworkInCache(img, for: track.id)
                            if self.currentTrack?.id == track.id { self.currentArtwork = img }
                            if self.featuredTrack?.id == track.id { self.featuredArtwork = img }
                        }
                    }
                    if !res.lyrics.isEmpty {
                        SettingsStore.shared.saveCachedLyrics(res.lyrics, for: track.id)
                        lrcAdded += 1
                        await MainActor.run {
                            if self.currentTrack?.id == track.id && self.currentLyrics.isEmpty {
                                self.currentLyrics = res.lyrics
                                self.activeLyricIndex = LyricParser.activeIndex(in: res.lyrics, at: self.currentTime)
                            }
                        }
                    }
                }

                let curArt = artAdded
                let curMeta = metaAdded
                let curLrc = lrcAdded
                await MainActor.run {
                    self.onlineEnrichProgress.enrichedArtworkCount = curArt
                    self.onlineEnrichProgress.enrichedMetadataCount = curMeta
                    self.onlineEnrichProgress.enrichedLyricsCount = curLrc
                }
            }

            let refreshed = libraryStore.fetchAllTracks()
            let newCacheSize = SettingsStore.shared.calculateCacheSizeBytes()
            let fArt = artAdded, fMeta = metaAdded, fLrc = lrcAdded
            await MainActor.run {
                self.tracks = refreshed
                self.cacheSizeBytes = newCacheSize
                self.onlineEnrichProgress.isRunning = false
                self.onlineEnrichProgress.enrichedArtworkCount = fArt
                self.onlineEnrichProgress.enrichedMetadataCount = fMeta
                self.onlineEnrichProgress.enrichedLyricsCount = fLrc
                self.statusMessage = Loc.t(
                    "在线补全完成：封面 +\(fArt) · 元数据 +\(fMeta) · 歌词 +\(fLrc)",
                    "Enrichment done: +\(fArt) covers, +\(fMeta) metadata, +\(fLrc) lyrics"
                )
            }
        }
    }

    func runIntegrityCheck() {
        guard !isCheckingIntegrity else { return }
        isCheckingIntegrity = true
        statusMessage = Loc.t("正在执行曲库完整性检查...", "Checking library integrity...")
        Task {
            let report = await libraryStore.inspectIntegrity()
            await MainActor.run {
                self.isCheckingIntegrity = false
                self.integrityReport = report
                self.statusMessage = Loc.t(
                    "完整性检查完成：共 \(report.totalTracks) 首 · 正常 \(report.healthyCount) · 失效 \(report.missingFiles.count) · 重复 \(report.duplicateTracks.count)",
                    "Integrity check done: \(report.healthyCount)/\(report.totalTracks) healthy · \(report.missingFiles.count) missing · \(report.duplicateTracks.count) duplicates"
                )
            }
        }
    }

    func cleanIntegrityIssues() {
        guard let report = integrityReport, report.hasCleanableIssues else { return }
        let removeIds = Array(Set(report.missingFiles.map(\.id) + report.duplicateTracks.map(\.id)))
        let updated = libraryStore.removeTracks(ids: removeIds)
        self.tracks = updated
        self.playbackQueue.removeAll { removeIds.contains($0.id) }
        runIntegrityCheck()
        statusMessage = Loc.t("已清理 \(removeIds.count) 条失效或重复曲库记录", "Removed \(removeIds.count) invalid or duplicate entries")
    }

    func rebuildLibrary() {
        let folders = settings.libraryFolders
        let dedup = settings.deduplicateOnImport
        let currentLocal = tracks
        libraryImportProgress = 0.01
        statusMessage = Loc.t("正在重建曲库索引并重新提取元信息...", "Rebuilding library index...")
        Task {
            let (rebuilt, summary) = await libraryStore.rebuildLibrary(
                folderPaths: folders,
                existingTracks: currentLocal,
                deduplicate: dedup
            ) { done, total in
                Task { @MainActor in
                    self.libraryImportProgress = total > 0 ? Double(done) / Double(total) : 1.0
                }
            }
            let checked = await libraryStore.inspectIntegrity()
            await MainActor.run {
                self.libraryImportProgress = nil
                self.libraryImportSummary = summary
                self.integrityReport = checked
                self.tracks = rebuilt
                self.playbackQueue = rebuilt
                if let cid = self.currentTrack?.id, let match = rebuilt.first(where: { $0.id == cid }) {
                    self.currentTrack = match
                }
                self.featuredTrack = rebuilt.first
                for t in rebuilt.prefix(80) { self.preloadArtwork(for: t) }
                self.refreshStatsAndHistory()
                self.statusMessage = Loc.t("曲库重建完成：共索引 \(rebuilt.count) 首，剔除重复 \(summary.duplicateSkippedCount) 首", "Library rebuilt: \(rebuilt.count) tracks (\(summary.duplicateSkippedCount) duplicates skipped)")
            }
        }
    }

    func clearLibraryCaches() {
        let freed = SettingsStore.shared.clearCachesOnly()
        artworkCache.removeAll()
        artworkLruOrder.removeAll()
        inFlightArtworkIds.removeAll()
        if let cur = currentTrack {
            currentArtwork = nil
            preloadArtwork(for: cur)
        }
        if let feat = featuredTrack {
            featuredArtwork = nil
            preloadArtwork(for: feat)
        }
        cacheSizeBytes = SettingsStore.shared.calculateCacheSizeBytes()
        integrityReport = nil
        let mb = Double(freed) / (1024.0 * 1024.0)
        statusMessage = String(format: Loc.t("已清除曲库缓存，释放 %.2f MB 磁盘空间", "Cleared caches, freed %.2f MB"), mb)
    }

    func resetApplicationToInitialState() {
        audioBridge.stop()
        clearStreamingEndObserver()
        streamingPlayer?.pause()
        streamingPlayer = nil
        playingStreamingTrack = false
        cancelSleepTimer(silent: true)

        _ = SettingsStore.shared.clearCachesOnly()
        libraryStore.wipeAllDatabaseData()
        SettingsStore.shared.resetSettingsFile()

        let fresh = AppSettingsModel()
        settings = fresh
        Loc.language = fresh.language

        tracks = []
        playbackQueue = []
        playHistory = []
        weeklyEcho = WeeklyEchoStats()
        userPlaylists = []
        onlineLyricCandidates = []
        artworkCache.removeAll()
        artworkLruOrder.removeAll()
        inFlightArtworkIds.removeAll()
        attemptedStreamingLyricsTrackIds.removeAll()
        inFlightLyricsTaskTrackIds.removeAll()
        currentTrack = nil
        currentArtwork = nil
        featuredTrack = nil
        featuredArtwork = nil
        currentLyrics = []
        activeLyricIndex = nil
        isPlaying = false
        currentTime = 0
        duration = 0
        searchQuery = ""
        albumSearchQuery = ""
        libraryImportSummary = nil
        integrityReport = nil
        matchedLyricSourceLabel = ""
        cacheSizeBytes = SettingsStore.shared.calculateCacheSizeBytes()

        audioBridge.volume = fresh.volume
        audioBridge.playbackRate = fresh.playbackRate
        audioBridge.pitchSemitones = fresh.pitchSemitones
        audioBridge.crossfadeEnabled = fresh.crossfadeEnabled
        syncDspConfigToEngine()
        applyAppearanceMode(fresh.appearanceMode, persist: false)
        saveDesktopLyricsSettings()
        updateProcessProtection()
        updateNowPlayingPlaybackInfo()
        statusMessage = Loc.t("软件已全部重置为初始状态", "Application reset to factory defaults")
    }

    func refreshAllUserPlaylists() async {
        var collected: [StreamingPlaylistSummary] = []
        if !settings.neteaseCookie.isEmpty {
            var uid = settings.neteaseUid
            if uid.isEmpty, let prof = await StreamingAccountClient.shared.fetchNeteaseProfile(cookie: settings.neteaseCookie) {
                uid = prof.uid
                await MainActor.run {
                    self.settings.neteaseUid = prof.uid
                    self.settings.neteaseNickname = prof.nickname
                    SettingsStore.shared.save(self.settings)
                }
            }
            if !uid.isEmpty {
                let pls = await StreamingAccountClient.shared.fetchNeteaseUserPlaylists(uid: uid, cookie: settings.neteaseCookie)
                collected.append(contentsOf: pls)
            }
        }
        if !settings.qqCookie.isEmpty {
            let qqPls = await StreamingAccountClient.shared.fetchQqUserPlaylists(cookie: settings.qqCookie)
            collected.append(contentsOf: qqPls)
        }
        if !settings.bilibiliCookie.isEmpty && !settings.bilibiliUid.isEmpty {
            let biliPls = await StreamingAccountClient.shared.fetchBilibiliUserFolders(uid: settings.bilibiliUid, cookie: settings.bilibiliCookie)
            collected.append(contentsOf: biliPls)
        }
        let finalCollected = collected
        await MainActor.run {
            self.userPlaylists = finalCollected
        }
    }

    func saveNeteaseCredential(cookie: String) async {
        let trimmed = cookie.trimmingCharacters(in: .whitespacesAndNewlines)
        await MainActor.run {
            self.settings.neteaseCookie = trimmed
            if trimmed.isEmpty {
                self.settings.neteaseUid = ""
                self.settings.neteaseNickname = ""
            }
            SettingsStore.shared.save(self.settings)
        }
        if !trimmed.isEmpty {
            if let prof = await StreamingAccountClient.shared.fetchNeteaseProfile(cookie: trimmed) {
                await MainActor.run {
                    self.settings.neteaseUid = prof.uid
                    self.settings.neteaseNickname = prof.nickname
                    SettingsStore.shared.save(self.settings)
                    self.statusMessage = Loc.t("网易云已登录：\(prof.nickname)", "NetEase signed in: \(prof.nickname)")
                }
            }
        }
        await refreshAllUserPlaylists()
    }

    func ensureLyricsLoadedIfNeeded(for track: TrackItem, force: Bool = false) {
        if currentTrack?.id == track.id && !currentLyrics.isEmpty && !force { return }
        if !track.isStreaming {
            var loaded = LyricParser.loadLyrics(for: track.fileURL)
            if loaded.isEmpty, let cached = SettingsStore.shared.loadCachedLyrics(for: track.id) {
                loaded = cached
            }
            if currentTrack?.id == track.id || (currentTrack == nil && featuredTrack?.id == track.id) {
                if !(currentLyrics.isEmpty && loaded.isEmpty) {
                    currentLyrics = loaded
                    activeLyricIndex = LyricParser.activeIndex(in: loaded, at: currentTime)
                }
            }
            return
        }
        if force {
            attemptedStreamingLyricsTrackIds.remove(track.id)
        }
        if attemptedStreamingLyricsTrackIds.contains(track.id) || inFlightLyricsTaskTrackIds.contains(track.id) {
            return
        }
        inFlightLyricsTaskTrackIds.insert(track.id)
        let snapSettings = settings
        Task { [weak self] in
            let (lyrics, resolvedCover) = await StreamingAccountClient.shared.fetchStreamingLyricsAndCover(for: track, settings: snapSettings)
            await MainActor.run { [weak self] in
                guard let self = self else { return }
                self.inFlightLyricsTaskTrackIds.remove(track.id)
                self.attemptedStreamingLyricsTrackIds.insert(track.id)
                if self.currentTrack?.id == track.id || (self.currentTrack == nil && self.featuredTrack?.id == track.id) {
                    if !(self.currentLyrics.isEmpty && lyrics.isEmpty) {
                        self.currentLyrics = lyrics
                        self.activeLyricIndex = LyricParser.activeIndex(in: lyrics, at: self.currentTime)
                    }
                }
                if let cov = resolvedCover, !cov.isEmpty, self.artworkCache[track.id] == nil {
                    var patched = track
                    patched.artworkURLString = cov
                    self.preloadArtwork(for: patched)
                }
            }
        }
    }

    func saveQqCredential(cookie: String) async {
        let trimmed = cookie.trimmingCharacters(in: .whitespacesAndNewlines)
        let uin = StreamingAccountClient.extractQqUin(from: trimmed)
        await MainActor.run {
            self.settings.qqCookie = trimmed
            self.settings.qqUin = uin
            self.settings.qqNickname = uin.isEmpty ? "" : Loc.t("QQ 用户 \(uin)", "QQ User \(uin)")
            SettingsStore.shared.save(self.settings)
            if !trimmed.isEmpty {
                self.statusMessage = Loc.t("QQ 音乐凭据已保存 (\(uin))", "QQ Music saved (\(uin))")
            }
        }
        await refreshAllUserPlaylists()
    }

    func saveBilibiliCredential(cookie: String, uid: String? = nil) async {
        let trimmed = cookie.trimmingCharacters(in: .whitespacesAndNewlines)
        var resolvedUid = uid ?? ""
        if resolvedUid.isEmpty {
            for part in trimmed.components(separatedBy: ";") {
                let p = part.trimmingCharacters(in: .whitespaces)
                if p.hasPrefix("DedeUserID=") {
                    resolvedUid = String(p.dropFirst("DedeUserID=".count))
                }
            }
        }
        let finalUid = resolvedUid
        await MainActor.run {
            self.settings.bilibiliCookie = trimmed
            self.settings.bilibiliUid = finalUid
            self.settings.bilibiliNickname = finalUid.isEmpty ? "" : Loc.t("B 站 UID \(finalUid)", "Bilibili UID \(finalUid)")
            SettingsStore.shared.save(self.settings)
        }
        await refreshAllUserPlaylists()
    }

    func importStreamingPlaylistToQueue(_ playlistTracks: [TrackItem], replaceQueue: Bool, playFirst: Bool) {
        guard !playlistTracks.isEmpty else { return }
        if replaceQueue {
            playbackQueue = playlistTracks
        } else {
            for t in playlistTracks where !playbackQueue.contains(where: { $0.id == t.id }) {
                playbackQueue.append(t)
            }
        }
        for t in playlistTracks.prefix(12) {
            preloadArtwork(for: t)
        }
        statusMessage = Loc.t("已将 \(playlistTracks.count) 首流媒体歌曲导入播放队列", "Imported \(playlistTracks.count) tracks to queue")
        if playFirst, let first = playlistTracks.first {
            playTrack(first)
        }
    }

    private func clearStreamingEndObserver() {
        if let obs = streamingEndObserver {
            NotificationCenter.default.removeObserver(obs)
            streamingEndObserver = nil
        }
    }

    func playTrack(_ track: TrackItem) {
        streamingPlayGeneration &+= 1
        let playGen = streamingPlayGeneration
        clearStreamingEndObserver()

        if track.isStreaming {
            audioBridge.stop()
            streamingPlayer?.pause()
            streamingPlayer = nil
            playingStreamingTrack = true
            isBufferingStream = true
            currentTrack = track
            featuredTrack = track
            currentArtwork = artworkCache[track.id]
            featuredArtwork = artworkCache[track.id]
            if !currentLyrics.isEmpty {
                currentLyrics = []
            }
            activeLyricIndex = nil
            preloadArtwork(for: track)
            if !self.playbackQueue.contains(where: { $0.id == track.id }) {
                self.playbackQueue.append(track)
            }
            statusMessage = Loc.t("正在缓冲在线音频：\(track.title)", "Buffering stream: \(track.title)")

            inFlightLyricsTaskTrackIds.insert(track.id)
            let snapSettings = self.settings
            let snapQuality = self.selectedStreamingQuality
            Task {
                // 1. Fetch lyrics & fallback cover URL concurrently
                async let metaTask = StreamingAccountClient.shared.fetchStreamingLyricsAndCover(for: track, settings: snapSettings)
                async let urlTask = StreamingAccountClient.shared.resolvePlayURL(for: track, level: snapQuality, settings: snapSettings)

                let (lyrics, resolvedCover) = await metaTask
                await MainActor.run {
                    self.inFlightLyricsTaskTrackIds.remove(track.id)
                    self.attemptedStreamingLyricsTrackIds.insert(track.id)
                    guard self.streamingPlayGeneration == playGen else { return }
                    if !(self.currentLyrics.isEmpty && lyrics.isEmpty) {
                        self.currentLyrics = lyrics
                        self.activeLyricIndex = LyricParser.activeIndex(in: lyrics, at: self.currentTime)
                    }
                    if let cov = resolvedCover, !cov.isEmpty, self.artworkCache[track.id] == nil {
                        var patched = track
                        patched.artworkURLString = cov
                        self.preloadArtwork(for: patched)
                    }
                }

                guard let finalStr = await urlTask, let remoteURL = URL(string: finalStr) else {
                    await MainActor.run {
                        guard self.streamingPlayGeneration == playGen else { return }
                        self.isBufferingStream = false
                        self.isPlaying = false
                        self.statusMessage = Loc.t("无法解析在线播放地址：\(track.title)", "Unable to resolve stream URL: \(track.title)")
                    }
                    return
                }

                // 2. Download to local stream cache so Full CoreAudio AUHAL + C++20 DSP + SRC + SDM + Insight apply
                let cachedLocalURL = await StreamingAccountClient.shared.downloadStreamingAudioToCache(
                    urlStr: finalStr, track: track, settings: snapSettings
                )

                let startedCachedEngine: Bool = await MainActor.run {
                    guard self.streamingPlayGeneration == playGen else { return true }
                    let exclusive = (self.settings.outputMode == .coreAudioExclusive)
                    if let localURL = cachedLocalURL,
                       (try? self.audioBridge.openFile(at: localURL, exclusiveMode: exclusive, deviceID: self.settings.selectedDeviceID)) != nil,
                       self.audioBridge.play() {
                        self.streamingPlayer?.pause()
                        self.streamingPlayer = nil
                        self.playingStreamingTrack = false
                        self.isBufferingStream = false
                        self.activeLocalAudioURL = localURL
                        self.isPlaying = true
                        self.currentTime = 0
                        self.duration = self.audioBridge.durationSeconds > 0 ? self.audioBridge.durationSeconds : (track.durationSeconds > 0 ? track.durationSeconds : 180.0)
                        self.activeSampleRate = self.audioBridge.currentSampleRate
                        self.syncDspConfigToEngine()
                        self.audioBridge.setKeepAwake(self.settings.keepAwakeDuringPlayback)
                        self.statusMessage = "\(track.title) - \(track.artist)"
                        self.libraryStore.recordPlayback(track: track)
                        self.refreshStatsAndHistory()
                        self.updateNowPlayingPlaybackInfo()
                        return true
                    }
                    return false
                }
                if startedCachedEngine {
                    return
                }

                // 3. Fallback (only if cached local playback could not start): AVPlayer + MTAudioProcessingTap -> FurinaDspEngine
                var headers: [String: String] = [
                    "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
                ]
                switch track.providerName {
                case "netease":
                    headers["Referer"] = "https://music.163.com/"
                    if !snapSettings.neteaseCookie.isEmpty { headers["Cookie"] = snapSettings.neteaseCookie }
                case "qqmusic":
                    headers["Referer"] = "https://y.qq.com/"
                    if !snapSettings.qqCookie.isEmpty { headers["Cookie"] = snapSettings.qqCookie }
                case "bilibili":
                    headers["Referer"] = "https://www.bilibili.com/"
                    headers["Origin"] = "https://www.bilibili.com"
                    if !snapSettings.bilibiliCookie.isEmpty { headers["Cookie"] = snapSettings.bilibiliCookie }
                default: break
                }
                let asset = AVURLAsset(url: remoteURL, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
                _ = try? await asset.load(.tracks)
                let mix = self.audioBridge.createDspAudioMix(for: asset)

                await MainActor.run {
                    guard self.streamingPlayGeneration == playGen else { return }
                    self.audioBridge.stop()
                    self.clearStreamingEndObserver()
                    self.streamingPlayer?.pause()
                    let item = AVPlayerItem(asset: asset)
                    if let mix = mix {
                        item.audioMix = mix
                    }
                    self.streamingEndObserver = NotificationCenter.default.addObserver(
                        forName: .AVPlayerItemDidPlayToEndTime,
                        object: item,
                        queue: .main
                    ) { [weak self] _ in
                        guard let vm = self else { return }
                        if vm.streamingPlayGeneration == playGen {
                            vm.handlePlaybackEnded()
                        }
                    }
                    let player = AVPlayer(playerItem: item)
                    player.volume = self.settings.volume
                    player.rate = self.settings.playbackRate
                    player.play()
                    self.streamingPlayer = player
                    self.playingStreamingTrack = true
                    self.isBufferingStream = false
                    self.activeLocalAudioURL = nil
                    self.isPlaying = true
                    self.currentTime = 0
                    self.duration = track.durationSeconds > 0 ? track.durationSeconds : 180.0
                    self.activeSampleRate = max(44100.0, self.audioBridge.currentSampleRate)
                    self.syncDspConfigToEngine()
                    self.statusMessage = "\(track.title) - \(track.artist)"
                    self.updateNowPlayingPlaybackInfo()
                }
            }
            return
        }

        isBufferingStream = false
        streamingPlayer?.pause()
        streamingPlayer = nil
        playingStreamingTrack = false
        activeLocalAudioURL = track.fileURL

        let exclusive = (settings.outputMode == .coreAudioExclusive)
        do {
            try audioBridge.openFile(at: track.fileURL, exclusiveMode: exclusive, deviceID: settings.selectedDeviceID)
            if audioBridge.play() {
                currentTrack = track
                featuredTrack = track
                currentArtwork = artworkCache[track.id]
                featuredArtwork = artworkCache[track.id]
                isPlaying = true
                duration = audioBridge.durationSeconds
                currentTime = 0
                activeSampleRate = audioBridge.currentSampleRate
                syncDspConfigToEngine()
                audioBridge.setKeepAwake(settings.keepAwakeDuringPlayback)
                statusMessage = "\(track.title) - \(track.artist)"
                var loadedLyrics = LyricParser.loadLyrics(for: track.fileURL)
                if loadedLyrics.isEmpty, let cachedLrc = SettingsStore.shared.loadCachedLyrics(for: track.id) {
                    loadedLyrics = cachedLrc
                    self.matchedLyricSourceLabel = Loc.t("已缓存网络歌词", "Cached Online Lyrics")
                } else {
                    self.matchedLyricSourceLabel = loadedLyrics.isEmpty ? "" : Loc.t("本地内置/LRC", "Local / LRC")
                }
                self.currentLyrics = loadedLyrics
                self.activeLyricIndex = LyricParser.activeIndex(in: self.currentLyrics, at: 0)
                if self.currentLyrics.isEmpty && self.settings.desktopLyrics.autoOnlineMatchEnabled {
                    self.searchOnlineLyrics()
                }
                self.updateProcessProtection()
                if !self.playbackQueue.contains(track) {
                    self.playbackQueue.append(track)
                }
                libraryStore.recordPlayback(track: track)
                self.tracks = libraryStore.fetchAllTracks()
                if let updated = self.tracks.first(where: { $0.id == track.id }) {
                    self.currentTrack = updated
                    self.featuredTrack = updated
                }
                refreshStatsAndHistory()
                updateArtworkAndNowPlaying(for: track)
            }
        } catch {
            statusMessage = Loc.t("播放失败: \(error.localizedDescription)", "Playback error: \(error.localizedDescription)")
        }
    }

    func togglePlayPause() {
        // If user hits play/pause while an online track is still buffering, cancel pending stream launch or resume it cleanly
        if isBufferingStream {
            streamingPlayGeneration &+= 1
            isBufferingStream = false
            isPlaying = false
            streamingPlayer?.pause()
            streamingPlayer = nil
            audioBridge.stop()
            updateProcessProtection()
            updateNowPlayingPlaybackInfo()
            statusMessage = Loc.t("已暂停流媒体缓冲", "Paused stream buffering")
            return
        }

        if playingStreamingTrack, let sp = streamingPlayer {
            audioBridge.pause()
            if isPlaying {
                sp.pause()
                isPlaying = false
            } else {
                sp.play()
                sp.rate = settings.playbackRate
                isPlaying = true
            }
            updateProcessProtection()
            updateNowPlayingPlaybackInfo()
            return
        }
        streamingPlayer?.pause()
        if isPlaying {
            if settings.crossfadeEnabled {
                isPlaying = false
                audioBridge.pause { [weak self] in
                    self?.audioBridge.setKeepAwake(false)
                    self?.updateProcessProtection()
                    self?.updateNowPlayingPlaybackInfo()
                }
                return
            } else {
                audioBridge.pause()
                isPlaying = false
                audioBridge.setKeepAwake(false)
            }
        } else {
            if let cur = currentTrack, cur.isStreaming, activeLocalAudioURL == nil {
                playTrack(cur)
                return
            }
            if currentTrack == nil, let first = filteredTracks.first {
                playTrack(first)
                return
            }
            if audioBridge.play() {
                isPlaying = true
                audioBridge.setKeepAwake(settings.keepAwakeDuringPlayback)
            }
        }
        updateProcessProtection()
        updateNowPlayingPlaybackInfo()
    }

    func handlePlaybackEnded() {
        if stopAfterCurrentTrack {
            stopAfterCurrentTrack = false
            streamingPlayer?.pause()
            audioBridge.pause()
            isPlaying = false
            updateProcessProtection()
            updateNowPlayingPlaybackInfo()
            statusMessage = Loc.t("本曲播放完毕，已按定时设置暂停", "Paused after current track")
            return
        }
        let list = playbackQueue.isEmpty ? filteredTracks : playbackQueue
        switch playbackMode {
        case .singleLoop:
            if let cur = currentTrack {
                playTrack(cur)
            }
        case .sequential:
            guard !list.isEmpty else { isPlaying = false; return }
            if let cur = currentTrack, let idx = list.firstIndex(where: { $0.id == cur.id }) {
                if idx + 1 < list.count {
                    playTrack(list[idx + 1])
                } else {
                    streamingPlayer?.pause()
                    audioBridge.pause()
                    isPlaying = false
                    updateNowPlayingPlaybackInfo()
                }
            } else if let first = list.first {
                playTrack(first)
            }
        case .listLoop, .shuffle:
            playNext()
        }
    }

    func playNext() {
        let list = playbackQueue.isEmpty ? filteredTracks : playbackQueue
        guard !list.isEmpty else { return }
        if playbackMode == .shuffle, list.count > 1 {
            let candidates = list.filter { $0.id != currentTrack?.id }
            if let pick = candidates.randomElement() {
                playTrack(pick)
                return
            }
        }
        if let cur = currentTrack, let idx = list.firstIndex(where: { $0.id == cur.id }) {
            let nextIdx = (idx + 1) % list.count
            playTrack(list[nextIdx])
        } else if let first = list.first {
            playTrack(first)
        }
    }

    func playPrevious() {
        let list = playbackQueue.isEmpty ? filteredTracks : playbackQueue
        guard !list.isEmpty else { return }
        if let cur = currentTrack, let idx = list.firstIndex(where: { $0.id == cur.id }) {
            let prevIdx = (idx - 1 + list.count) % list.count
            playTrack(list[prevIdx])
        } else if let first = list.first {
            playTrack(first)
        }
    }

    func beginSeek() {
        isSeeking = true
    }

    func commitSeek(to seconds: Double) {
        isSeeking = false
        currentTime = seconds
        if playingStreamingTrack, let sp = streamingPlayer {
            sp.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        } else {
            audioBridge.seek(toSeconds: seconds)
        }
        updateProcessProtection()
        updateNowPlayingPlaybackInfo()
    }

    func setVolume(_ value: Float) {
        guard !settings.volumeLocked else {
            statusMessage = Loc.t("音量已锁定，请在控制栏解锁后再调节", "Volume is locked. Unlock in the control bar to adjust.")
            return
        }
        settings.volume = value
        audioBridge.volume = value
        streamingPlayer?.volume = value
        SettingsStore.shared.save(settings)
    }

    private func updateArtworkAndNowPlaying(for track: TrackItem) {
        Task {
            let artData = await libraryStore.loadArtwork(for: track.filePath)
            await MainActor.run {
                if let artData = artData, let img = Self.decodeDownsampledImage(from: artData, maxDimension: 600) {
                    self.currentArtwork = img
                    self.featuredArtwork = img
                    self.storeArtworkInCache(img, for: track.id)
                } else {
                    self.currentArtwork = nil
                }
                self.updateNowPlayingPlaybackInfo()
            }
        }
    }

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.togglePlayPause() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.togglePlayPause() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.playNext() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.playPrevious() }
            return .success
        }
    }

    private func updateNowPlayingPlaybackInfo() {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: currentTrack?.title ?? "FurinaPlayer",
            MPMediaItemPropertyArtist: currentTrack?.artist ?? "Ready",
            MPMediaItemPropertyAlbumTitle: currentTrack?.album ?? "",
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let img = currentArtwork {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func startMeterTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }

            let newPlaying: Bool
            if self.playingStreamingTrack, let sp = self.streamingPlayer {
                newPlaying = sp.rate > 0.01
                if self.isPlaying != newPlaying {
                    self.isPlaying = newPlaying
                }
                if newPlaying && !self.isSeeking {
                    let cur = sp.currentTime().seconds
                    if cur.isFinite && cur >= 0 {
                        let threshold = (self.selectedTab == .nowPlaying || self.settings.desktopLyrics.enabled) ? 0.05 : 0.25
                        if abs(self.currentTime - cur) >= threshold {
                            self.currentTime = cur
                        }
                    }
                    if let d = sp.currentItem?.duration.seconds, d.isFinite && d > 0, abs(self.duration - d) >= 0.1 {
                        self.duration = d
                    }
                    let nextIdx = LyricParser.activeIndex(in: self.currentLyrics, at: self.currentTime)
                    if self.activeLyricIndex != nextIdx {
                        self.activeLyricIndex = nextIdx
                    }
                    if self.duration > 1.0 && self.currentTime >= self.duration - 0.35 {
                        self.handlePlaybackEnded()
                    }
                }
            } else {
                newPlaying = self.audioBridge.isPlaying
                if self.isPlaying != newPlaying {
                    self.isPlaying = newPlaying
                }
                if newPlaying && !self.isSeeking {
                    let cur = self.audioBridge.currentTimeSeconds
                    let threshold = (self.selectedTab == .nowPlaying || self.settings.desktopLyrics.enabled) ? 0.05 : 0.25
                    if abs(self.currentTime - cur) >= threshold {
                        self.currentTime = cur
                    }
                    let dur = self.audioBridge.durationSeconds
                    if abs(self.duration - dur) >= 0.1 {
                        self.duration = dur
                    }
                    let nextIdx = LyricParser.activeIndex(in: self.currentLyrics, at: self.currentTime)
                    if self.activeLyricIndex != nextIdx {
                        self.activeLyricIndex = nextIdx
                    }
                }
            }

            // Skip DSP telemetry polling & SwiftUI updates entirely when paused/idle in background
            guard newPlaying else { return }

            let needsSwiftUiMeters = (self.selectedTab == .dsp) ||
                (self.selectedTab == .nowPlaying && self.nowPlayingLayout == .auditionDaw)
            guard needsSwiftUiMeters, let dsp = self.audioBridge.dspEngine else { return }

            var snap = FurinaInsightSnapshot()
            furina_dsp_get_insight_snapshot(dsp, &snap)

            if self.dspActive != snap.dspActive {
                self.dspActive = snap.dspActive
            }
            let srcAct = self.audioBridge.isSrcActive
            if self.srcActive != srcAct {
                self.srcActive = srcAct
            }
            let targetSr = self.audioBridge.targetOutputSampleRate
            if abs(self.targetOutputSampleRate - targetSr) > 1.0 {
                self.targetOutputSampleRate = targetSr
            }

            let t = self.telemetry
            t.peakLeftDb = snap.peakLeftDb
            t.peakRightDb = snap.peakRightDb
            t.rmsLeftDb = snap.rmsLeftDb
            t.rmsRightDb = snap.rmsRightDb
            t.truePeakDb = snap.truePeakDb
            t.stereoBalance = snap.stereoBalance
            t.momentaryLufs = snap.momentaryLufs
            t.phaseCorrelation = snap.phaseCorrelation
            t.clippingRisk = snap.clippingRisk
            t.limiterProtecting = snap.limiterProtecting
            t.sdmStabilityRecoveries = snap.sdmStabilityRecoveries
            t.sdmPeakFeedbackState = snap.sdmPeakFeedbackState
            t.spectrumBins = withUnsafePointer(to: &snap.spectrumBins) { ptr in
                ptr.withMemoryRebound(to: Float.self, capacity: 64) { Array(UnsafeBufferPointer(start: $0, count: 64)) }
            }
            t.scopeLeft = withUnsafePointer(to: &snap.scopeLeft) { ptr in
                ptr.withMemoryRebound(to: Float.self, capacity: 256) { Array(UnsafeBufferPointer(start: $0, count: 256)) }
            }
            t.scopeRight = withUnsafePointer(to: &snap.scopeRight) { ptr in
                ptr.withMemoryRebound(to: Float.self, capacity: 256) { Array(UnsafeBufferPointer(start: $0, count: 256)) }
            }
            t.vectorPoints = withUnsafePointer(to: &snap.vectorPoints) { ptr in
                ptr.withMemoryRebound(to: Float.self, capacity: 128) { Array(UnsafeBufferPointer(start: $0, count: 128)) }
            }
        }
    }
}
