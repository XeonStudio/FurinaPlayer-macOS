import Foundation
import Combine
import AppKit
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

final class PlayerViewModel: ObservableObject {
    @Published var selectedTab: AppTab = .home
    @Published var nowPlayingLayout: NowPlayingLayoutMode = .liquidGlass
    @Published var selectedDspSection: String = "eq"

    @Published var tracks: [TrackItem] = []
    @Published var searchQuery: String = ""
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
    @Published var isShuffleEnabled: Bool = false
    @Published var isRepeatEnabled: Bool = false

    @Published var isPlaying: Bool = false
    @Published var currentTime: Double = 0.0
    @Published var duration: Double = 0.0
    @Published var activeSampleRate: Double = 48000.0
    @Published var statusMessage: String = ""

    @Published var devices: [AudioDeviceItem] = []
    @Published var settings: AppSettingsModel
    @Published var opraProfiles: [OpraProfileItem] = []
    @Published var srcProfiles: [SrcProfileItem] = []

    // Real-time Insight metrics updated on timer while playing
    @Published var peakLeftDb: Float = -60.0
    @Published var peakRightDb: Float = -60.0
    @Published var rmsLeftDb: Float = -60.0
    @Published var rmsRightDb: Float = -60.0
    @Published var truePeakDb: Float = -60.0
    @Published var stereoBalance: Float = 0.0
    @Published var momentaryLufs: Float = -60.0
    @Published var phaseCorrelation: Float = 1.0
    @Published var dspActive: Bool = false
    @Published var clippingRisk: Bool = false
    @Published var limiterProtecting: Bool = false
    @Published var eqCurveDb: [Float] = [Float](repeating: 0.0, count: 64)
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
    @Published var sdmProfileName: String = "ECHO SDM NTF7 Adaptive"
    @Published var sdmRecommendedHeadroomDb: Float = 3.5
    @Published var sdmRealtimeBudgetRatio: Float = 0.25
    @Published var sdmPoleRadius: Float = 0.87
    @Published var sdmNativeRateHz: Float = 5644800.0
    @Published var sdmIs512FsBand: Bool = false
    @Published var sdmStabilityRecoveries: Int32 = 0
    @Published var sdmPeakFeedbackState: Float = 0.0
    @Published var roomIrLoaded: Bool = false
    @Published var roomIrTaps: Int32 = 0

    @Published var spectrumBins: [Float] = [Float](repeating: 0.0, count: 64)
    @Published var scopeLeft: [Float] = [Float](repeating: 0.0, count: 256)
    @Published var scopeRight: [Float] = [Float](repeating: 0.0, count: 256)
    @Published var vectorPoints: [Float] = [Float](repeating: 0.0, count: 128)
    @Published var petWindowVisible: Bool = false
    @Published var snapshotOpraVendorId: String? = nil
    weak var activeNowPlayingWebView: WKWebView?

    let pluginHost = PluginHostManager()
    let audioBridge = FurinaAudioEngineBridge()
    let opraCatalog = OpraCatalogService()
    private let libraryStore = LibraryStore()
    private var streamingPlayer: AVPlayer?
    private var playingStreamingTrack = false
    private var timer: Timer?
    private var isSeeking = false

    init() {
        var loaded = SettingsStore.shared.load()
        // Prioritize Liquid Glass by default on macOS versions supporting NSVisualEffectView
        if !FileManager.default.fileExists(atPath: SettingsStore.shared.settingsFileURL.path) {
            loaded.preferLiquidGlass = LiquidGlassSupport.isSupported
        }
        self.settings = loaded
        Loc.language = loaded.language

        self.tracks = libraryStore.fetchAllTracks()
        self.playbackQueue = self.tracks
        self.featuredTrack = self.tracks.first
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
        Task { await refreshAllUserPlaylists() }

        audioBridge.onPlaybackEnded = { [weak self] in
            self?.playNext()
        }

        setupRemoteCommands()
        startMeterTimer()
    }

    deinit {
        timer?.invalidate()
        audioBridge.setKeepAwake(false)
    }

