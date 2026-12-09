import Foundation

enum AppTab: String, CaseIterable, Identifiable {
    case home
    case library
    case albums
    case artists
    case folders
    case nowPlaying
    case dsp
    case editor
    case converter
    case streaming
    case queue
    case history
    case favorites
    case settings

    var id: String { rawValue }
}

enum NowPlayingLayoutMode: String, CaseIterable, Identifiable {
    case liquidGlass
    case auditionDaw
    case pptSlide

    var id: String { rawValue }
}

enum MacOutputMode: String, CaseIterable, Codable, Identifiable {
    case coreAudioShared = "CoreAudio Shared"
    case coreAudioExclusive = "CoreAudio Exclusive (Hog)"

    var id: String { rawValue }
}

struct TrackItem: Identifiable, Hashable {
    let id: String
    let filePath: String
    var title: String
    var artist: String
    var album: String
    var durationSeconds: Double
    var sampleRate: Int
    var format: String
    var artworkData: Data?
    var isFavorite: Bool = false
    var playCount: Int = 0
    var addedAt: Double = 0

    // Optional streaming fields when queued from online playlists/search
    var isStreaming: Bool = false
    var providerName: String = ""
    var providerTrackId: String = ""
    var artworkURLString: String? = nil
    var remoteStreamURLString: String? = nil

    var fileURL: URL { URL(fileURLWithPath: filePath) }
}

struct PlayHistoryEntry: Identifiable, Hashable {
    let id: String
    let trackId: String
    let title: String
    let artist: String
    let album: String
    let playedAt: Date
    let durationSeconds: Double
}

struct ArtistRankingItem: Identifiable, Hashable {
    var id: String { artist }
    let artist: String
    let trackCount: Int
    let playCount: Int
}

struct WeeklyEchoStats {
    var trackPlaysCount: Int = 0
    var totalMinutes: Int = 0
    /// 12 columns x 7 rows (0..4 intensity)
    var heatmap: [[Int]] = Array(repeating: Array(repeating: 0, count: 7), count: 12)
}

struct AudioDeviceItem: Identifiable, Hashable {
    let id: UInt32
    let uid: String
    let name: String
    let sampleRate: Double
    let isDefault: Bool
}

struct ParametricEqBandModel: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    var enabled: Bool = true
    var filterType: Int32 = 0 // 0=Peak, 1=LowShelf, 2=HighShelf, 3=LowPass, 4=HighPass, 5=Notch
    var freqHz: Float = 1000.0
    var gainDb: Float = 0.0
    var q: Float = 1.41
    var scope: Int32 = 0      // 0=Stereo, 1=Left, 2=Right, 3=Mid, 4=Side
}

struct DspSettingsModel: Codable, Equatable {
    var eqEnabled: Bool = false
    var preampDb: Float = 0.0
    var eqBands: [Float] = [Float](repeating: 0.0, count: 10)
    var parametricEqAdvanced: Bool = true
    var eqTiltDb: Float = 0.0
    var eqStrengthPercent: Float = 100.0
    var parametricBands: [ParametricEqBandModel] = [
        ParametricEqBandModel(filterType: 1, freqHz: 60, gainDb: 0, q: 0.71),
        ParametricEqBandModel(filterType: 0, freqHz: 230, gainDb: 0, q: 1.20),
        ParametricEqBandModel(filterType: 0, freqHz: 910, gainDb: 0, q: 1.41),
        ParametricEqBandModel(filterType: 0, freqHz: 3600, gainDb: 0, q: 1.41),
        ParametricEqBandModel(filterType: 2, freqHz: 11000, gainDb: 0, q: 0.71)
    ]

    var opraEnabled: Bool = false
    var opraSelectedVendor: String = ""
    var opraSelectedVendorId: String = ""
    var opraSelectedProductId: String = ""
    var opraSelectedPresetId: String = ""
    var opraSelectedModel: String = ""
    var opraPreampDb: Float = 0.0
    var opraBands: [Float] = [Float](repeating: 0.0, count: 10)
    var opraAdvanced: Bool = false
    var opraParametricBands: [ParametricEqBandModel] = []
    var opraVoicingAdjusted: Bool = false

