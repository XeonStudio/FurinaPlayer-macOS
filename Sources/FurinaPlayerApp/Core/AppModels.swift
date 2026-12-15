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

    var localizedTitle: String {
        switch self {
        case .home: return Loc.t("首页", "Home")
        case .library: return Loc.t("所有歌曲", "Songs")
        case .albums: return Loc.t("专辑", "Albums")
        case .artists: return Loc.t("艺术家", "Artists")
        case .folders: return Loc.t("文件夹", "Folders")
        case .nowPlaying: return Loc.t("正在播放", "Now Playing")
        case .dsp: return Loc.t("声音处理", "Sound & DSP")
        case .editor: return Loc.t("音频编辑", "Audio Editor")
        case .converter: return Loc.t("格式转换", "Format Converter")
        case .streaming: return Loc.t("在线流媒体", "Streaming")
        case .queue: return Loc.t("播放队列", "Queue")
        case .history: return Loc.t("播放历史", "History")
        case .favorites: return Loc.t("我的收藏", "Favorites")
        case .settings: return Loc.t("设置", "Settings")
        }
    }
}

enum NowPlayingLayoutMode: String, CaseIterable, Identifiable {
    case liquidGlass
    case auditionDaw
    case pptSlide

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .liquidGlass: return Loc.t("液态玻璃 (Apple Music)", "Liquid Glass (Apple Music)")
        case .auditionDaw: return Loc.t("Audition DAW", "Audition DAW")
        case .pptSlide: return Loc.t("PowerPoint", "PowerPoint")
        }
    }

    var localizedDescription: String {
        switch self {
        case .liquidGlass: return Loc.t("原生液态玻璃专辑封面与逐字歌词视图", "Native liquid glass album artwork and synced lyrics view")
        case .auditionDaw: return Loc.t("专业多轨数字音频工作站主题界面", "Classic DAW multitrack workstation layout")
        case .pptSlide: return Loc.t("演示文稿风格幻灯片歌词视图", "Presentation slide-style lyrics view")
        }
    }
}

enum MacOutputMode: String, CaseIterable, Codable, Identifiable {
    case coreAudioShared = "CoreAudio Shared"
    case coreAudioExclusive = "CoreAudio Exclusive (Hog)"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .coreAudioShared: return Loc.t("CoreAudio 共享模式", "CoreAudio Shared")
        case .coreAudioExclusive: return Loc.t("CoreAudio 独占模式 (Hog)", "CoreAudio Exclusive (Hog)")
        }
    }

    var localizedDescription: String {
        switch self {
        case .coreAudioShared: return Loc.t("与系统混音器共享输出，支持多应用同时发声", "Shared system mixer output for simultaneous apps")
        case .coreAudioExclusive: return Loc.t("独占硬件输出设备并绕过系统混音 (Bit-Perfect)", "Exclusive hardware access bypassing system mixer (Bit-Perfect)")
        }
    }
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

struct UserEqPresetModel: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var name: String = ""
    var preampDb: Float = 0.0
    var bands10: [Float] = [Float](repeating: 0.0, count: 10)
    var parametricBands: [ParametricEqBandModel] = []

    init(
        id: String = UUID().uuidString,
        name: String = "",
        preampDb: Float = 0.0,
        bands10: [Float] = [Float](repeating: 0.0, count: 10),
        parametricBands: [ParametricEqBandModel] = []
    ) {
        self.id = id
        self.name = name
        self.preampDb = preampDb
        self.bands10 = bands10.count == 10 ? bands10 : [Float](repeating: 0.0, count: 10)
        self.parametricBands = parametricBands
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        preampDb = try c.decodeIfPresent(Float.self, forKey: .preampDb) ?? 0.0
        let decodedBands = try c.decodeIfPresent([Float].self, forKey: .bands10) ?? [Float](repeating: 0.0, count: 10)
        bands10 = decodedBands.count == 10 ? decodedBands : [Float](repeating: 0.0, count: 10)
        parametricBands = try c.decodeIfPresent([ParametricEqBandModel].self, forKey: .parametricBands) ?? []
    }
}

struct FurinaNeoverbModel: Codable, Equatable {
    var enabled: Bool = false
    var presetName: String = "Neoverb 默认平衡"

    var localizedPresetName: String {
        Self.localizedPresetName(for: presetName)
    }

    static func localizedPresetName(for raw: String) -> String {
        switch raw {
        case "Neoverb 默认平衡": return Loc.t("Neoverb 默认平衡", "Neoverb Balanced")
        case "Assistant · 温润暗色调": return Loc.t("Assistant · 温润暗色调", "Assistant · Warm Dark")
        case "Assistant · 通透明亮": return Loc.t("Assistant · 通透明亮", "Assistant · Airy Bright")
        case "Assistant · 氛围空间": return Loc.t("Assistant · 氛围空间", "Assistant · Ambient Space")
        case "Assistant · 清澈 Plate": return Loc.t("Assistant · 清澈 Plate", "Assistant · Clear Plate")
        case "Assistant · 自然 Room": return Loc.t("Assistant · 自然 Room", "Assistant · Natural Room")
        case "Assistant · 均衡标准": return Loc.t("Assistant · 均衡标准", "Assistant · Balanced")
        default: return raw
        }
    }
    var blendX: Float = 0.5
    var blendY: Float = 0.45