    var filteredTracks: [TrackItem] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return tracks }
        return tracks.filter {
            $0.title.lowercased().contains(q) ||
            $0.artist.lowercased().contains(q) ||
            $0.album.lowercased().contains(q)
        }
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

    func preloadArtwork(for track: TrackItem) {
        if artworkCache[track.id] != nil { return }
        if track.isStreaming, let artStr = track.artworkURLString, let url = URL(string: artStr) {
            Task {
                if let (data, _) = try? await URLSession.shared.data(from: url),
                   let img = NSImage(data: data) {
                    await MainActor.run {
                        self.artworkCache[track.id] = img
                        if self.currentTrack?.id == track.id { self.currentArtwork = img }
                    }
                }
            }
            return
        }
        Task {
            if let data = await libraryStore.loadArtwork(for: track.filePath),
               let img = NSImage(data: data) {
                await MainActor.run {
                    self.artworkCache[track.id] = img
                    if self.featuredTrack?.id == track.id {
                        self.featuredArtwork = img
                    }
                    if self.currentTrack?.id == track.id {
                        self.currentArtwork = img
                    }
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

    func shuffleAllAndPlay() {
        guard !tracks.isEmpty else { return }
        isShuffleEnabled = true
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
            statusMessage = Loc.t("已载入房间脉冲响应：\(url.lastPathComponent) (\(taps) taps)", "Loaded Room IR: \(url.lastPathComponent)")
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
                settings.dsp.eqEnabled = true
                settings.dsp.preampDb = preamp
                settings.dsp.eqBands = bands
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
        let pBands = Array(settings.dsp.parametricBands.prefix(16))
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
        cfg.reverbEnabled = settings.dsp.reverbEnabled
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

        var curve = [Float](repeating: 0.0, count: 64)
        curve.withUnsafeMutableBufferPointer { ptr in
            furina_dsp_eval_eq_curve(&cfg, ptr.baseAddress, 64)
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
        let paths = urls.map { $0.path }
        for p in paths where !settings.libraryFolders.contains(p) {
            settings.libraryFolders.append(p)
        }
        SettingsStore.shared.save(settings)
        statusMessage = Loc.t("正在扫描曲库目录...", "Scanning library folders...")
        Task {
            let scanned = await libraryStore.scanFolders(paths)
            await MainActor.run {
                self.tracks = scanned
                if self.playbackQueue.isEmpty { self.playbackQueue = scanned }
                if self.featuredTrack == nil { self.featuredTrack = scanned.first }
                for t in scanned { self.preloadArtwork(for: t) }
                self.statusMessage = Loc.t("扫描完成，共 \(scanned.count) 首曲目", "Scan complete: \(scanned.count) tracks")
            }
        }
    }

    func importFiles(_ urls: [URL]) {
        Task {
            let updated = await libraryStore.importSingleFiles(urls)
            await MainActor.run {
                self.tracks = updated
                for t in updated { self.preloadArtwork(for: t) }
                if let firstURL = urls.first,
                   let match = updated.first(where: { $0.filePath == firstURL.path }) {
                    self.playTrack(match)
                }
            }
        }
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

    func saveQqCredential(cookie: String) async {
        let trimmed = cookie.trimmingCharacters(in: .whitespacesAndNewlines)
        let uin = StreamingAccountClient.extractQqUin(from: trimmed)
        await MainActor.run {
            self.settings.qqCookie = trimmed
            self.settings.qqUin = uin
            self.settings.qqNickname = uin.isEmpty ? "" : "QQ 用户 \(uin)"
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
            self.settings.bilibiliNickname = finalUid.isEmpty ? "" : "B 站 UID \(finalUid)"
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
        for t in playlistTracks {
            preloadArtwork(for: t)
        }
        statusMessage = Loc.t("已将 \(playlistTracks.count) 首流媒体歌曲导入播放队列", "Imported \(playlistTracks.count) tracks to queue")
        if playFirst, let first = playlistTracks.first {
            playTrack(first)
        }
    }

    func playTrack(_ track: TrackItem) {
        if track.isStreaming {
            audioBridge.stop()
            streamingPlayer?.pause()
            playingStreamingTrack = true
            currentTrack = track
            featuredTrack = track
            preloadArtwork(for: track)
            if !self.playbackQueue.contains(where: { $0.id == track.id }) {
                self.playbackQueue.append(track)
            }
            Task {
                var playStr = track.remoteStreamURLString
                if track.providerName == "netease" && !track.providerTrackId.isEmpty {
                    playStr = await StreamingAccountClient.shared.resolveNeteasePlayURL(
                        songId: track.providerTrackId,
                        level: selectedStreamingQuality,
                        cookie: settings.neteaseCookie
                    )
                }
                guard let finalStr = playStr, let url = URL(string: finalStr) else {
                    await MainActor.run {
                        self.isPlaying = false
                        self.statusMessage = Loc.t("无法解析在线播放地址：\(track.title)", "Unable to resolve stream URL")
                    }
                    return
                }
                await MainActor.run {
                    let player = AVPlayer(url: url)
                    player.volume = self.settings.volume
                    player.play()
                    self.streamingPlayer = player
                    self.isPlaying = true
                    self.currentTime = 0
                    self.duration = track.durationSeconds > 0 ? track.durationSeconds : 180.0
                    self.statusMessage = "\(track.title) - \(track.artist)"
                    self.updateNowPlayingPlaybackInfo()
                }
            }
            return
        }

        streamingPlayer?.pause()
        streamingPlayer = nil
        playingStreamingTrack = false

        let exclusive = (settings.outputMode == .coreAudioExclusive)
        do {
            try audioBridge.openFile(at: track.fileURL, exclusiveMode: exclusive, deviceID: settings.selectedDeviceID)
            if audioBridge.play() {
                currentTrack = track
                featuredTrack = track
                isPlaying = true
                duration = audioBridge.durationSeconds
                currentTime = 0
                activeSampleRate = audioBridge.currentSampleRate
                syncDspConfigToEngine()
                audioBridge.setKeepAwake(settings.keepAwakeDuringPlayback)
                statusMessage = "\(track.title) - \(track.artist)"
                self.currentLyrics = LyricParser.loadSidecarLyrics(for: track.fileURL)
                self.activeLyricIndex = LyricParser.activeIndex(in: self.currentLyrics, at: 0)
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
        if playingStreamingTrack, let sp = streamingPlayer {
            if isPlaying {
                sp.pause()
                isPlaying = false
            } else {
                sp.play()
                isPlaying = true
            }
            updateNowPlayingPlaybackInfo()
            return
        }
        if isPlaying {
            audioBridge.pause()
            isPlaying = false
            audioBridge.setKeepAwake(false)
        } else {
            if currentTrack == nil, let first = filteredTracks.first {
                playTrack(first)
                return
            }
            if audioBridge.play() {
                isPlaying = true
                audioBridge.setKeepAwake(settings.keepAwakeDuringPlayback)
            }
        }
        updateNowPlayingPlaybackInfo()
    }

    func playNext() {
        let list = playbackQueue.isEmpty ? filteredTracks : playbackQueue
        guard !list.isEmpty else { return }
        if isShuffleEnabled, list.count > 1 {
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
        guard !filteredTracks.isEmpty else { return }
        if let cur = currentTrack, let idx = filteredTracks.firstIndex(of: cur) {
            let prevIdx = (idx - 1 + filteredTracks.count) % filteredTracks.count
            playTrack(filteredTracks[prevIdx])
        } else if let first = filteredTracks.first {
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
        updateNowPlayingPlaybackInfo()
    }

    func setVolume(_ value: Float) {
        settings.volume = value
        audioBridge.volume = value
        streamingPlayer?.volume = value
        SettingsStore.shared.save(settings)
    }

    private func updateArtworkAndNowPlaying(for track: TrackItem) {
        Task {
            let artData = await libraryStore.loadArtwork(for: track.filePath)
            await MainActor.run {
                if let artData = artData, let img = NSImage(data: artData) {
                    self.currentArtwork = img
                    self.featuredArtwork = img
                    self.artworkCache[track.id] = img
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
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if self.playingStreamingTrack, let sp = self.streamingPlayer {
                self.isPlaying = sp.rate > 0.01
                if !self.isSeeking {
                    let cur = sp.currentTime().seconds
                    if cur.isFinite && cur >= 0 { self.currentTime = cur }
                    if let d = sp.currentItem?.duration.seconds, d.isFinite && d > 0 {
                        self.duration = d
                    }
                    if self.duration > 1.0 && self.currentTime >= self.duration - 0.35 && self.playbackQueue.count > 1 {
                        self.playNext()
                    }
                }
            } else {
                self.isPlaying = self.audioBridge.isPlaying
                if !self.isSeeking && self.isPlaying {
                    self.currentTime = self.audioBridge.currentTimeSeconds
                    self.duration = self.audioBridge.durationSeconds
                    self.activeLyricIndex = LyricParser.activeIndex(in: self.currentLyrics, at: self.currentTime)
                }
            }
            if let dsp = self.audioBridge.dspEngine {
                var snap = FurinaInsightSnapshot()
                furina_dsp_get_insight_snapshot(dsp, &snap)
                self.peakLeftDb = snap.peakLeftDb
                self.peakRightDb = snap.peakRightDb
                self.rmsLeftDb = snap.rmsLeftDb
                self.rmsRightDb = snap.rmsRightDb
                self.truePeakDb = snap.truePeakDb
                self.stereoBalance = snap.stereoBalance
                self.momentaryLufs = snap.momentaryLufs
                self.phaseCorrelation = snap.phaseCorrelation
                self.dspActive = snap.dspActive
                self.clippingRisk = snap.clippingRisk
                self.limiterProtecting = snap.limiterProtecting
                self.roomIrLoaded = snap.roomIrLoaded
                self.roomIrTaps = snap.roomIrTaps
                self.sdmStabilityRecoveries = snap.sdmStabilityRecoveries
                self.sdmPeakFeedbackState = snap.sdmPeakFeedbackState
                self.srcActive = self.audioBridge.isSrcActive
                self.targetOutputSampleRate = self.audioBridge.targetOutputSampleRate
                self.spectrumBins = withUnsafePointer(to: &snap.spectrumBins) { ptr in
                    ptr.withMemoryRebound(to: Float.self, capacity: 64) { Array(UnsafeBufferPointer(start: $0, count: 64)) }
                }
                self.scopeLeft = withUnsafePointer(to: &snap.scopeLeft) { ptr in
                    ptr.withMemoryRebound(to: Float.self, capacity: 256) { Array(UnsafeBufferPointer(start: $0, count: 256)) }
                }
                self.scopeRight = withUnsafePointer(to: &snap.scopeRight) { ptr in
                    ptr.withMemoryRebound(to: Float.self, capacity: 256) { Array(UnsafeBufferPointer(start: $0, count: 256)) }
                }
                self.vectorPoints = withUnsafePointer(to: &snap.vectorPoints) { ptr in
                    ptr.withMemoryRebound(to: Float.self, capacity: 128) { Array(UnsafeBufferPointer(start: $0, count: 128)) }
                }
            }
        }
    }
}