    var headroomEnabled: Bool = true
    var headroomDb: Float = -1.5

    var compressorEnabled: Bool = false
    var compThresholdDb: Float = -18.0
    var compRatio: Float = 3.0
    var compAttackMs: Float = 10.0
    var compReleaseMs: Float = 120.0
    var compMakeupDb: Float = 0.0

    var stereoWidthEnabled: Bool = false
    var stereoWidth: Float = 1.0

    var crossfeedEnabled: Bool = false
    var crossfeedLevel: Float = 0.25
    var crossfeedCutoffHz: Float = 700.0

    var limiterEnabled: Bool = true
    var limiterCeilingDb: Float = -0.1

    var channelBalance: Float = 0.0
    var invertPhaseLeft: Bool = false
    var invertPhaseRight: Bool = false

    var deEsserEnabled: Bool = false
    var deEsserFreqHz: Float = 6500.0
    var deEsserThresholdDb: Float = -20.0
    var deEsserAmount: Float = 0.5

    var multibandEnabled: Bool = false
    var multibandThresholdDb: Float = -20.0
    var multibandRatio: Float = 2.5
    var multibandLowGainDb: Float = 0.0
    var multibandMidGainDb: Float = 0.0
    var multibandHighGainDb: Float = 0.0

    var reverbEnabled: Bool = false
    var reverbRoomSize: Float = 0.45
    var reverbDamping: Float = 0.35
    var reverbMix: Float = 0.18

    var moduleOrder: [Int32] = [0, 1, 2, 3, 4, 5]

    // --- 1. SRC 升频 ---
    var srcEnabled: Bool = false
    var srcTargetSampleRate: Int32 = 0 // 0 = auto multiplier
    var srcMultiplier: Int32 = 2       // 1, 2, 4, 8
    var srcFilter1xIndex: Int32 = 0
    var srcFilterNxIndex: Int32 = 3
    var srcQuality: Int32 = 0          // 0=Transparent, 1=Balanced, 2=LowLatency
    var srcDitherMode: Int32 = 3       // 0=Off, 1=TPDF, 2=HP, 3=NS5, 4=NS9
    var srcAbCompareBypass: Bool = false

    // --- 2. DSP 转换 (SDM 1-bit / DoP) ---
    var sdmEnabled: Bool = false
    var sdmTargetDsdRate: Int32 = 128  // 64, 128, 256, 512
    var sdmQualityProfile: Int32 = 4   // 0..7
    var sdmOrder: Int32 = 7
    var sdmExtraLoopMode: Int32 = 0    // 0=Dither, 1=Extra, 2=Horizon, 3=Off
    var sdmSoundProfile: Int32 = 0     // 0=Linear..
    var sdmDopPassthrough: Bool = true
    var sdmDsd512PreMod: Bool = false
    var sdmLiveAudition: Bool = false

    // --- 3. 音效 (22 ECHO Presets) ---
    var soundEffectEnabled: Bool = false
    var soundEffectPreset: Int32 = 0   // 0=off, 1..22
    var soundEffectMix: Float = 0.85