    var reflectionsSpace: Float = 31
    var reflectionsTimeMs: Float = 31
    var reflectionsSize: Float = 5
    var reflectionsDiffusion: Float = 100
    var reflectionsAngle: Float = 40
    var reflectionsLowpassHz: Float = 4150

    var plateSpace: Float = 1.1
    var plateType: Int32 = 0 // 0=Plate, 1=Room, 2=M.Chamber
    var plateSize: Float = 7
    var plateDiffusion: Float = 40
    var plateAttackPct: Float = 25
    var plateCrossoverHz: Float = 400
    var plateHiLoBalance: Float = 0.4
    var plateDampingHz: Float = 4020
    var plateSyncEnabled: Bool = false

    var hallSpace: Float = 2.5
    var hallType: Int32 = 0 // 0=Hall, 1=L.Chamber
    var hallSize: Float = 11
    var hallDiffusion: Float = 30
    var hallAttackPct: Float = 43
    var hallCrossoverHz: Float = 600
    var hallHiLoBalance: Float = 0.45
    var hallDampingHz: Float = 4800
    var hallSyncEnabled: Bool = false

    var modMode: Int32 = 0 // 0=Sine, 1=Random
    var modRateHz: Float = 0.48
    var modDepthPct: Float = 25

    var preDelayMs: Float = 20
    var smoothPct: Float = 80
    var dryWetPct: Float = 30
    var levelDb: Float = 0

    var preEqEnabled: Bool = true
    var preEqBands: [ParametricEqBandModel] = FurinaNeoverbModel.defaultPreEqBands()

    var reverbEqEnabled: Bool = true
    var reverbEqBands: [ParametricEqBandModel] = FurinaNeoverbModel.defaultReverbEqBands()

    var autoCutEnabled: Bool = false
    var unmaskEnabled: Bool = false
    var unmaskAmountPct: Float = 35

    static func defaultPreEqBands() -> [ParametricEqBandModel] {
        [
            ParametricEqBandModel(filterType: 1, freqHz: 110, gainDb: 0, q: 0.8),
            ParametricEqBandModel(filterType: 0, freqHz: 1500, gainDb: 0, q: 0.8),
            ParametricEqBandModel(filterType: 2, freqHz: 6500, gainDb: 0, q: 0.8)
        ]
    }

    static func defaultReverbEqBands() -> [ParametricEqBandModel] {
        [
            ParametricEqBandModel(filterType: 1, freqHz: 180, gainDb: 0, q: 0.8),
            ParametricEqBandModel(filterType: 0, freqHz: 2200, gainDb: 0, q: 0.8),
            ParametricEqBandModel(filterType: 2, freqHz: 8000, gainDb: 0, q: 0.8)
        ]
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        presetName = try c.decodeIfPresent(String.self, forKey: .presetName) ?? "Neoverb 默认平衡"
        blendX = try c.decodeIfPresent(Float.self, forKey: .blendX) ?? 0.5
        blendY = try c.decodeIfPresent(Float.self, forKey: .blendY) ?? 0.45

        reflectionsSpace = try c.decodeIfPresent(Float.self, forKey: .reflectionsSpace) ?? 31
        reflectionsTimeMs = try c.decodeIfPresent(Float.self, forKey: .reflectionsTimeMs) ?? 31
        reflectionsSize = try c.decodeIfPresent(Float.self, forKey: .reflectionsSize) ?? 5
        reflectionsDiffusion = try c.decodeIfPresent(Float.self, forKey: .reflectionsDiffusion) ?? 100
        reflectionsAngle = try c.decodeIfPresent(Float.self, forKey: .reflectionsAngle) ?? 40
        reflectionsLowpassHz = try c.decodeIfPresent(Float.self, forKey: .reflectionsLowpassHz) ?? 4150

        plateSpace = try c.decodeIfPresent(Float.self, forKey: .plateSpace) ?? 1.1
        plateType = try c.decodeIfPresent(Int32.self, forKey: .plateType) ?? 0
        plateSize = try c.decodeIfPresent(Float.self, forKey: .plateSize) ?? 7
        plateDiffusion = try c.decodeIfPresent(Float.self, forKey: .plateDiffusion) ?? 40
        plateAttackPct = try c.decodeIfPresent(Float.self, forKey: .plateAttackPct) ?? 25
        plateCrossoverHz = try c.decodeIfPresent(Float.self, forKey: .plateCrossoverHz) ?? 400
        plateHiLoBalance = try c.decodeIfPresent(Float.self, forKey: .plateHiLoBalance) ?? 0.4
        plateDampingHz = try c.decodeIfPresent(Float.self, forKey: .plateDampingHz) ?? 4020
        plateSyncEnabled = try c.decodeIfPresent(Bool.self, forKey: .plateSyncEnabled) ?? false

        hallSpace = try c.decodeIfPresent(Float.self, forKey: .hallSpace) ?? 2.5
        hallType = try c.decodeIfPresent(Int32.self, forKey: .hallType) ?? 0
        hallSize = try c.decodeIfPresent(Float.self, forKey: .hallSize) ?? 11
        hallDiffusion = try c.decodeIfPresent(Float.self, forKey: .hallDiffusion) ?? 30
        hallAttackPct = try c.decodeIfPresent(Float.self, forKey: .hallAttackPct) ?? 43
        hallCrossoverHz = try c.decodeIfPresent(Float.self, forKey: .hallCrossoverHz) ?? 600
        hallHiLoBalance = try c.decodeIfPresent(Float.self, forKey: .hallHiLoBalance) ?? 0.45
        hallDampingHz = try c.decodeIfPresent(Float.self, forKey: .hallDampingHz) ?? 4800
        hallSyncEnabled = try c.decodeIfPresent(Bool.self, forKey: .hallSyncEnabled) ?? false

        modMode = try c.decodeIfPresent(Int32.self, forKey: .modMode) ?? 0
        modRateHz = try c.decodeIfPresent(Float.self, forKey: .modRateHz) ?? 0.48
        modDepthPct = try c.decodeIfPresent(Float.self, forKey: .modDepthPct) ?? 25

        preDelayMs = try c.decodeIfPresent(Float.self, forKey: .preDelayMs) ?? 20
        smoothPct = try c.decodeIfPresent(Float.self, forKey: .smoothPct) ?? 80
        dryWetPct = try c.decodeIfPresent(Float.self, forKey: .dryWetPct) ?? 30
        levelDb = try c.decodeIfPresent(Float.self, forKey: .levelDb) ?? 0

        preEqEnabled = try c.decodeIfPresent(Bool.self, forKey: .preEqEnabled) ?? true
        let decodedPre = try c.decodeIfPresent([ParametricEqBandModel].self, forKey: .preEqBands)
        preEqBands = (decodedPre?.isEmpty == false) ? decodedPre! : Self.defaultPreEqBands()

        reverbEqEnabled = try c.decodeIfPresent(Bool.self, forKey: .reverbEqEnabled) ?? true
        let decodedReverb = try c.decodeIfPresent([ParametricEqBandModel].self, forKey: .reverbEqBands)
        reverbEqBands = (decodedReverb?.isEmpty == false) ? decodedReverb! : Self.defaultReverbEqBands()

        autoCutEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoCutEnabled) ?? false
        unmaskEnabled = try c.decodeIfPresent(Bool.self, forKey: .unmaskEnabled) ?? false
        unmaskAmountPct = try c.decodeIfPresent(Float.self, forKey: .unmaskAmountPct) ?? 35
    }
}