    // --- 4. 房间校正 ---
    var roomCorrectionEnabled: Bool = false
    var roomTrimDb: Float = 0.0
    var roomLowTiltDb: Float = 0.0
    var roomHighTiltDb: Float = 0.0
    var roomModeFreqs: [Float] = [55.0, 92.0, 145.0, 220.0, 340.0, 520.0]
    var roomModeGainsDb: [Float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
    var roomModeQs: [Float] = [4.0, 4.0, 4.0, 4.0, 4.0, 4.0]
    var roomIrEnabled: Bool = false
    var roomIrName: String = ""

    // --- 5. 虚拟声场 ---
    var virtualStageEnabled: Bool = false
    var virtualStageStrength: Float = 0.45
    var virtualStageAzimuth: Float = 30.0
    var virtualStageReflection: Float = 0.75
    var virtualStageHrtf: Bool = true

    // --- 6. 立体声场 & 声道矩阵 ---
    var stereoFieldEnabled: Bool = false
    var stereoCenterGainDb: Float = 0.0
    var stereoSideGainDb: Float = 0.0
    var stereoMonoBassHz: Float = 80.0
    var channelMatrixEnabled: Bool = false
    var matrixLL: Float = 1.0
    var matrixRL: Float = 0.0
    var matrixLR: Float = 0.0
    var matrixRR: Float = 1.0
    var channelMonoMode: Int32 = 0
    var swapLeftRight: Bool = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        eqEnabled = try c.decodeIfPresent(Bool.self, forKey: .eqEnabled) ?? false
        preampDb = try c.decodeIfPresent(Float.self, forKey: .preampDb) ?? 0.0
        eqBands = try c.decodeIfPresent([Float].self, forKey: .eqBands) ?? [Float](repeating: 0.0, count: 10)
        parametricEqAdvanced = try c.decodeIfPresent(Bool.self, forKey: .parametricEqAdvanced) ?? true
        eqTiltDb = try c.decodeIfPresent(Float.self, forKey: .eqTiltDb) ?? 0.0
        eqStrengthPercent = try c.decodeIfPresent(Float.self, forKey: .eqStrengthPercent) ?? 100.0
        parametricBands = try c.decodeIfPresent([ParametricEqBandModel].self, forKey: .parametricBands) ?? DspSettingsModel().parametricBands

        opraEnabled = try c.decodeIfPresent(Bool.self, forKey: .opraEnabled) ?? false
        opraSelectedVendor = try c.decodeIfPresent(String.self, forKey: .opraSelectedVendor) ?? ""
        opraSelectedVendorId = try c.decodeIfPresent(String.self, forKey: .opraSelectedVendorId) ?? ""
        opraSelectedProductId = try c.decodeIfPresent(String.self, forKey: .opraSelectedProductId) ?? ""
        opraSelectedPresetId = try c.decodeIfPresent(String.self, forKey: .opraSelectedPresetId) ?? ""
        opraSelectedModel = try c.decodeIfPresent(String.self, forKey: .opraSelectedModel) ?? ""
        opraPreampDb = try c.decodeIfPresent(Float.self, forKey: .opraPreampDb) ?? 0.0
        opraBands = try c.decodeIfPresent([Float].self, forKey: .opraBands) ?? [Float](repeating: 0.0, count: 10)
        opraAdvanced = try c.decodeIfPresent(Bool.self, forKey: .opraAdvanced) ?? false
        opraParametricBands = try c.decodeIfPresent([ParametricEqBandModel].self, forKey: .opraParametricBands) ?? []
        opraVoicingAdjusted = try c.decodeIfPresent(Bool.self, forKey: .opraVoicingAdjusted) ?? false
        headroomEnabled = try c.decodeIfPresent(Bool.self, forKey: .headroomEnabled) ?? true
        headroomDb = try c.decodeIfPresent(Float.self, forKey: .headroomDb) ?? -1.5
        compressorEnabled = try c.decodeIfPresent(Bool.self, forKey: .compressorEnabled) ?? false
        compThresholdDb = try c.decodeIfPresent(Float.self, forKey: .compThresholdDb) ?? -18.0
        compRatio = try c.decodeIfPresent(Float.self, forKey: .compRatio) ?? 3.0
        compAttackMs = try c.decodeIfPresent(Float.self, forKey: .compAttackMs) ?? 10.0
        compReleaseMs = try c.decodeIfPresent(Float.self, forKey: .compReleaseMs) ?? 120.0
        compMakeupDb = try c.decodeIfPresent(Float.self, forKey: .compMakeupDb) ?? 0.0
        stereoWidthEnabled = try c.decodeIfPresent(Bool.self, forKey: .stereoWidthEnabled) ?? false
        stereoWidth = try c.decodeIfPresent(Float.self, forKey: .stereoWidth) ?? 1.0
        crossfeedEnabled = try c.decodeIfPresent(Bool.self, forKey: .crossfeedEnabled) ?? false
        crossfeedLevel = try c.decodeIfPresent(Float.self, forKey: .crossfeedLevel) ?? 0.25
        crossfeedCutoffHz = try c.decodeIfPresent(Float.self, forKey: .crossfeedCutoffHz) ?? 700.0
        limiterEnabled = try c.decodeIfPresent(Bool.self, forKey: .limiterEnabled) ?? true
        limiterCeilingDb = try c.decodeIfPresent(Float.self, forKey: .limiterCeilingDb) ?? -0.1
        channelBalance = try c.decodeIfPresent(Float.self, forKey: .channelBalance) ?? 0.0
        invertPhaseLeft = try c.decodeIfPresent(Bool.self, forKey: .invertPhaseLeft) ?? false
        invertPhaseRight = try c.decodeIfPresent(Bool.self, forKey: .invertPhaseRight) ?? false
        deEsserEnabled = try c.decodeIfPresent(Bool.self, forKey: .deEsserEnabled) ?? false
        deEsserFreqHz = try c.decodeIfPresent(Float.self, forKey: .deEsserFreqHz) ?? 6500.0
        deEsserThresholdDb = try c.decodeIfPresent(Float.self, forKey: .deEsserThresholdDb) ?? -20.0
        deEsserAmount = try c.decodeIfPresent(Float.self, forKey: .deEsserAmount) ?? 0.5
        multibandEnabled = try c.decodeIfPresent(Bool.self, forKey: .multibandEnabled) ?? false
        multibandThresholdDb = try c.decodeIfPresent(Float.self, forKey: .multibandThresholdDb) ?? -20.0
        multibandRatio = try c.decodeIfPresent(Float.self, forKey: .multibandRatio) ?? 2.5
        multibandLowGainDb = try c.decodeIfPresent(Float.self, forKey: .multibandLowGainDb) ?? 0.0
        multibandMidGainDb = try c.decodeIfPresent(Float.self, forKey: .multibandMidGainDb) ?? 0.0
        multibandHighGainDb = try c.decodeIfPresent(Float.self, forKey: .multibandHighGainDb) ?? 0.0
        reverbEnabled = try c.decodeIfPresent(Bool.self, forKey: .reverbEnabled) ?? false
        reverbRoomSize = try c.decodeIfPresent(Float.self, forKey: .reverbRoomSize) ?? 0.45
        reverbDamping = try c.decodeIfPresent(Float.self, forKey: .reverbDamping) ?? 0.35
        reverbMix = try c.decodeIfPresent(Float.self, forKey: .reverbMix) ?? 0.18
        moduleOrder = try c.decodeIfPresent([Int32].self, forKey: .moduleOrder) ?? [0, 1, 2, 3, 4, 5]

        srcEnabled = try c.decodeIfPresent(Bool.self, forKey: .srcEnabled) ?? false
        srcTargetSampleRate = try c.decodeIfPresent(Int32.self, forKey: .srcTargetSampleRate) ?? 0
        srcMultiplier = try c.decodeIfPresent(Int32.self, forKey: .srcMultiplier) ?? 2
        srcFilter1xIndex = try c.decodeIfPresent(Int32.self, forKey: .srcFilter1xIndex) ?? 0
        srcFilterNxIndex = try c.decodeIfPresent(Int32.self, forKey: .srcFilterNxIndex) ?? 3
        srcQuality = try c.decodeIfPresent(Int32.self, forKey: .srcQuality) ?? 0
        srcDitherMode = try c.decodeIfPresent(Int32.self, forKey: .srcDitherMode) ?? 3
        srcAbCompareBypass = try c.decodeIfPresent(Bool.self, forKey: .srcAbCompareBypass) ?? false

        sdmEnabled = try c.decodeIfPresent(Bool.self, forKey: .sdmEnabled) ?? false
        sdmTargetDsdRate = try c.decodeIfPresent(Int32.self, forKey: .sdmTargetDsdRate) ?? 128
        sdmQualityProfile = try c.decodeIfPresent(Int32.self, forKey: .sdmQualityProfile) ?? 4
        sdmOrder = try c.decodeIfPresent(Int32.self, forKey: .sdmOrder) ?? 7
        sdmExtraLoopMode = try c.decodeIfPresent(Int32.self, forKey: .sdmExtraLoopMode) ?? 0
        sdmSoundProfile = try c.decodeIfPresent(Int32.self, forKey: .sdmSoundProfile) ?? 0
        sdmDopPassthrough = try c.decodeIfPresent(Bool.self, forKey: .sdmDopPassthrough) ?? true
        sdmDsd512PreMod = try c.decodeIfPresent(Bool.self, forKey: .sdmDsd512PreMod) ?? false
        sdmLiveAudition = try c.decodeIfPresent(Bool.self, forKey: .sdmLiveAudition) ?? false

        soundEffectEnabled = try c.decodeIfPresent(Bool.self, forKey: .soundEffectEnabled) ?? false
        soundEffectPreset = try c.decodeIfPresent(Int32.self, forKey: .soundEffectPreset) ?? 0
        soundEffectMix = try c.decodeIfPresent(Float.self, forKey: .soundEffectMix) ?? 0.85

        roomCorrectionEnabled = try c.decodeIfPresent(Bool.self, forKey: .roomCorrectionEnabled) ?? false
        roomTrimDb = try c.decodeIfPresent(Float.self, forKey: .roomTrimDb) ?? 0.0
        roomLowTiltDb = try c.decodeIfPresent(Float.self, forKey: .roomLowTiltDb) ?? 0.0
        roomHighTiltDb = try c.decodeIfPresent(Float.self, forKey: .roomHighTiltDb) ?? 0.0
        roomModeFreqs = try c.decodeIfPresent([Float].self, forKey: .roomModeFreqs) ?? [55.0, 92.0, 145.0, 220.0, 340.0, 520.0]
        roomModeGainsDb = try c.decodeIfPresent([Float].self, forKey: .roomModeGainsDb) ?? [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
        roomModeQs = try c.decodeIfPresent([Float].self, forKey: .roomModeQs) ?? [4.0, 4.0, 4.0, 4.0, 4.0, 4.0]
        roomIrEnabled = try c.decodeIfPresent(Bool.self, forKey: .roomIrEnabled) ?? false
        roomIrName = try c.decodeIfPresent(String.self, forKey: .roomIrName) ?? ""

        virtualStageEnabled = try c.decodeIfPresent(Bool.self, forKey: .virtualStageEnabled) ?? false
        virtualStageStrength = try c.decodeIfPresent(Float.self, forKey: .virtualStageStrength) ?? 0.45
        virtualStageAzimuth = try c.decodeIfPresent(Float.self, forKey: .virtualStageAzimuth) ?? 30.0
        virtualStageReflection = try c.decodeIfPresent(Float.self, forKey: .virtualStageReflection) ?? 0.75
        virtualStageHrtf = try c.decodeIfPresent(Bool.self, forKey: .virtualStageHrtf) ?? true

        stereoFieldEnabled = try c.decodeIfPresent(Bool.self, forKey: .stereoFieldEnabled) ?? false
        stereoCenterGainDb = try c.decodeIfPresent(Float.self, forKey: .stereoCenterGainDb) ?? 0.0
        stereoSideGainDb = try c.decodeIfPresent(Float.self, forKey: .stereoSideGainDb) ?? 0.0
        stereoMonoBassHz = try c.decodeIfPresent(Float.self, forKey: .stereoMonoBassHz) ?? 80.0
        channelMatrixEnabled = try c.decodeIfPresent(Bool.self, forKey: .channelMatrixEnabled) ?? false
        matrixLL = try c.decodeIfPresent(Float.self, forKey: .matrixLL) ?? 1.0
        matrixRL = try c.decodeIfPresent(Float.self, forKey: .matrixRL) ?? 0.0
        matrixLR = try c.decodeIfPresent(Float.self, forKey: .matrixLR) ?? 0.0
        matrixRR = try c.decodeIfPresent(Float.self, forKey: .matrixRR) ?? 1.0
        channelMonoMode = try c.decodeIfPresent(Int32.self, forKey: .channelMonoMode) ?? 0
        swapLeftRight = try c.decodeIfPresent(Bool.self, forKey: .swapLeftRight) ?? false
    }
}

struct AppSettingsModel: Codable {
    var language: String = "zh-CN"
    var preferLiquidGlass: Bool = true
    var outputMode: MacOutputMode = .coreAudioShared
    var selectedDeviceID: UInt32 = 0
    var volume: Float = 0.85
    var keepAwakeDuringPlayback: Bool = true
    var libraryFolders: [String] = []
    var opraFavorites: [String] = []
    var opraRecent: [String] = []
    var neteaseCookie: String = ""
    var neteaseUid: String = ""
    var neteaseNickname: String = ""
    var qqCookie: String = ""
    var qqUin: String = ""
    var qqNickname: String = ""
    var bilibiliCookie: String = ""
    var bilibiliUid: String = ""
    var bilibiliNickname: String = ""
    var dsp: DspSettingsModel = DspSettingsModel()

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        language = try c.decodeIfPresent(String.self, forKey: .language) ?? "zh-CN"
        preferLiquidGlass = try c.decodeIfPresent(Bool.self, forKey: .preferLiquidGlass) ?? true
        outputMode = try c.decodeIfPresent(MacOutputMode.self, forKey: .outputMode) ?? .coreAudioShared
        selectedDeviceID = try c.decodeIfPresent(UInt32.self, forKey: .selectedDeviceID) ?? 0
        volume = try c.decodeIfPresent(Float.self, forKey: .volume) ?? 0.85
        keepAwakeDuringPlayback = try c.decodeIfPresent(Bool.self, forKey: .keepAwakeDuringPlayback) ?? true
        libraryFolders = try c.decodeIfPresent([String].self, forKey: .libraryFolders) ?? []
        opraFavorites = try c.decodeIfPresent([String].self, forKey: .opraFavorites) ?? []
        opraRecent = try c.decodeIfPresent([String].self, forKey: .opraRecent) ?? []
        neteaseCookie = try c.decodeIfPresent(String.self, forKey: .neteaseCookie) ?? ""
        neteaseUid = try c.decodeIfPresent(String.self, forKey: .neteaseUid) ?? ""
        neteaseNickname = try c.decodeIfPresent(String.self, forKey: .neteaseNickname) ?? ""
        qqCookie = try c.decodeIfPresent(String.self, forKey: .qqCookie) ?? ""
        qqUin = try c.decodeIfPresent(String.self, forKey: .qqUin) ?? ""
        qqNickname = try c.decodeIfPresent(String.self, forKey: .qqNickname) ?? ""
        bilibiliCookie = try c.decodeIfPresent(String.self, forKey: .bilibiliCookie) ?? ""
        bilibiliUid = try c.decodeIfPresent(String.self, forKey: .bilibiliUid) ?? ""
        bilibiliNickname = try c.decodeIfPresent(String.self, forKey: .bilibiliNickname) ?? ""
        dsp = try c.decodeIfPresent(DspSettingsModel.self, forKey: .dsp) ?? DspSettingsModel()
    }
}