struct MixAssistantSettingsModel: Codable, Equatable {
    var targetId: String = "auto_genre"
    var deMaskEnabled: Bool = true
    var intensityMode: Int32 = 1 // 0=Gentle, 1=Balanced, 2=Deep
    var amountPct: Float = 75
    var bassSculptDb: Float = 0
    var trebleSculptDb: Float = 0
    var wearingStyle: Int32 = 0 // 0=Auto, 1=OverEar, 2=OnEar, 3=IEM, 4=TWS, 5=Earbud
    var driverType: Int32 = 0   // 0=Auto, 1=DD, 2=Planar, 3=BA, 4=Hybrid, 5=EST
    var tuningStyle: Int32 = 0  // 0=Auto, 1=Harman, 2=Warm, 3=Bright, 4=VShaped, 5=BassHeavy, 6=MidCentric
    var opraFitStrengthPct: Float = 70
    var linkOpraEnabled: Bool = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        targetId = try c.decodeIfPresent(String.self, forKey: .targetId) ?? "auto_genre"
        deMaskEnabled = try c.decodeIfPresent(Bool.self, forKey: .deMaskEnabled) ?? true
        intensityMode = try c.decodeIfPresent(Int32.self, forKey: .intensityMode) ?? 1
        amountPct = try c.decodeIfPresent(Float.self, forKey: .amountPct) ?? 75
        bassSculptDb = try c.decodeIfPresent(Float.self, forKey: .bassSculptDb) ?? 0
        trebleSculptDb = try c.decodeIfPresent(Float.self, forKey: .trebleSculptDb) ?? 0
        wearingStyle = try c.decodeIfPresent(Int32.self, forKey: .wearingStyle) ?? 0
        driverType = try c.decodeIfPresent(Int32.self, forKey: .driverType) ?? 0
        tuningStyle = try c.decodeIfPresent(Int32.self, forKey: .tuningStyle) ?? 0
        opraFitStrengthPct = try c.decodeIfPresent(Float.self, forKey: .opraFitStrengthPct) ?? 70
        linkOpraEnabled = try c.decodeIfPresent(Bool.self, forKey: .linkOpraEnabled) ?? true
    }
}

struct AudiometryProfileModel: Codable, Equatable {
    var frequenciesHz: [Double] = [125, 250, 500, 1000, 2000, 4000, 8000, 12000, 16000]
    var leftThresholdsDbHl: [Double] = [Double](repeating: 15.0, count: 9)
    var rightThresholdsDbHl: [Double] = [Double](repeating: 15.0, count: 9)
    var selectedChannel: Int = 0 // 0=Left, 1=Right, 2=Both
    var selectedFreqIndex: Int = 3 // 1 kHz
    var goldenEarScore: Int = 0
    var gradeLabel: String = ""
    var summaryText: String = ""
    var recommendedPreampDb: Float = 0
    var recommendedBands10: [Float] = [Float](repeating: 0, count: 10)

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaultFreqs: [Double] = [125, 250, 500, 1000, 2000, 4000, 8000, 12000, 16000]
        let decodedFreqs = try c.decodeIfPresent([Double].self, forKey: .frequenciesHz) ?? defaultFreqs
        frequenciesHz = decodedFreqs.count == 9 ? decodedFreqs : defaultFreqs

        let decodedLeft = try c.decodeIfPresent([Double].self, forKey: .leftThresholdsDbHl) ?? [Double](repeating: 15.0, count: 9)
        leftThresholdsDbHl = decodedLeft.count == 9 ? decodedLeft : [Double](repeating: 15.0, count: 9)

        let decodedRight = try c.decodeIfPresent([Double].self, forKey: .rightThresholdsDbHl) ?? [Double](repeating: 15.0, count: 9)
        rightThresholdsDbHl = decodedRight.count == 9 ? decodedRight : [Double](repeating: 15.0, count: 9)

        selectedChannel = min(max(try c.decodeIfPresent(Int.self, forKey: .selectedChannel) ?? 0, 0), 2)
        selectedFreqIndex = min(max(try c.decodeIfPresent(Int.self, forKey: .selectedFreqIndex) ?? 3, 0), 8)
        goldenEarScore = try c.decodeIfPresent(Int.self, forKey: .goldenEarScore) ?? 0
        gradeLabel = try c.decodeIfPresent(String.self, forKey: .gradeLabel) ?? ""
        summaryText = try c.decodeIfPresent(String.self, forKey: .summaryText) ?? ""
        recommendedPreampDb = try c.decodeIfPresent(Float.self, forKey: .recommendedPreampDb) ?? 0

        let decodedRec = try c.decodeIfPresent([Float].self, forKey: .recommendedBands10) ?? [Float](repeating: 0, count: 10)
        recommendedBands10 = decodedRec.count == 10 ? decodedRec : [Float](repeating: 0, count: 10)
    }
}

enum PetAnimationState: String, Equatable, CaseIterable {
    case idle
    case groove
    case click
}

struct PetCharacterPreset: Identifiable, Equatable {
    let id: String
    let characterNameZh: String
    let characterNameEn: String
    let titleZh: String
    let titleEn: String
    let subtitleZh: String
    let subtitleEn: String
    let idleResource: String
    let grooveResource: String
    let clickResource: String

    var displayTitle: String { Loc.t(titleZh, titleEn) }
    var displaySubtitle: String { Loc.t(subtitleZh, subtitleEn) }
    var restingStatusText: String { Loc.t("\(characterNameZh)正在休息", "\(characterNameEn) is resting") }

    static let allPresets: [PetCharacterPreset] = [
        PetCharacterPreset(
            id: "furina_preview",
            characterNameZh: "芙宁娜",
            characterNameEn: "Furina",
            titleZh: "芙宁娜 · 灵动版",
            titleEn: "Furina (Smooth)",
            subtitleZh: "16 帧高清丝滑版",
            subtitleEn: "Smooth 16 FPS",
            idleResource: "furina_preview_idle",
            grooveResource: "furina_preview_groove",
            clickResource: "furina_preview_click"
        ),
        PetCharacterPreset(
            id: "classic",
            characterNameZh: "芙宁娜",
            characterNameEn: "Furina",
            titleZh: "芙宁娜 · 经典版",
            titleEn: "Furina (Classic)",
            subtitleZh: "经典 8 帧轻量版",
            subtitleEn: "Classic 8 FPS",
            idleResource: "furina_pet_idle",
            grooveResource: "furina_pet_groove",
            clickResource: "furina_pet_click"
        ),
        PetCharacterPreset(
            id: "style3",
            characterNameZh: "哥伦比娅",
            characterNameEn: "Columbina",
            titleZh: "哥伦比娅",
            titleEn: "Columbina",
            subtitleZh: "预设样式 3 · 16 帧",
            subtitleEn: "Style 3 · 16 FPS",
            idleResource: "furina_pet_idle_v3",
            grooveResource: "furina_pet_groove_v3",
            clickResource: "furina_pet_click_v3"
        ),
        PetCharacterPreset(
            id: "style4",
            characterNameZh: "流萤",
            characterNameEn: "Firefly",
            titleZh: "流萤",
            titleEn: "Firefly",
            subtitleZh: "预设样式 4 · 16 帧",
            subtitleEn: "Style 4 · 16 FPS",
            idleResource: "furina_pet_idle_v4",
            grooveResource: "furina_pet_groove_v4",
            clickResource: "furina_pet_click_v4"
        ),
        PetCharacterPreset(
            id: "style5",
            characterNameZh: "昔涟",
            characterNameEn: "Cyrene",
            titleZh: "昔涟",
            titleEn: "Cyrene",
            subtitleZh: "预设样式 5 · 16 帧",
            subtitleEn: "Style 5 · 16 FPS",
            idleResource: "furina_pet_idle_v5",
            grooveResource: "furina_pet_groove_v5",
            clickResource: "furina_pet_click_v5"
        ),
        PetCharacterPreset(
            id: "style6",
            characterNameZh: "风堇",
            characterNameEn: "Hyacine",
            titleZh: "风堇",
            titleEn: "Hyacine",
            subtitleZh: "预设样式 6 · 16 帧",
            subtitleEn: "Style 6 · 16 FPS",
            idleResource: "furina_pet_idle_v6",
            grooveResource: "furina_pet_groove_v6",
            clickResource: "furina_pet_click_v6"
        )
    ]

    static func resolve(_ id: String) -> PetCharacterPreset {
        allPresets.first(where: { $0.id == id }) ?? allPresets[0]
    }
}

struct DesktopPetSettingsModel: Codable, Equatable {
    var visible: Bool = false
    var showLyricsBubble: Bool = true
    var petPreset: String = "furina_preview"
    var petScale: Double = 1.2
    var gifSpeed: Double = 0.6
    var bubbleSize: Double = 1.0
    var bubbleStyle: String = "crown" // classic, crown, ice, umbrella, angel
    var fontFamily: String = ""
    var customFontPath: String = ""
    var textOpacity: Double = 1.0
    var textColorHex: String = "#D97706"
    var gradientSecondaryHex: String = "#EC4899"
    var gradientEnabled: Bool = true
    var highlightEnabled: Bool = true
    var highlightColorHex: String = "#38BDF8"
    var idleGifPath: String = ""
    var grooveGifPath: String = ""
    var clickGifPath: String = ""
    var savedFrame: WindowFrameRecord? = nil

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        visible = try c.decodeIfPresent(Bool.self, forKey: .visible) ?? false
        showLyricsBubble = try c.decodeIfPresent(Bool.self, forKey: .showLyricsBubble) ?? true
        petPreset = try c.decodeIfPresent(String.self, forKey: .petPreset) ?? "furina_preview"
        petScale = min(max(try c.decodeIfPresent(Double.self, forKey: .petScale) ?? 1.2, 0.10), 2.00)
        gifSpeed = min(max(try c.decodeIfPresent(Double.self, forKey: .gifSpeed) ?? 0.6, 0.2), 3.0)
        bubbleSize = min(max(try c.decodeIfPresent(Double.self, forKey: .bubbleSize) ?? 1.0, 0.5), 2.5)
        bubbleStyle = try c.decodeIfPresent(String.self, forKey: .bubbleStyle) ?? "crown"
        fontFamily = try c.decodeIfPresent(String.self, forKey: .fontFamily) ?? ""
        customFontPath = try c.decodeIfPresent(String.self, forKey: .customFontPath) ?? ""
        textOpacity = min(max(try c.decodeIfPresent(Double.self, forKey: .textOpacity) ?? 1.0, 0.15), 1.0)
        textColorHex = try c.decodeIfPresent(String.self, forKey: .textColorHex) ?? "#D97706"
        gradientSecondaryHex = try c.decodeIfPresent(String.self, forKey: .gradientSecondaryHex) ?? "#EC4899"
        gradientEnabled = try c.decodeIfPresent(Bool.self, forKey: .gradientEnabled) ?? true
        highlightEnabled = try c.decodeIfPresent(Bool.self, forKey: .highlightEnabled) ?? true
        highlightColorHex = try c.decodeIfPresent(String.self, forKey: .highlightColorHex) ?? "#38BDF8"
        idleGifPath = try c.decodeIfPresent(String.self, forKey: .idleGifPath) ?? ""
        grooveGifPath = try c.decodeIfPresent(String.self, forKey: .grooveGifPath) ?? ""
        clickGifPath = try c.decodeIfPresent(String.self, forKey: .clickGifPath) ?? ""
        savedFrame = try c.decodeIfPresent(WindowFrameRecord.self, forKey: .savedFrame)
    }
}

struct DspSettingsModel: Codable, Equatable {
    static let standardTenBandFrequencies: [Float] = [31.25, 62.5, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

    static func defaultTenBandParametricNodes() -> [ParametricEqBandModel] {
        standardTenBandFrequencies.enumerated().map { idx, freq in
            let filterType: Int32 = idx == 0 ? 1 : (idx == standardTenBandFrequencies.count - 1 ? 2 : 0)
            let q: Float = (idx == 0 || idx == standardTenBandFrequencies.count - 1) ? 0.71 : 1.41
            return ParametricEqBandModel(filterType: filterType, freqHz: freq, gainDb: 0.0, q: q)
        }
    }

    var eqEnabled: Bool = false
    var preampDb: Float = 0.0
    var eqBands: [Float] = [Float](repeating: 0.0, count: 10)
    var eqScaleDb: Float = 12.0
    var eqAutoPreamp: Bool = false
    var eqShowSpectrum: Bool = true
    var userEqPresets: [UserEqPresetModel] = []
    var parametricEqAdvanced: Bool = true
    var eqTiltDb: Float = 0.0
    var eqStrengthPercent: Float = 100.0
    var parametricBands: [ParametricEqBandModel] = DspSettingsModel.defaultTenBandParametricNodes()
    var neoverb: FurinaNeoverbModel = FurinaNeoverbModel()
    var mixAssistant: MixAssistantSettingsModel = MixAssistantSettingsModel()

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
        let decodedEqBands = try c.decodeIfPresent([Float].self, forKey: .eqBands) ?? [Float](repeating: 0.0, count: 10)
        eqBands = decodedEqBands.count == 10 ? decodedEqBands : [Float](repeating: 0.0, count: 10)
        eqScaleDb = try c.decodeIfPresent(Float.self, forKey: .eqScaleDb) ?? 12.0
        eqAutoPreamp = try c.decodeIfPresent(Bool.self, forKey: .eqAutoPreamp) ?? false
        eqShowSpectrum = try c.decodeIfPresent(Bool.self, forKey: .eqShowSpectrum) ?? true
        userEqPresets = try c.decodeIfPresent([UserEqPresetModel].self, forKey: .userEqPresets) ?? []
        parametricEqAdvanced = try c.decodeIfPresent(Bool.self, forKey: .parametricEqAdvanced) ?? true
        eqTiltDb = try c.decodeIfPresent(Float.self, forKey: .eqTiltDb) ?? 0.0
        eqStrengthPercent = try c.decodeIfPresent(Float.self, forKey: .eqStrengthPercent) ?? 100.0
        let decodedParametric = try c.decodeIfPresent([ParametricEqBandModel].self, forKey: .parametricBands)
        parametricBands = (decodedParametric?.isEmpty == false) ? decodedParametric! : Self.defaultTenBandParametricNodes()
        neoverb = try c.decodeIfPresent(FurinaNeoverbModel.self, forKey: .neoverb) ?? FurinaNeoverbModel()
        mixAssistant = try c.decodeIfPresent(MixAssistantSettingsModel.self, forKey: .mixAssistant) ?? MixAssistantSettingsModel()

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

enum PlaybackLoopMode: String, CaseIterable, Codable, Identifiable {
    case sequential
    case listLoop
    case singleLoop
    case shuffle

    var id: String { rawValue }

    var sfSymbol: String {
        switch self {
        case .sequential: return "arrow.right.to.line"
        case .listLoop: return "repeat"
        case .singleLoop: return "repeat.1"
        case .shuffle: return "shuffle"
        }
    }

    var localizedTitle: String {
        switch self {
        case .sequential: return Loc.t("队列播放", "Queue Play")
        case .listLoop: return Loc.t("循环播放", "Loop All")
        case .singleLoop: return Loc.t("单曲循环", "Repeat One")
        case .shuffle: return Loc.t("随机播放", "Shuffle")
        }
    }

    var localizedDescription: String {
        switch self {
        case .sequential: return Loc.t("按播放队列顺序播放至末尾停止", "Play tracks in queue order and stop at the end")
        case .listLoop: return Loc.t("循环播放当前播放队列中的所有曲目", "Repeat all tracks in the current playback queue")
        case .singleLoop: return Loc.t("单曲无限循环播放当前曲目", "Repeat the current track continuously")
        case .shuffle: return Loc.t("随机打乱顺序播放队列曲目", "Play tracks in a randomized order")
        }
    }

    var nextMode: PlaybackLoopMode {
        switch self {
        case .sequential: return .listLoop
        case .listLoop: return .singleLoop
        case .singleLoop: return .shuffle
        case .shuffle: return .sequential
        }
    }
}

enum AppAppearanceMode: String, CaseIterable, Codable, Identifiable {
    case auto
    case dark
    case light

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .auto: return Loc.t("跟随系统", "Auto")
        case .dark: return Loc.t("深色模式", "Dark")
        case .light: return Loc.t("浅色模式", "Light")
        }
    }

    var localizedDescription: String {
        switch self {
        case .auto: return Loc.t("自动跟随 macOS 系统外观切换深浅色", "Follow macOS system appearance automatically")
        case .dark: return Loc.t("始终使用深色外观界面", "Always use Dark appearance")
        case .light: return Loc.t("始终使用浅色外观界面", "Always use Light appearance")
        }
    }

    var sfSymbol: String {
        switch self {
        case .auto: return "circle.lefthalf.filled"
        case .dark: return "moon.stars.fill"
        case .light: return "sun.max.fill"
        }
    }

    var nextMode: AppAppearanceMode {
        switch self {
        case .auto: return .dark
        case .dark: return .light
        case .light: return .auto
        }
    }
}

struct WindowFrameRecord: Codable, Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    var isZoomed: Bool = false
}

enum WallpaperKind: String, CaseIterable, Codable, Identifiable {
    case none
    case image
    case video

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .none: return Loc.t("默认液态玻璃", "Default Liquid Glass")
        case .image: return Loc.t("静态图片壁纸", "Image Wallpaper")
        case .video: return Loc.t("动态视频壁纸", "Video Wallpaper")
        }
    }

    var localizedDescription: String {
        switch self {
        case .none: return Loc.t("使用原生透明液态玻璃背景", "Use native translucent Liquid Glass backdrop")
        case .image: return Loc.t("使用自定义静态图片作为窗口壁纸", "Use a custom static image as window backdrop")
        case .video: return Loc.t("使用循环动态视频作为窗口壁纸", "Use a looping video as window backdrop")
        }
    }
}

enum DesktopLyricsLineMode: String, CaseIterable, Codable, Identifiable {
    case double
    case single

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .double: return Loc.t("双行轮播 (ECHO)", "Double Line")
        case .single: return Loc.t("单行专注", "Single Line")
        }
    }

    var localizedDescription: String {
        switch self {
        case .double: return Loc.t("左右交替显示当前句与下一句歌词", "Alternate current and next lyric lines")
        case .single: return Loc.t("居中聚焦显示当前单行歌词", "Center-focused single active lyric line")
        }
    }
}

enum DesktopLyricsColorMode: String, CaseIterable, Codable, Identifiable {
    case gradient
    case solid
    case theme

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .gradient: return Loc.t("炫彩渐变", "Gradient")
        case .solid: return Loc.t("纯色高亮", "Solid Color")
        case .theme: return Loc.t("系统主题色", "Accent Theme")
        }
    }

    var localizedDescription: String {
        switch self {
        case .gradient: return Loc.t("使用双色渐变高亮已唱歌词", "Two-tone gradient sweep for played lyrics")
        case .solid: return Loc.t("使用单一高亮色渲染已唱歌词", "Single highlight color for played lyrics")
        case .theme: return Loc.t("跟随 macOS 系统强调色渲染", "Match macOS system accent color")
        }
    }
}

enum SearchMatchMode: String, CaseIterable, Codable, Identifiable {
    case fuzzy
    case exact

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .fuzzy: return Loc.t("模糊搜索", "Fuzzy")
        case .exact: return Loc.t("精确搜索", "Exact")
        }
    }

    var localizedDescription: String {
        switch self {
        case .fuzzy: return Loc.t("支持多关键词与子序列模糊匹配", "Supports multi-keyword and subsequence matching")
        case .exact: return Loc.t("仅匹配完全一致的曲名、歌手或专辑", "Matches exact title, artist, or album only")
        }
    }
}

struct LibraryImportSummary: Equatable {
    var totalDiscovered: Int = 0
    var importedCount: Int = 0
    var updatedCount: Int = 0
    var duplicateSkippedCount: Int = 0
    var elapsedSeconds: Double = 0.0
    var completedAt: Date = Date()
}

struct LibraryIntegrityReport {
    var totalTracks: Int = 0
    var healthyCount: Int = 0
    var missingFiles: [TrackItem] = []
    var duplicateTracks: [TrackItem] = []
    var missingMetadataCount: Int = 0
    var missingArtworkCount: Int = 0
    var missingLyricsCount: Int = 0
    var checkedAt: Date = Date()

    var hasCleanableIssues: Bool {
        !missingFiles.isEmpty || !duplicateTracks.isEmpty
    }
}

struct OnlineEnrichProgress: Equatable {
    var isRunning: Bool = false
    var processed: Int = 0
    var total: Int = 0
    var enrichedArtworkCount: Int = 0
    var enrichedMetadataCount: Int = 0
    var enrichedLyricsCount: Int = 0
    var currentTrackTitle: String = ""
}

struct DesktopLyricsSettingsModel: Codable, Equatable {
    var enabled: Bool = false
    var locked: Bool = false
    var fontFamily: String = ""
    var fontSize: Double = 34.0
    var secondaryFontSize: Double = 18.0
    var colorMode: DesktopLyricsColorMode = .gradient
    var playedColorHex: String = "#38BDF8"
    var gradientEndColorHex: String = "#EC4899"
    var unplayedColorHex: String = "#E5E7EB"
    var secondaryColorHex: String = "#CBD5E1"
    var strokeEnabled: Bool = true
    var strokeColorHex: String = "#0F172A"
    var strokeWidth: Double = 2.0
    var shadowEnabled: Bool = true
    var shadowRadius: Double = 8.0
    var lineSpacing: Double = 8.0
    var opacity: Double = 0.96
    var lineMode: DesktopLyricsLineMode = .double
    var showTranslation: Bool = true
    var showRomaji: Bool = true
    var wordByWordEnabled: Bool = true
    var autoOnlineMatchEnabled: Bool = true
    var savedFrame: WindowFrameRecord? = nil

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        locked = try c.decodeIfPresent(Bool.self, forKey: .locked) ?? false
        fontFamily = try c.decodeIfPresent(String.self, forKey: .fontFamily) ?? ""
        fontSize = min(max(try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? 34.0, 18.0), 68.0)
        secondaryFontSize = min(max(try c.decodeIfPresent(Double.self, forKey: .secondaryFontSize) ?? 18.0, 11.0), 36.0)
        colorMode = try c.decodeIfPresent(DesktopLyricsColorMode.self, forKey: .colorMode) ?? .gradient
        playedColorHex = try c.decodeIfPresent(String.self, forKey: .playedColorHex) ?? "#38BDF8"
        gradientEndColorHex = try c.decodeIfPresent(String.self, forKey: .gradientEndColorHex) ?? "#EC4899"
        unplayedColorHex = try c.decodeIfPresent(String.self, forKey: .unplayedColorHex) ?? "#E5E7EB"
        secondaryColorHex = try c.decodeIfPresent(String.self, forKey: .secondaryColorHex) ?? "#CBD5E1"
        strokeEnabled = try c.decodeIfPresent(Bool.self, forKey: .strokeEnabled) ?? true
        strokeColorHex = try c.decodeIfPresent(String.self, forKey: .strokeColorHex) ?? "#0F172A"
        strokeWidth = min(max(try c.decodeIfPresent(Double.self, forKey: .strokeWidth) ?? 2.0, 0.5), 6.0)
        shadowEnabled = try c.decodeIfPresent(Bool.self, forKey: .shadowEnabled) ?? true
        shadowRadius = min(max(try c.decodeIfPresent(Double.self, forKey: .shadowRadius) ?? 8.0, 0.0), 20.0)
        lineSpacing = min(max(try c.decodeIfPresent(Double.self, forKey: .lineSpacing) ?? 8.0, 0.0), 32.0)
        opacity = min(max(try c.decodeIfPresent(Double.self, forKey: .opacity) ?? 0.96, 0.25), 1.0)
        lineMode = try c.decodeIfPresent(DesktopLyricsLineMode.self, forKey: .lineMode) ?? .double
        showTranslation = try c.decodeIfPresent(Bool.self, forKey: .showTranslation) ?? true
        showRomaji = try c.decodeIfPresent(Bool.self, forKey: .showRomaji) ?? true
        wordByWordEnabled = try c.decodeIfPresent(Bool.self, forKey: .wordByWordEnabled) ?? true
        autoOnlineMatchEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoOnlineMatchEnabled) ?? true
        savedFrame = try c.decodeIfPresent(WindowFrameRecord.self, forKey: .savedFrame)
    }
}

struct AppSettingsModel: Codable {
    var language: String = "zh-CN"
    var preferLiquidGlass: Bool = true
    var appearanceMode: AppAppearanceMode = .dark
    var uiScale: Double = 1.0
    var uiFontFamily: String = ""
    var uiFontSizeOffset: Double = 0.0
    var uiFontBold: Bool = false
    var uiCustomTextColorHex: String = ""
    var wallpaperKind: WallpaperKind = .none
    var wallpaperPath: String = ""
    var wallpaperOpacity: Double = 0.65
    var wallpaperBlur: Double = 8.0
    var wallpaperDimming: Double = 0.30
    var rememberWindowState: Bool = true
    var savedWindowFrame: WindowFrameRecord? = nil
    var outputMode: MacOutputMode = .coreAudioShared
    var selectedDeviceID: UInt32 = 0
    var volume: Float = 0.85
    var volumeLocked: Bool = false
    var playbackRate: Float = 1.0
    var pitchSemitones: Float = 0.0
    var crossfadeEnabled: Bool = false
    var crossfadeSeconds: Float = 0.80
    var keepAwakeDuringPlayback: Bool = true
    var processProtectionEnabled: Bool = true
    var playbackMode: PlaybackLoopMode = .listLoop
    var desktopLyrics: DesktopLyricsSettingsModel = DesktopLyricsSettingsModel()
    var audiometry: AudiometryProfileModel = AudiometryProfileModel()
    var desktopPet: DesktopPetSettingsModel = DesktopPetSettingsModel()
    var deduplicateOnImport: Bool = true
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
        appearanceMode = try c.decodeIfPresent(AppAppearanceMode.self, forKey: .appearanceMode) ?? .dark
        let decodedScale = try c.decodeIfPresent(Double.self, forKey: .uiScale) ?? 1.0
        uiScale = min(max(decodedScale, 0.80), 1.35)
        uiFontFamily = try c.decodeIfPresent(String.self, forKey: .uiFontFamily) ?? ""
        uiFontSizeOffset = min(max(try c.decodeIfPresent(Double.self, forKey: .uiFontSizeOffset) ?? 0.0, -3.0), 6.0)
        uiFontBold = try c.decodeIfPresent(Bool.self, forKey: .uiFontBold) ?? false
        uiCustomTextColorHex = try c.decodeIfPresent(String.self, forKey: .uiCustomTextColorHex) ?? ""
        wallpaperKind = try c.decodeIfPresent(WallpaperKind.self, forKey: .wallpaperKind) ?? .none
        wallpaperPath = try c.decodeIfPresent(String.self, forKey: .wallpaperPath) ?? ""
        wallpaperOpacity = min(max(try c.decodeIfPresent(Double.self, forKey: .wallpaperOpacity) ?? 0.65, 0.1), 1.0)
        wallpaperBlur = min(max(try c.decodeIfPresent(Double.self, forKey: .wallpaperBlur) ?? 8.0, 0.0), 40.0)
        wallpaperDimming = min(max(try c.decodeIfPresent(Double.self, forKey: .wallpaperDimming) ?? 0.30, 0.0), 0.85)
        rememberWindowState = try c.decodeIfPresent(Bool.self, forKey: .rememberWindowState) ?? true
        savedWindowFrame = try c.decodeIfPresent(WindowFrameRecord.self, forKey: .savedWindowFrame)
        outputMode = try c.decodeIfPresent(MacOutputMode.self, forKey: .outputMode) ?? .coreAudioShared
        selectedDeviceID = try c.decodeIfPresent(UInt32.self, forKey: .selectedDeviceID) ?? 0
        volume = try c.decodeIfPresent(Float.self, forKey: .volume) ?? 0.85
        volumeLocked = try c.decodeIfPresent(Bool.self, forKey: .volumeLocked) ?? false
        playbackRate = min(max(try c.decodeIfPresent(Float.self, forKey: .playbackRate) ?? 1.0, 0.5), 2.0)
        pitchSemitones = min(max(try c.decodeIfPresent(Float.self, forKey: .pitchSemitones) ?? 0.0, -12.0), 12.0)
        crossfadeEnabled = try c.decodeIfPresent(Bool.self, forKey: .crossfadeEnabled) ?? false
        crossfadeSeconds = min(max(try c.decodeIfPresent(Float.self, forKey: .crossfadeSeconds) ?? 0.80, 0.15), 4.0)
        keepAwakeDuringPlayback = try c.decodeIfPresent(Bool.self, forKey: .keepAwakeDuringPlayback) ?? true
        processProtectionEnabled = try c.decodeIfPresent(Bool.self, forKey: .processProtectionEnabled) ?? true
        playbackMode = try c.decodeIfPresent(PlaybackLoopMode.self, forKey: .playbackMode) ?? .listLoop
        desktopLyrics = try c.decodeIfPresent(DesktopLyricsSettingsModel.self, forKey: .desktopLyrics) ?? DesktopLyricsSettingsModel()
        audiometry = try c.decodeIfPresent(AudiometryProfileModel.self, forKey: .audiometry) ?? AudiometryProfileModel()
        desktopPet = try c.decodeIfPresent(DesktopPetSettingsModel.self, forKey: .desktopPet) ?? DesktopPetSettingsModel()
        deduplicateOnImport = try c.decodeIfPresent(Bool.self, forKey: .deduplicateOnImport) ?? true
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
