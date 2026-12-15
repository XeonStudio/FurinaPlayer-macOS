import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Public State & Parameter Models (Self-Contained for Wave 1 / Wave 2 Wiring)

public enum NeoverbTail1Flavor: String, CaseIterable, Codable, Hashable, Identifiable {
    case plate = "Plate"
    case room = "Room"
    case mediumChamber = "M. Chamber"

    public var id: String { rawValue }

    public var localizedTitle: String {
        switch self {
        case .plate: return Loc.t("板式", "Plate")
        case .room: return Loc.t("房间", "Room")
        case .mediumChamber: return Loc.t("中腔", "M. Chamber")
        }
    }

    public var shortTitle: String { localizedTitle }

    public func stepped(by delta: Int) -> NeoverbTail1Flavor {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .plate }
        let next = (idx + delta + all.count) % all.count
        return all[next]
    }
}

public enum NeoverbTail2Flavor: String, CaseIterable, Codable, Hashable, Identifiable {
    case hall = "Hall"
    case largeChamber = "L. Chamber"

    public var id: String { rawValue }

    public var localizedTitle: String {
        switch self {
        case .hall: return Loc.t("大厅", "Hall")
        case .largeChamber: return Loc.t("大腔", "L. Chamber")
        }
    }

    public var shortTitle: String { localizedTitle }

    public func stepped(by delta: Int) -> NeoverbTail2Flavor {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .hall }
        let next = (idx + delta + all.count) % all.count
        return all[next]
    }
}

public enum NeoverbModMode: String, CaseIterable, Codable, Hashable, Identifiable {
    case sine = "Sine"
    case random = "Random"

    public var id: String { rawValue }

    public var localizedTitle: String {
        switch self {
        case .sine: return Loc.t("正弦", "Sine")
        case .random: return Loc.t("随机", "Random")
        }
    }
}

public enum NeoverbEqShape: String, CaseIterable, Codable, Hashable, Identifiable {
    case lowShelf = "Low Shelf"
    case highPass = "High Pass"
    case bell = "Bell"
    case highShelf = "High Shelf"
    case lowPass = "Low Pass"

    public var id: String { rawValue }

    public var localizedTitle: String {
        switch self {
        case .lowShelf: return Loc.t("低架", "Low Shelf")
        case .highPass: return Loc.t("高通", "High Pass")
        case .bell: return Loc.t("钟形", "Bell")
        case .highShelf: return Loc.t("高架", "High Shelf")
        case .lowPass: return Loc.t("低通", "Low Pass")
        }
    }

    public var shortName: String {
        switch self {
        case .lowShelf: return "LS"
        case .highPass: return "HP"
        case .bell: return "Bell"
        case .highShelf: return "HS"
        case .lowPass: return "LP"
        }
    }

    public var supportsGain: Bool {
        switch self {
        case .lowShelf, .bell, .highShelf: return true
        case .highPass, .lowPass: return false
        }
    }
}

public enum NeoverbEqTab: String, CaseIterable, Codable, Hashable, Identifiable {
    case preEq = "Pre EQ"
    case reverbEq = "Reverb EQ"

    public var id: String { rawValue }

    public var localizedTitle: String {
        switch self {
        case .preEq: return Loc.t("前置 EQ", "Pre EQ")
        case .reverbEq: return Loc.t("混响 EQ", "Reverb EQ")
        }
    }
}

public enum NeoverbAssistantStyle: String, CaseIterable, Codable, Hashable, Identifiable {
    case clean = "Clean"
    case dark = "Dark"
    case bright = "Bright"

    public var id: String { rawValue }

    public var localizedTitle: String {
        switch self {
        case .clean: return Loc.t("清澈", "Clean")
        case .dark: return Loc.t("暗调", "Dark")
        case .bright: return Loc.t("明亮", "Bright")
        }
    }
}

public enum NeoverbAssistantSize: String, CaseIterable, Codable, Hashable, Identifiable {
    case tight = "Tight"
    case small = "Small"
    case medium = "Medium"
    case large = "Large"
    case ambient = "Ambient"

    public var id: String { rawValue }

    public var localizedTitle: String {
        switch self {
        case .tight: return Loc.t("紧凑", "Tight")
        case .small: return Loc.t("小型", "Small")
        case .medium: return Loc.t("中型", "Medium")
        case .large: return Loc.t("大型", "Large")
        case .ambient: return Loc.t("氛围", "Ambient")
        }
    }
}

public struct NeoverbEqBandParams: Codable, Hashable, Identifiable {
    public var id: Int
    public var enabled: Bool
    public var shape: NeoverbEqShape
    public var freqHz: Double
    public var gainDb: Double
    public var q: Double

    public init(
        id: Int,
        enabled: Bool = true,
        shape: NeoverbEqShape,
        freqHz: Double,
        gainDb: Double = 0.0,
        q: Double = 0.71
    ) {
        self.id = id
        self.enabled = enabled
        self.shape = shape
        self.freqHz = freqHz
        self.gainDb = gainDb
        self.q = q
    }

    public static var defaultPreEqBands: [NeoverbEqBandParams] {
        [
            NeoverbEqBandParams(id: 0, enabled: true, shape: .highPass, freqHz: 95.0, gainDb: 0.0, q: 0.71),
            NeoverbEqBandParams(id: 1, enabled: true, shape: .bell, freqHz: 420.0, gainDb: -1.8, q: 1.15),
            NeoverbEqBandParams(id: 2, enabled: true, shape: .lowPass, freqHz: 11500.0, gainDb: 0.0, q: 0.71)
        ]
    }

    public static var defaultReverbEqBands: [NeoverbEqBandParams] {
        [
            NeoverbEqBandParams(id: 0, enabled: true, shape: .lowShelf, freqHz: 180.0, gainDb: -2.5, q: 0.71),
            NeoverbEqBandParams(id: 1, enabled: true, shape: .bell, freqHz: 2400.0, gainDb: 1.2, q: 1.00),
            NeoverbEqBandParams(id: 2, enabled: true, shape: .highShelf, freqHz: 7500.0, gainDb: -1.5, q: 0.71)
        ]
    }
}

public struct NeoverbUiParams: Codable, Hashable {
    public var enabled: Bool
    public var presetName: String

    // Blend Triangle Coordinates (blendX: 0=Plate .. 1=Hall, blendY: 0=Bottom Edge .. 1=Reflections Apex)
    public var blendX: Double
    public var blendY: Double

    // Engine 1: Reflections (Early Reflections)
    public var reflectionsSpace: Double      // 0..100
    public var reflectionsTimeMs: Double     // 5..80 ms
    public var reflectionsSize: Double       // 1..20
    public var reflectionsDiffusion: Double  // 0..100 %
    public var reflectionsAngle: Double      // 0..100 %
    public var reflectionsLowpassHz: Double  // 500..20000 Hz

    // Engine 2: Tail-1 (Plate / Room / M. Chamber)
    public var plateFlavor: NeoverbTail1Flavor
    public var plateSpaceSec: Double         // 0.2..6.0 s
    public var plateTempoSync: Bool
    public var plateTimeSec: Double          // 0.2..6.0 s
    public var plateSize: Double             // 1..20
    public var plateDiffusion: Double        // 0..100 %
    public var plateAttack: Double           // 0..100 %
    public var plateCrossoverHz: Double      // 100..2000 Hz
    public var plateDampingHz: Double        // 500..20000 Hz

    // Engine 3: Tail-2 (Hall / L. Chamber)
    public var hallFlavor: NeoverbTail2Flavor
    public var hallSpaceSec: Double          // 0.4..12.0 s
    public var hallTempoSync: Bool
    public var hallTimeSec: Double           // 0.4..12.0 s
    public var hallSize: Double              // 1..30
    public var hallDiffusion: Double         // 0..100 %
    public var hallAttack: Double            // 0..100 %
    public var hallCrossoverHz: Double       // 100..2000 Hz
    public var hallDampingHz: Double         // 500..20000 Hz

    // Right Column: Modulation & Global Output
    public var modMode: NeoverbModMode
    public var modRateHz: Double             // 0.05..5.0 Hz
    public var modDepth: Double              // 0..100 %
    public var preDelayMs: Double            // 0..250 ms
    public var smooth: Double                // 0..100 %
    public var dryWet: Double                // 0..100 %
    public var outputLevelDb: Double         // -24..+6 dB

    // Pre EQ / Reverb EQ
    public var preEqEnabled: Bool
    public var reverbEqEnabled: Bool
    public var preEqBands: [NeoverbEqBandParams]
    public var reverbEqBands: [NeoverbEqBandParams]
    public var eqAmount: Double              // 0..100 %
    public var unmaskEnabled: Bool

    public init(
        enabled: Bool = true,
        presetName: String? = nil,
        blendX: Double = 0.50,
        blendY: Double = 0.34,
        reflectionsSpace: Double = 45.0,
        reflectionsTimeMs: Double = 24.0,
        reflectionsSize: Double = 8.0,
        reflectionsDiffusion: Double = 62.0,
        reflectionsAngle: Double = 50.0,
        reflectionsLowpassHz: Double = 8500.0,
        plateFlavor: NeoverbTail1Flavor = .plate,
        plateSpaceSec: Double = 1.65,
        plateTempoSync: Bool = false,
        plateTimeSec: Double = 1.65,
        plateSize: Double = 10.0,
        plateDiffusion: Double = 74.0,
        plateAttack: Double = 18.0,
        plateCrossoverHz: Double = 480.0,
        plateDampingHz: Double = 6800.0,
        hallFlavor: NeoverbTail2Flavor = .hall,
        hallSpaceSec: Double = 2.80,
        hallTempoSync: Bool = false,
        hallTimeSec: Double = 2.80,
        hallSize: Double = 16.0,
        hallDiffusion: Double = 82.0,
        hallAttack: Double = 32.0,
        hallCrossoverHz: Double = 420.0,
        hallDampingHz: Double = 5400.0,
        modMode: NeoverbModMode = .sine,
        modRateHz: Double = 0.65,
        modDepth: Double = 28.0,
        preDelayMs: Double = 18.0,
        smooth: Double = 25.0,
        dryWet: Double = 22.0,
        outputLevelDb: Double = 0.0,
        preEqEnabled: Bool = true,
        reverbEqEnabled: Bool = true,
        preEqBands: [NeoverbEqBandParams] = NeoverbEqBandParams.defaultPreEqBands,
        reverbEqBands: [NeoverbEqBandParams] = NeoverbEqBandParams.defaultReverbEqBands,
        eqAmount: Double = 100.0,
        unmaskEnabled: Bool = false
    ) {
        self.enabled = enabled
        self.presetName = presetName ?? Loc.t("Neoverb 默认平衡", "Neoverb Balanced")
        self.blendX = blendX
        self.blendY = blendY
        self.reflectionsSpace = reflectionsSpace
        self.reflectionsTimeMs = reflectionsTimeMs
        self.reflectionsSize = reflectionsSize
        self.reflectionsDiffusion = reflectionsDiffusion
        self.reflectionsAngle = reflectionsAngle
        self.reflectionsLowpassHz = reflectionsLowpassHz
        self.plateFlavor = plateFlavor
        self.plateSpaceSec = plateSpaceSec
        self.plateTempoSync = plateTempoSync
        self.plateTimeSec = plateTimeSec
        self.plateSize = plateSize
        self.plateDiffusion = plateDiffusion
        self.plateAttack = plateAttack
        self.plateCrossoverHz = plateCrossoverHz
        self.plateDampingHz = plateDampingHz
        self.hallFlavor = hallFlavor
        self.hallSpaceSec = hallSpaceSec
        self.hallTempoSync = hallTempoSync
        self.hallTimeSec = hallTimeSec
        self.hallSize = hallSize
        self.hallDiffusion = hallDiffusion
        self.hallAttack = hallAttack
        self.hallCrossoverHz = hallCrossoverHz
        self.hallDampingHz = hallDampingHz
        self.modMode = modMode
        self.modRateHz = modRateHz
        self.modDepth = modDepth
        self.preDelayMs = preDelayMs
        self.smooth = smooth
        self.dryWet = dryWet
        self.outputLevelDb = outputLevelDb
        self.preEqEnabled = preEqEnabled
        self.reverbEqEnabled = reverbEqEnabled
        self.preEqBands = preEqBands
        self.reverbEqBands = reverbEqBands
        self.eqAmount = eqAmount
        self.unmaskEnabled = unmaskEnabled
    }

    public static let defaultBalanced = NeoverbUiParams()

    /// Normalized barycentric weights `(reflections, tail1, tail2)` summing to 1.0.
    public var blendWeights: (reflections: Double, tail1: Double, tail2: Double) {
        let clamped = NeoverbBlendGeometry.clampInsideTriangle(x: blendX, y: blendY)
        return NeoverbBlendGeometry.barycentricWeights(x: clamped.x, y: clamped.y)
    }

    /// Ensures EQ arrays always contain exactly 3 bands.
    public mutating func normalizeEqBands() {
        if preEqBands.count != 3 {
            preEqBands = NeoverbEqBandParams.defaultPreEqBands
        }
        if reverbEqBands.count != 3 {
            reverbEqBands = NeoverbEqBandParams.defaultReverbEqBands
        }
    }
}

public struct NeoverbUiPresetItem: Identifiable, Hashable {
    public let id: String
    public let name: String
    public let category: String
    public let params: NeoverbUiParams

    public init(id: String, name: String, category: String, params: NeoverbUiParams) {
        self.id = id
        self.name = name
        self.category = category
        self.params = params
    }

    /// Default balanced + 18 curated studio presets (19 total).
    public static func localizedPresetName(_ raw: String) -> String {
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

    public static let allPresets: [NeoverbUiPresetItem] = [
        NeoverbUiPresetItem(
            id: "default_balanced",
            name: Loc.t("Neoverb 默认平衡", "Neoverb Balanced"),
            category: "Default",
            params: .defaultBalanced
        ),
        NeoverbUiPresetItem(
            id: "clear_vocal_plate",
            name: "Clear Vocal Plate",
            category: "Vocal",
            params: NeoverbUiParams(
                presetName: "Clear Vocal Plate",
                blendX: 0.24, blendY: 0.26,
                reflectionsSpace: 38, reflectionsTimeMs: 18, reflectionsSize: 6.5, reflectionsDiffusion: 68, reflectionsAngle: 45, reflectionsLowpassHz: 11200,
                plateFlavor: .plate, plateSpaceSec: 1.85, plateTimeSec: 1.85, plateSize: 11.5, plateDiffusion: 84, plateAttack: 12, plateCrossoverHz: 520, plateDampingHz: 9400,
                hallFlavor: .hall, hallSpaceSec: 2.20, hallTimeSec: 2.20, hallSize: 14.0, hallDiffusion: 76, hallAttack: 28, hallCrossoverHz: 460, hallDampingHz: 6200,
                modMode: .sine, modRateHz: 0.72, modDepth: 32, preDelayMs: 28, smooth: 30, dryWet: 19, outputLevelDb: 0.0,
                preEqEnabled: true, reverbEqEnabled: true,
                preEqBands: [
                    NeoverbEqBandParams(id: 0, shape: .highPass, freqHz: 140, gainDb: 0, q: 0.71),
                    NeoverbEqBandParams(id: 1, shape: .bell, freqHz: 360, gainDb: -2.8, q: 1.3),
                    NeoverbEqBandParams(id: 2, shape: .highShelf, freqHz: 6800, gainDb: 2.2, q: 0.71)
                ],
                reverbEqBands: [
                    NeoverbEqBandParams(id: 0, shape: .lowShelf, freqHz: 220, gainDb: -3.2, q: 0.71),
                    NeoverbEqBandParams(id: 1, shape: .bell, freqHz: 3200, gainDb: 1.6, q: 1.1),
                    NeoverbEqBandParams(id: 2, shape: .lowPass, freqHz: 11000, gainDb: 0, q: 0.71)
                ],
                eqAmount: 100, unmaskEnabled: true
            )
        ),
        NeoverbUiPresetItem(
            id: "warm_vocal_hall",
            name: "Warm Vocal Hall",
            category: "Vocal",
            params: NeoverbUiParams(
                presetName: "Warm Vocal Hall",
                blendX: 0.72, blendY: 0.24,
                reflectionsSpace: 42, reflectionsTimeMs: 26, reflectionsSize: 9.0, reflectionsDiffusion: 64, reflectionsAngle: 52, reflectionsLowpassHz: 7200,
                plateFlavor: .mediumChamber, plateSpaceSec: 1.60, plateTimeSec: 1.60, plateSize: 9.5, plateDiffusion: 74, plateAttack: 22, plateCrossoverHz: 420, plateDampingHz: 5600,
                hallFlavor: .hall, hallSpaceSec: 2.95, hallTimeSec: 2.95, hallSize: 18.0, hallDiffusion: 86, hallAttack: 36, hallCrossoverHz: 380, hallDampingHz: 4800,
                modMode: .sine, modRateHz: 0.48, modDepth: 26, preDelayMs: 34, smooth: 42, dryWet: 24, outputLevelDb: 0.0,
                preEqEnabled: true, reverbEqEnabled: true,
                preEqBands: [
                    NeoverbEqBandParams(id: 0, shape: .highPass, freqHz: 120, gainDb: 0, q: 0.71),
                    NeoverbEqBandParams(id: 1, shape: .bell, freqHz: 280, gainDb: -2.0, q: 1.1),
                    NeoverbEqBandParams(id: 2, shape: .lowPass, freqHz: 8600, gainDb: 0, q: 0.71)
                ],
                reverbEqBands: [
                    NeoverbEqBandParams(id: 0, shape: .lowShelf, freqHz: 200, gainDb: -1.8, q: 0.71),
                    NeoverbEqBandParams(id: 1, shape: .bell, freqHz: 1500, gainDb: 1.0, q: 0.9),
                    NeoverbEqBandParams(id: 2, shape: .highShelf, freqHz: 5200, gainDb: -2.6, q: 0.71)
                ],
                eqAmount: 95, unmaskEnabled: true
            )
        ),
        NeoverbUiPresetItem(
            id: "intimate_studio_booth",
            name: "Intimate Studio Booth",
            category: "Vocal",
            params: NeoverbUiParams(
                presetName: "Intimate Studio Booth",
                blendX: 0.36, blendY: 0.68,
                reflectionsSpace: 62, reflectionsTimeMs: 14, reflectionsSize: 4.2, reflectionsDiffusion: 58, reflectionsAngle: 40, reflectionsLowpassHz: 9800,
                plateFlavor: .room, plateSpaceSec: 0.68, plateTimeSec: 0.68, plateSize: 5.5, plateDiffusion: 66, plateAttack: 8, plateCrossoverHz: 440, plateDampingHz: 7800,
                hallFlavor: .largeChamber, hallSpaceSec: 0.95, hallTimeSec: 0.95, hallSize: 7.5, hallDiffusion: 70, hallAttack: 14, hallCrossoverHz: 390, hallDampingHz: 6500,
                modMode: .sine, modRateHz: 0.35, modDepth: 14, preDelayMs: 6, smooth: 18, dryWet: 15, outputLevelDb: 0.0,
                eqAmount: 85, unmaskEnabled: false
            )
        ),
        NeoverbUiPresetItem(
            id: "lush_pop_ballad",
            name: "Lush Pop Ballad",
            category: "Vocal",
            params: NeoverbUiParams(
                presetName: "Lush Pop Ballad",
                blendX: 0.56, blendY: 0.18,
                reflectionsSpace: 40, reflectionsTimeMs: 29, reflectionsSize: 10.5, reflectionsDiffusion: 76, reflectionsAngle: 55, reflectionsLowpassHz: 10400,
                plateFlavor: .plate, plateSpaceSec: 2.60, plateTimeSec: 2.60, plateSize: 14.0, plateDiffusion: 88, plateAttack: 20, plateCrossoverHz: 500, plateDampingHz: 8200,
                hallFlavor: .hall, hallSpaceSec: 4.10, hallTimeSec: 4.10, hallSize: 22.0, hallDiffusion: 92, hallAttack: 42, hallCrossoverHz: 450, hallDampingHz: 7000,
                modMode: .sine, modRateHz: 0.85, modDepth: 42, preDelayMs: 42, smooth: 48, dryWet: 28, outputLevelDb: -0.5,
                eqAmount: 100, unmaskEnabled: true
            )
        ),
        NeoverbUiPresetItem(
            id: "airy_rnb_space",
            name: "Airy R&B Space",
            category: "Vocal",
            params: NeoverbUiParams(
                presetName: "Airy R&B Space",
                blendX: 0.38, blendY: 0.30,
                reflectionsSpace: 48, reflectionsTimeMs: 22, reflectionsSize: 8.5, reflectionsDiffusion: 78, reflectionsAngle: 62, reflectionsLowpassHz: 14500,
                plateFlavor: .plate, plateSpaceSec: 2.15, plateTimeSec: 2.15, plateSize: 12.5, plateDiffusion: 85, plateAttack: 16, plateCrossoverHz: 640, plateDampingHz: 12200,
                hallFlavor: .largeChamber, hallSpaceSec: 3.10, hallTimeSec: 3.10, hallSize: 17.5, hallDiffusion: 84, hallAttack: 30, hallCrossoverHz: 580, hallDampingHz: 9800,
                modMode: .sine, modRateHz: 1.15, modDepth: 36, preDelayMs: 24, smooth: 38, dryWet: 23, outputLevelDb: 0.0,
                eqAmount: 100, unmaskEnabled: true
            )
        ),
        NeoverbUiPresetItem(
            id: "acoustic_guitar_room",
            name: "Acoustic Guitar Room",
            category: "Acoustic",
            params: NeoverbUiParams(
                presetName: "Acoustic Guitar Room",
                blendX: 0.28, blendY: 0.48,
                reflectionsSpace: 58, reflectionsTimeMs: 19, reflectionsSize: 7.2, reflectionsDiffusion: 64, reflectionsAngle: 48, reflectionsLowpassHz: 9200,
                plateFlavor: .room, plateSpaceSec: 1.15, plateTimeSec: 1.15, plateSize: 7.8, plateDiffusion: 72, plateAttack: 14, plateCrossoverHz: 360, plateDampingHz: 7400,
                hallFlavor: .largeChamber, hallSpaceSec: 1.75, hallTimeSec: 1.75, hallSize: 11.5, hallDiffusion: 76, hallAttack: 24, hallCrossoverHz: 340, hallDampingHz: 6200,
                modMode: .random, modRateHz: 0.42, modDepth: 16, preDelayMs: 12, smooth: 22, dryWet: 20, outputLevelDb: 0.0,
                eqAmount: 90, unmaskEnabled: false
            )
        ),
        NeoverbUiPresetItem(
            id: "concert_grand_hall",
            name: "Concert Grand Hall",
            category: "Acoustic",
            params: NeoverbUiParams(
                presetName: "Concert Grand Hall",
                blendX: 0.78, blendY: 0.28,
                reflectionsSpace: 52, reflectionsTimeMs: 36, reflectionsSize: 14.5, reflectionsDiffusion: 72, reflectionsAngle: 64, reflectionsLowpassHz: 8800,
                plateFlavor: .mediumChamber, plateSpaceSec: 2.05, plateTimeSec: 2.05, plateSize: 14.0, plateDiffusion: 80, plateAttack: 28, plateCrossoverHz: 320, plateDampingHz: 6400,
                hallFlavor: .hall, hallSpaceSec: 3.45, hallTimeSec: 3.45, hallSize: 24.0, hallDiffusion: 88, hallAttack: 45, hallCrossoverHz: 300, hallDampingHz: 5600,
                modMode: .sine, modRateHz: 0.32, modDepth: 22, preDelayMs: 26, smooth: 34, dryWet: 27, outputLevelDb: 0.0,
                eqAmount: 85, unmaskEnabled: false
            )
        ),
        NeoverbUiPresetItem(
            id: "string_ensemble_chamber",
            name: "String Ensemble Chamber",
            category: "Acoustic",
            params: NeoverbUiParams(
                presetName: "String Ensemble Chamber",
                blendX: 0.64, blendY: 0.22,
                reflectionsSpace: 46, reflectionsTimeMs: 32, reflectionsSize: 12.0, reflectionsDiffusion: 78, reflectionsAngle: 58, reflectionsLowpassHz: 9400,
                plateFlavor: .mediumChamber, plateSpaceSec: 2.25, plateTimeSec: 2.25, plateSize: 15.0, plateDiffusion: 84, plateAttack: 34, plateCrossoverHz: 350, plateDampingHz: 6800,
                hallFlavor: .largeChamber, hallSpaceSec: 3.60, hallTimeSec: 3.60, hallSize: 21.0, hallDiffusion: 89, hallAttack: 48, hallCrossoverHz: 320, hallDampingHz: 5900,
                modMode: .sine, modRateHz: 0.55, modDepth: 30, preDelayMs: 22, smooth: 44, dryWet: 30, outputLevelDb: -0.5,
                eqAmount: 90, unmaskEnabled: false
            )
        ),
        NeoverbUiPresetItem(
            id: "tight_drum_room",
            name: "Tight Drum Room",
            category: "Drums",
            params: NeoverbUiParams(
                presetName: "Tight Drum Room",
                blendX: 0.22, blendY: 0.54,
                reflectionsSpace: 66, reflectionsTimeMs: 16, reflectionsSize: 5.8, reflectionsDiffusion: 54, reflectionsAngle: 42, reflectionsLowpassHz: 10800,
                plateFlavor: .room, plateSpaceSec: 0.72, plateTimeSec: 0.72, plateSize: 6.2, plateDiffusion: 62, plateAttack: 4, plateCrossoverHz: 380, plateDampingHz: 8400,
                hallFlavor: .largeChamber, hallSpaceSec: 1.05, hallTimeSec: 1.05, hallSize: 8.5, hallDiffusion: 66, hallAttack: 10, hallCrossoverHz: 340, hallDampingHz: 7200,
                modMode: .random, modRateHz: 0.25, modDepth: 10, preDelayMs: 4, smooth: 12, dryWet: 18, outputLevelDb: 0.0,
                eqAmount: 95, unmaskEnabled: false
            )
        ),
        NeoverbUiPresetItem(
            id: "snare_vintage_plate",
            name: "Snare Vintage Plate",
            category: "Drums",
            params: NeoverbUiParams(
                presetName: "Snare Vintage Plate",
                blendX: 0.14, blendY: 0.16,
                reflectionsSpace: 34, reflectionsTimeMs: 14, reflectionsSize: 5.0, reflectionsDiffusion: 72, reflectionsAngle: 50, reflectionsLowpassHz: 12600,
                plateFlavor: .plate, plateSpaceSec: 1.95, plateTimeSec: 1.95, plateSize: 12.0, plateDiffusion: 90, plateAttack: 2, plateCrossoverHz: 460, plateDampingHz: 9600,
                hallFlavor: .hall, hallSpaceSec: 2.30, hallTimeSec: 2.30, hallSize: 14.0, hallDiffusion: 78, hallAttack: 18, hallCrossoverHz: 420, hallDampingHz: 6800,
                modMode: .sine, modRateHz: 0.90, modDepth: 24, preDelayMs: 16, smooth: 16, dryWet: 25, outputLevelDb: 0.0,
                eqAmount: 100, unmaskEnabled: false
            )
        ),
        NeoverbUiPresetItem(
            id: "ambient_pad_wash",
            name: "Ambient Pad Wash",
            category: "Ambient",
            params: NeoverbUiParams(
                presetName: "Ambient Pad Wash",
                blendX: 0.68, blendY: 0.12,
                reflectionsSpace: 36, reflectionsTimeMs: 44, reflectionsSize: 16.0, reflectionsDiffusion: 88, reflectionsAngle: 75, reflectionsLowpassHz: 7800,
                plateFlavor: .plate, plateSpaceSec: 4.50, plateTimeSec: 4.50, plateSize: 18.0, plateDiffusion: 94, plateAttack: 48, plateCrossoverHz: 340, plateDampingHz: 6200,
                hallFlavor: .hall, hallSpaceSec: 8.60, hallTimeSec: 8.60, hallSize: 28.0, hallDiffusion: 96, hallAttack: 65, hallCrossoverHz: 300, hallDampingHz: 5100,
                modMode: .sine, modRateHz: 0.62, modDepth: 58, preDelayMs: 48, smooth: 68, dryWet: 46, outputLevelDb: -1.5,
                eqAmount: 100, unmaskEnabled: false
            )
        ),
        NeoverbUiPresetItem(
            id: "cathedral_eternal",
            name: "Cathedral Eternal",
            category: "Space",
            params: NeoverbUiParams(
                presetName: "Cathedral Eternal",
                blendX: 0.84, blendY: 0.14,
                reflectionsSpace: 48, reflectionsTimeMs: 56, reflectionsSize: 19.0, reflectionsDiffusion: 84, reflectionsAngle: 72, reflectionsLowpassHz: 6800,
                plateFlavor: .mediumChamber, plateSpaceSec: 4.20, plateTimeSec: 4.20, plateSize: 18.5, plateDiffusion: 88, plateAttack: 52, plateCrossoverHz: 280, plateDampingHz: 5200,
                hallFlavor: .hall, hallSpaceSec: 10.40, hallTimeSec: 10.40, hallSize: 30.0, hallDiffusion: 95, hallAttack: 70, hallCrossoverHz: 260, hallDampingHz: 4200,
                modMode: .random, modRateHz: 0.38, modDepth: 46, preDelayMs: 55, smooth: 62, dryWet: 38, outputLevelDb: -1.0,
                eqAmount: 95, unmaskEnabled: false
            )
        ),
        NeoverbUiPresetItem(
            id: "jazz_club_small_room",
            name: "Jazz Club Small Room",
            category: "Space",
            params: NeoverbUiParams(
                presetName: "Jazz Club Small Room",
                blendX: 0.34, blendY: 0.44,
                reflectionsSpace: 56, reflectionsTimeMs: 21, reflectionsSize: 7.5, reflectionsDiffusion: 62, reflectionsAngle: 46, reflectionsLowpassHz: 7600,
                plateFlavor: .room, plateSpaceSec: 1.05, plateTimeSec: 1.05, plateSize: 7.2, plateDiffusion: 70, plateAttack: 14, plateCrossoverHz: 360, plateDampingHz: 5800,
                hallFlavor: .largeChamber, hallSpaceSec: 1.45, hallTimeSec: 1.45, hallSize: 10.5, hallDiffusion: 74, hallAttack: 22, hallCrossoverHz: 320, hallDampingHz: 4900,
                modMode: .random, modRateHz: 0.30, modDepth: 15, preDelayMs: 14, smooth: 28, dryWet: 21, outputLevelDb: 0.0,
                eqAmount: 85, unmaskEnabled: false
            )
        ),
        NeoverbUiPresetItem(
            id: "lofi_dark_tape",
            name: "Lo-Fi Dark Tape",
            category: "Creative",
            params: NeoverbUiParams(
                presetName: "Lo-Fi Dark Tape",
                blendX: 0.46, blendY: 0.28,
                reflectionsSpace: 42, reflectionsTimeMs: 28, reflectionsSize: 8.8, reflectionsDiffusion: 58, reflectionsAngle: 38, reflectionsLowpassHz: 3600,
                plateFlavor: .plate, plateSpaceSec: 1.90, plateTimeSec: 1.90, plateSize: 9.8, plateDiffusion: 68, plateAttack: 24, plateCrossoverHz: 260, plateDampingHz: 3100,
                hallFlavor: .largeChamber, hallSpaceSec: 2.75, hallTimeSec: 2.75, hallSize: 14.5, hallDiffusion: 72, hallAttack: 34, hallCrossoverHz: 240, hallDampingHz: 2600,
                modMode: .random, modRateHz: 1.45, modDepth: 64, preDelayMs: 20, smooth: 52, dryWet: 32, outputLevelDb: -0.5,
                preEqEnabled: true, reverbEqEnabled: true,
                preEqBands: [
                    NeoverbEqBandParams(id: 0, shape: .highPass, freqHz: 240, gainDb: 0, q: 0.8),
                    NeoverbEqBandParams(id: 1, shape: .bell, freqHz: 950, gainDb: 2.0, q: 1.2),
                    NeoverbEqBandParams(id: 2, shape: .lowPass, freqHz: 3800, gainDb: 0, q: 0.71)
                ],
                reverbEqBands: [
                    NeoverbEqBandParams(id: 0, shape: .lowShelf, freqHz: 180, gainDb: -3.5, q: 0.71),
                    NeoverbEqBandParams(id: 1, shape: .bell, freqHz: 620, gainDb: 1.4, q: 1.0),
                    NeoverbEqBandParams(id: 2, shape: .lowPass, freqHz: 3200, gainDb: 0, q: 0.71)
                ],
                eqAmount: 100, unmaskEnabled: false
            )
        ),
        NeoverbUiPresetItem(
            id: "bright_shimmer_tail",
            name: "Bright Shimmer Tail",
            category: "Creative",
            params: NeoverbUiParams(
                presetName: "Bright Shimmer Tail",
                blendX: 0.58, blendY: 0.16,
                reflectionsSpace: 40, reflectionsTimeMs: 30, reflectionsSize: 11.5, reflectionsDiffusion: 82, reflectionsAngle: 68, reflectionsLowpassHz: 17500,
                plateFlavor: .plate, plateSpaceSec: 3.40, plateTimeSec: 3.40, plateSize: 15.5, plateDiffusion: 92, plateAttack: 26, plateCrossoverHz: 780, plateDampingHz: 16200,
                hallFlavor: .hall, hallSpaceSec: 5.80, hallTimeSec: 5.80, hallSize: 25.0, hallDiffusion: 94, hallAttack: 48, hallCrossoverHz: 720, hallDampingHz: 14800,
                modMode: .sine, modRateHz: 1.65, modDepth: 52, preDelayMs: 32, smooth: 44, dryWet: 34, outputLevelDb: -1.0,
                eqAmount: 100, unmaskEnabled: true
            )
        ),
        NeoverbUiPresetItem(
            id: "slapback_vintage_echo",
            name: "Slapback Vintage Echo",
            category: "Creative",
            params: NeoverbUiParams(
                presetName: "Slapback Vintage Echo",
                blendX: 0.30, blendY: 0.72,
                reflectionsSpace: 74, reflectionsTimeMs: 68, reflectionsSize: 12.0, reflectionsDiffusion: 28, reflectionsAngle: 35, reflectionsLowpassHz: 6400,
                plateFlavor: .room, plateSpaceSec: 0.45, plateTimeSec: 0.45, plateSize: 4.5, plateDiffusion: 45, plateAttack: 4, plateCrossoverHz: 420, plateDampingHz: 5200,
                hallFlavor: .largeChamber, hallSpaceSec: 0.65, hallTimeSec: 0.65, hallSize: 6.0, hallDiffusion: 50, hallAttack: 8, hallCrossoverHz: 380, hallDampingHz: 4600,
                modMode: .random, modRateHz: 0.55, modDepth: 18, preDelayMs: 88, smooth: 10, dryWet: 22, outputLevelDb: 0.0,
                eqAmount: 90, unmaskEnabled: false
            )
        ),
        NeoverbUiPresetItem(
            id: "cinematic_wide_stage",
            name: "Cinematic Wide Stage",
            category: "Space",
            params: NeoverbUiParams(
                presetName: "Cinematic Wide Stage",
                blendX: 0.74, blendY: 0.24,
                reflectionsSpace: 56, reflectionsTimeMs: 42, reflectionsSize: 16.5, reflectionsDiffusion: 78, reflectionsAngle: 86, reflectionsLowpassHz: 9600,
                plateFlavor: .mediumChamber, plateSpaceSec: 2.85, plateTimeSec: 2.85, plateSize: 16.0, plateDiffusion: 86, plateAttack: 34, plateCrossoverHz: 360, plateDampingHz: 7200,
                hallFlavor: .hall, hallSpaceSec: 5.40, hallTimeSec: 5.40, hallSize: 27.0, hallDiffusion: 92, hallAttack: 52, hallCrossoverHz: 320, hallDampingHz: 6000,
                modMode: .sine, modRateHz: 0.44, modDepth: 34, preDelayMs: 36, smooth: 46, dryWet: 31, outputLevelDb: -0.5,
                eqAmount: 100, unmaskEnabled: true
            )
        ),
        NeoverbUiPresetItem(
            id: "master_glue_subtle",
            name: "Master Glue Subtle",
            category: "Mastering",
            params: NeoverbUiParams(
                presetName: "Master Glue Subtle",
                blendX: 0.48, blendY: 0.48,
                reflectionsSpace: 42, reflectionsTimeMs: 16, reflectionsSize: 6.0, reflectionsDiffusion: 74, reflectionsAngle: 50, reflectionsLowpassHz: 8400,
                plateFlavor: .room, plateSpaceSec: 0.85, plateTimeSec: 0.85, plateSize: 7.5, plateDiffusion: 80, plateAttack: 18, plateCrossoverHz: 480, plateDampingHz: 6200,
                hallFlavor: .largeChamber, hallSpaceSec: 1.15, hallTimeSec: 1.15, hallSize: 10.0, hallDiffusion: 82, hallAttack: 24, hallCrossoverHz: 440, hallDampingHz: 5400,
                modMode: .sine, modRateHz: 0.28, modDepth: 12, preDelayMs: 10, smooth: 36, dryWet: 9, outputLevelDb: 0.0,
                eqAmount: 95, unmaskEnabled: true
            )
        )
    ]
}

// MARK: - Math, Scaling & Formatting Helpers

private enum NeoverbScale {
    static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }

    static func normalized(_ value: Double, range: ClosedRange<Double>, logarithmic: Bool) -> Double {
        let clamped = clamp(value, to: range)
        if logarithmic, range.lowerBound > 0, range.upperBound > range.lowerBound {
            let minL = log(range.lowerBound)
            let maxL = log(range.upperBound)
            return clamp((log(clamped) - minL) / (maxL - minL), to: 0...1)
        }
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return clamp((clamped - range.lowerBound) / span, to: 0...1)
    }

    static func value(fromNormalized t: Double, range: ClosedRange<Double>, logarithmic: Bool) -> Double {
        let clampedT = clamp(t, to: 0...1)
        if logarithmic, range.lowerBound > 0, range.upperBound > range.lowerBound {
            let minL = log(range.lowerBound)
            let maxL = log(range.upperBound)
            return exp(minL + clampedT * (maxL - minL))
        }
        return range.lowerBound + clampedT * (range.upperBound - range.lowerBound)
    }
}

private enum NeoverbFormat {
    static func freq(_ hz: Double) -> String {
        if hz >= 1000 {
            return String(format: "%.1f kHz", hz / 1000.0)
        }
        return String(format: "%.0f Hz", hz)
    }

    static func percent(_ val: Double) -> String {
        String(format: "%.0f%%", val)
    }

    static func seconds(_ val: Double) -> String {
        String(format: "%.2f s", val)
    }

    static func ms(_ val: Double) -> String {
        String(format: "%.0f ms", val)
    }

    static func sizeUnits(_ val: Double) -> String {
        String(format: "%.1f", val)
    }

    static func db(_ val: Double) -> String {
        String(format: "%+.1f dB", val)
    }

    static func rateHz(_ val: Double) -> String {
        String(format: "%.2f Hz", val)
    }
}

private enum NeoverbBlendGeometry {
    // Normalized coordinates inside unit box:
    // Reflections apex = (0.5, 1.0)
    // Plate bottom-left = (0.0, 0.0)
    // Hall bottom-right = (1.0, 0.0)
    static func clampInsideTriangle(x: Double, y: Double) -> (x: Double, y: Double) {
        let cy = min(max(y, 0.0), 1.0)
        let halfWidth = 0.5 * (1.0 - cy)
        let minX = 0.5 - halfWidth
        let maxX = 0.5 + halfWidth
        let cx = min(max(x, minX), maxX)
        return (cx, cy)
    }

    static func barycentricWeights(x: Double, y: Double) -> (reflections: Double, tail1: Double, tail2: Double) {
        let wR = min(max(y, 0.0), 1.0)
        let remaining = max(0.0, 1.0 - wR)
        if remaining < 1e-6 {
            return (1.0, 0.0, 0.0)
        }
        let minX = 0.5 * y
        let span = max(1e-6, 1.0 - y)
        let fracHall = min(max((x - minX) / span, 0.0), 1.0)
        let w2 = remaining * fracHall
        let w1 = remaining * (1.0 - fracHall)
        return (wR, w1, w2)
    }
}

private enum NeoverbEqMath {
    private static let sampleRate: Double = 48000.0

    static func magnitudeDb(at freq: Double, bands: [NeoverbEqBandParams], amountPercent: Double) -> Double {
        let amountScale = NeoverbScale.clamp(amountPercent / 100.0, to: 0...1)
        guard amountScale > 0.001 else { return 0.0 }

        var totalDb = 0.0
        for band in bands where band.enabled {
            totalDb += singleBandDb(at: freq, band: band)
        }
        return totalDb * amountScale
    }

    private static func singleBandDb(at freq: Double, band: NeoverbEqBandParams) -> Double {
        let f0 = NeoverbScale.clamp(band.freqHz, to: 20...20000)
        let q = NeoverbScale.clamp(band.q, to: 0.25...8.0)
        let w0 = 2.0 * .pi * f0 / sampleRate
        let cosW0 = cos(w0)
        let sinW0 = sin(w0)
        let alpha = sinW0 / (2.0 * q)
        let gain = NeoverbScale.clamp(band.gainDb, to: -18...18)
        let aAmp = pow(10.0, gain / 40.0)

        var b0 = 1.0, b1 = 0.0, b2 = 0.0
        var a0 = 1.0, a1 = 0.0, a2 = 0.0

        switch band.shape {
        case .bell:
            if abs(gain) < 0.01 { return 0.0 }
            b0 = 1.0 + alpha * aAmp
            b1 = -2.0 * cosW0
            b2 = 1.0 - alpha * aAmp
            a0 = 1.0 + alpha / aAmp
            a1 = -2.0 * cosW0
            a2 = 1.0 - alpha / aAmp

        case .lowShelf:
            if abs(gain) < 0.01 { return 0.0 }
            let sq = 2.0 * sqrt(aAmp) * alpha
            b0 = aAmp * ((aAmp + 1.0) - (aAmp - 1.0) * cosW0 + sq)
            b1 = 2.0 * aAmp * ((aAmp - 1.0) - (aAmp + 1.0) * cosW0)
            b2 = aAmp * ((aAmp + 1.0) - (aAmp - 1.0) * cosW0 - sq)
            a0 = (aAmp + 1.0) + (aAmp - 1.0) * cosW0 + sq
            a1 = -2.0 * ((aAmp - 1.0) + (aAmp + 1.0) * cosW0)
            a2 = (aAmp + 1.0) + (aAmp - 1.0) * cosW0 - sq

        case .highShelf:
            if abs(gain) < 0.01 { return 0.0 }
            let sq = 2.0 * sqrt(aAmp) * alpha
            b0 = aAmp * ((aAmp + 1.0) + (aAmp - 1.0) * cosW0 + sq)
            b1 = -2.0 * aAmp * ((aAmp - 1.0) + (aAmp + 1.0) * cosW0)
            b2 = aAmp * ((aAmp + 1.0) + (aAmp - 1.0) * cosW0 - sq)
            a0 = (aAmp + 1.0) - (aAmp - 1.0) * cosW0 + sq
            a1 = 2.0 * ((aAmp - 1.0) - (aAmp + 1.0) * cosW0)
            a2 = (aAmp + 1.0) - (aAmp - 1.0) * cosW0 - sq

        case .highPass:
            b0 = (1.0 + cosW0) * 0.5
            b1 = -(1.0 + cosW0)
            b2 = (1.0 + cosW0) * 0.5
            a0 = 1.0 + alpha
            a1 = -2.0 * cosW0
            a2 = 1.0 - alpha

        case .lowPass:
            b0 = (1.0 - cosW0) * 0.5
            b1 = 1.0 - cosW0
            b2 = (1.0 - cosW0) * 0.5
            a0 = 1.0 + alpha
            a1 = -2.0 * cosW0
            a2 = 1.0 - alpha
        }

        let w = 2.0 * .pi * freq / sampleRate
        let cosW = cos(w)
        let sinW = sin(w)
        let cos2W = cos(2.0 * w)
        let sin2W = sin(2.0 * w)

        let numRe = b0 + b1 * cosW + b2 * cos2W
        let numIm = -(b1 * sinW + b2 * sin2W)
        let denRe = a0 + a1 * cosW + a2 * cos2W
        let denIm = -(a1 * sinW + a2 * sin2W)

        let numMag2 = numRe * numRe + numIm * numIm
        let denMag2 = max(1e-12, denRe * denRe + denIm * denIm)
        let mag = sqrt(max(1e-12, numMag2 / denMag2))
        return max(-36.0, min(24.0, 20.0 * log10(mag)))
    }
}

// MARK: - iZotope JSON Importer & Reverb Assistant Logic

private enum NeoverbAssistantEngine {
    static func generate(style: NeoverbAssistantStyle, size: NeoverbAssistantSize, dryWet: Double) -> NeoverbUiParams {
        var out = NeoverbUiParams.defaultBalanced
        out.presetName = Loc.t("智能助手: \(style.localizedTitle) · \(size.localizedTitle)", "Assistant: \(style.localizedTitle) · \(size.localizedTitle)")
        out.dryWet = NeoverbScale.clamp(dryWet, to: 0...100)

        // Size matrix
        let timeScale: Double
        let spaceSizeScale: Double
        let preDelay: Double
        switch size {
        case .tight:
            timeScale = 0.42; spaceSizeScale = 0.55; preDelay = 6.0
            out.blendX = 0.36; out.blendY = 0.56
            out.plateFlavor = .room; out.hallFlavor = .largeChamber
        case .small:
            timeScale = 0.68; spaceSizeScale = 0.72; preDelay = 12.0
            out.blendX = 0.32; out.blendY = 0.42
            out.plateFlavor = .room; out.hallFlavor = .largeChamber
        case .medium:
            timeScale = 1.00; spaceSizeScale = 1.00; preDelay = 20.0
            out.blendX = 0.48; out.blendY = 0.32
            out.plateFlavor = .plate; out.hallFlavor = .hall
        case .large:
            timeScale = 1.55; spaceSizeScale = 1.35; preDelay = 32.0
            out.blendX = 0.68; out.blendY = 0.22
            out.plateFlavor = .mediumChamber; out.hallFlavor = .hall
        case .ambient:
            timeScale = 2.45; spaceSizeScale = 1.65; preDelay = 48.0
            out.blendX = 0.76; out.blendY = 0.12
            out.plateFlavor = .plate; out.hallFlavor = .hall
        }

        out.preDelayMs = preDelay
        out.reflectionsSpace = NeoverbScale.clamp(42.0 * spaceSizeScale, to: 10...92)
        out.reflectionsTimeMs = NeoverbScale.clamp(22.0 * timeScale, to: 5...80)
        out.reflectionsSize = NeoverbScale.clamp(8.0 * spaceSizeScale, to: 1...20)
        out.plateSpaceSec = NeoverbScale.clamp(1.65 * timeScale, to: 0.2...6.0)
        out.plateTimeSec = out.plateSpaceSec
        out.plateSize = NeoverbScale.clamp(10.0 * spaceSizeScale, to: 1...20)
        out.hallSpaceSec = NeoverbScale.clamp(2.85 * timeScale, to: 0.4...12.0)
        out.hallTimeSec = out.hallSpaceSec
        out.hallSize = NeoverbScale.clamp(16.0 * spaceSizeScale, to: 1...30)

        // Style tone & EQ shaping
        switch style {
        case .clean:
            out.reflectionsLowpassHz = 10500
            out.plateCrossoverHz = 480; out.plateDampingHz = 8400
            out.hallCrossoverHz = 440; out.hallDampingHz = 6800
            out.modMode = .sine; out.modRateHz = 0.60; out.modDepth = 24
            out.smooth = 32; out.unmaskEnabled = true
            out.preEqBands = [
                NeoverbEqBandParams(id: 0, shape: .highPass, freqHz: 130, gainDb: 0, q: 0.71),
                NeoverbEqBandParams(id: 1, shape: .bell, freqHz: 340, gainDb: -2.4, q: 1.2),
                NeoverbEqBandParams(id: 2, shape: .lowPass, freqHz: 11500, gainDb: 0, q: 0.71)
            ]
            out.reverbEqBands = [
                NeoverbEqBandParams(id: 0, shape: .lowShelf, freqHz: 200, gainDb: -2.8, q: 0.71),
                NeoverbEqBandParams(id: 1, shape: .bell, freqHz: 2600, gainDb: 0.8, q: 1.0),
                NeoverbEqBandParams(id: 2, shape: .lowPass, freqHz: 10500, gainDb: 0, q: 0.71)
            ]

        case .dark:
            out.reflectionsLowpassHz = 5200
            out.plateCrossoverHz = 340; out.plateDampingHz = 4200
            out.hallCrossoverHz = 280; out.hallDampingHz = 3400
            out.modMode = .random; out.modRateHz = 0.45; out.modDepth = 34
            out.smooth = 46; out.unmaskEnabled = false
            out.preEqBands = [
                NeoverbEqBandParams(id: 0, shape: .highPass, freqHz: 110, gainDb: 0, q: 0.71),
                NeoverbEqBandParams(id: 1, shape: .bell, freqHz: 520, gainDb: 1.4, q: 0.9),
                NeoverbEqBandParams(id: 2, shape: .lowPass, freqHz: 5800, gainDb: 0, q: 0.71)
            ]
            out.reverbEqBands = [
                NeoverbEqBandParams(id: 0, shape: .lowShelf, freqHz: 180, gainDb: -1.8, q: 0.71),
                NeoverbEqBandParams(id: 1, shape: .bell, freqHz: 1400, gainDb: -1.2, q: 1.0),
                NeoverbEqBandParams(id: 2, shape: .highShelf, freqHz: 4200, gainDb: -4.2, q: 0.71)
            ]

        case .bright:
            out.reflectionsLowpassHz = 16400
            out.plateCrossoverHz = 640; out.plateDampingHz = 13600
            out.hallCrossoverHz = 580; out.hallDampingHz = 11200
            out.modMode = .sine; out.modRateHz = 1.05; out.modDepth = 38
            out.smooth = 28; out.unmaskEnabled = true
            out.preEqBands = [
                NeoverbEqBandParams(id: 0, shape: .highPass, freqHz: 160, gainDb: 0, q: 0.71),
                NeoverbEqBandParams(id: 1, shape: .bell, freqHz: 380, gainDb: -2.8, q: 1.3),
                NeoverbEqBandParams(id: 2, shape: .highShelf, freqHz: 6200, gainDb: 2.8, q: 0.71)
            ]
            out.reverbEqBands = [
                NeoverbEqBandParams(id: 0, shape: .lowShelf, freqHz: 240, gainDb: -3.2, q: 0.71),
                NeoverbEqBandParams(id: 1, shape: .bell, freqHz: 3800, gainDb: 2.2, q: 1.1),
                NeoverbEqBandParams(id: 2, shape: .highShelf, freqHz: 9200, gainDb: 2.4, q: 0.71)
            ]
        }

        out.preEqEnabled = true
        out.reverbEqEnabled = true
        out.eqAmount = 100
        return out
    }
}

private enum NeoverbJsonImporter {
    static func importFromData(_ data: Data, fileName: String, current: NeoverbUiParams) -> NeoverbUiParams? {
        if let decoded = try? JSONDecoder().decode(NeoverbUiParams.self, from: data) {
            var copy = decoded
            copy.normalizeEqBands()
            if copy.presetName.isEmpty { copy.presetName = fileName }
            return copy
        }

        guard let rawObject = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        // Flatten nested parameter dictionaries (e.g. {"parameters": {...}} or {"preset": {...}})
        var flat: [String: Double] = [:]
        var stringMeta: [String: String] = [:]
        collectKeyValues(from: rawObject, into: &flat, strings: &stringMeta)
        guard !flat.isEmpty else { return nil }

        var next = current
        if let title = stringMeta["name"] ?? stringMeta["presetname"] ?? stringMeta["title"], !title.isEmpty {
            next.presetName = title
        } else {
            next.presetName = fileName.replacingOccurrences(of: ".json", with: "")
        }

        func read(_ keys: [String]) -> Double? {
            for k in keys {
                if let val = flat[k] { return val }
            }
            return nil
        }

        if let v = read(["mix", "drywet", "dry_wet", "wetmix"]) {
            next.dryWet = NeoverbScale.clamp(v <= 1.0 ? v * 100.0 : v, to: 0...100)
        }
        if let v = read(["outputlevel", "level", "outputgain", "output_level_db"]) {
            next.outputLevelDb = NeoverbScale.clamp(v, to: -24...6)
        }
        if let v = read(["blendx", "blend_x"]) {
            next.blendX = NeoverbScale.clamp(v, to: 0...1)
        }
        if let v = read(["blendy", "blend_y"]) {
            next.blendY = NeoverbScale.clamp(v, to: 0...1)
        }
        if let v = read(["predelay", "pre_delay", "predelayms", "pre_delay_ms"]) {
            next.preDelayMs = NeoverbScale.clamp(v, to: 0...250)
        }
        if let v = read(["smooth", "input_smooth"]) {
            next.smooth = NeoverbScale.clamp(v <= 1.0 ? v * 100.0 : v, to: 0...100)
        }
        if let v = read(["modrate", "mod_rate", "modulationrate"]) {
            next.modRateHz = NeoverbScale.clamp(v, to: 0.05...5.0)
        }
        if let v = read(["moddepth", "mod_depth", "modulationdepth"]) {
            next.modDepth = NeoverbScale.clamp(v <= 1.0 ? v * 100.0 : v, to: 0...100)
        }
        if let v = read(["reflectionsspace", "earlyspace", "early_space"]) {
            next.reflectionsSpace = NeoverbScale.clamp(v <= 1.0 ? v * 100.0 : v, to: 0...100)
        }
        if let v = read(["reflectionstime", "earlytime", "early_time_ms"]) {
            next.reflectionsTimeMs = NeoverbScale.clamp(v, to: 5...80)
        }
        if let v = read(["reflectionssize", "earlysize"]) {
            next.reflectionsSize = NeoverbScale.clamp(v, to: 1...20)
        }
        if let v = read(["reflectionsdiffusion", "earlydiffusion"]) {
            next.reflectionsDiffusion = NeoverbScale.clamp(v <= 1.0 ? v * 100.0 : v, to: 0...100)
        }
        if let v = read(["reflectionslowpass", "earlylowpass"]) {
            next.reflectionsLowpassHz = NeoverbScale.clamp(v, to: 500...20000)
        }
        if let v = read(["platespace", "tail1space", "tail1time", "platetime"]) {
            let clamped = NeoverbScale.clamp(v, to: 0.2...6.0)
            next.plateSpaceSec = clamped
            next.plateTimeSec = clamped
        }
        if let v = read(["platedamping", "tail1damping"]) {
            next.plateDampingHz = NeoverbScale.clamp(v, to: 500...20000)
        }
        if let v = read(["hallspace", "tail2space", "tail2time", "halltime"]) {
            let clamped = NeoverbScale.clamp(v, to: 0.4...12.0)
            next.hallSpaceSec = clamped
            next.hallTimeSec = clamped
        }
        if let v = read(["halldamping", "tail2damping"]) {
            next.hallDampingHz = NeoverbScale.clamp(v, to: 500...20000)
        }
        if let v = read(["eqamount", "eq_amount"]) {
            next.eqAmount = NeoverbScale.clamp(v <= 1.0 ? v * 100.0 : v, to: 0...100)
        }

        return next
    }

    private static func collectKeyValues(from dict: [String: Any], into numbers: inout [String: Double], strings: inout [String: String]) {
        for (rawKey, rawVal) in dict {
            let normKey = rawKey.lowercased()
                .replacingOccurrences(of: " ", with: "")
                .replacingOccurrences(of: "-", with: "")
                .replacingOccurrences(of: "/", with: "")
            if let num = rawVal as? NSNumber {
                numbers[normKey] = num.doubleValue
            } else if let str = rawVal as? String {
                strings[normKey] = str
                if let parsed = Double(str) {
                    numbers[normKey] = parsed
                }
            } else if let nested = rawVal as? [String: Any] {
                collectKeyValues(from: nested, into: &numbers, strings: &strings)
            }
        }
    }
}

// MARK: - Main Studio Workbench View

public struct NeoverbWorkbenchView: View {
    @Binding public var params: NeoverbUiParams
    public var onReset: (() -> Void)?
    public var onPresetApplied: ((NeoverbUiPresetItem) -> Void)?

    @State private var showBlendTriangle: Bool = true
    @State private var showAssistantPopover: Bool = false
    @State private var assistantStyle: NeoverbAssistantStyle = .clean
    @State private var assistantSize: NeoverbAssistantSize = .medium
    @State private var assistantDryWet: Double = 24.0
    @State private var activeEqTab: NeoverbEqTab = .preEq
    @State private var selectedEqBandIndex: Int = 0
    @State private var importFeedbackText: String? = nil

    // Engine Accent Palette (matching iZotope Neoverb Pro & Screenshot 2)
    private let reflectionsAccent = Color(red: 0.42, green: 0.80, blue: 0.98)
    private let plateAccent = Color(red: 0.67, green: 0.50, blue: 0.98)
    private let hallAccent = Color(red: 0.98, green: 0.52, blue: 0.48)
    private let modAccent = Color(red: 0.45, green: 0.86, blue: 0.92)

    public init(
        params: Binding<NeoverbUiParams>,
        onReset: (() -> Void)? = nil,
        onPresetApplied: ((NeoverbUiPresetItem) -> Void)? = nil
    ) {
        self._params = params
        self.onReset = onReset
        self.onPresetApplied = onPresetApplied
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            topHeaderBar

            // Triangular Blend + 3-Engine Row Matrix + Right Vertical Column
            HStack(alignment: .top, spacing: 10) {
                if showBlendTriangle {
                    NeoverbBlendTriangle(
                        blendX: $params.blendX,
                        blendY: $params.blendY,
                        reflectionsLabel: "Reflections",
                        tail1Label: params.plateFlavor.shortTitle,
                        tail2Label: params.hallFlavor.shortTitle,
                        reflectionsColor: reflectionsAccent,
                        tail1Color: plateAccent,
                        tail2Color: hallAccent
                    )
                    .frame(width: 174)
                }

                // 3-Engine Stacked Matrix
                VStack(spacing: 8) {
                    reflectionsRow
                    plateTail1Row
                    hallTail2Row
                }
                .frame(maxWidth: .infinity)

                // Right Vertical Column (Mod XY + Pre-Delay/Smooth + Dry/Wet & Level)
                rightControlColumn
                    .frame(width: 158)
            }
            .opacity(params.enabled ? 1.0 : 0.56)

            // Bottom Pre EQ / Reverb EQ Section
            bottomEqSection
                .opacity(params.enabled ? 1.0 : 0.62)
        }
        .padding(14)
        .background(Color.white.opacity(0.05))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - 1. Top Header

    private var topHeaderBar: some View {
        HStack(spacing: 10) {
            // Brand emblem + Title + Preset badge + Bypass
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(
                            LinearGradient(
                                colors: [reflectionsAccent.opacity(0.32), plateAccent.opacity(0.32)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 28, height: 28)
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                }

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text("Neoverb")
                            .font(.system(size: 14, weight: .bold))
                        Text(NeoverbUiPresetItem.localizedPresetName(params.presetName))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(reflectionsAccent)
                            .lineLimit(1)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.07))
                            .cornerRadius(5)
                    }
                }

                Button {
                    params.enabled.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(params.enabled ? Color.green : Color.orange)
                            .frame(width: 6, height: 6)
                        Text(Loc.t(params.enabled ? "旁路" : "已旁路", params.enabled ? "Bypass" : "Bypassed"))
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(params.enabled ? Color.white.opacity(0.07) : Color.orange.opacity(0.24))
                    .foregroundColor(params.enabled ? .primary : .orange)
                    .cornerRadius(6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(params.enabled ? Color.white.opacity(0.10) : Color.orange.opacity(0.55), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .help(Loc.t("旁路或启用 Neoverb 混响", "Bypass or enable Neoverb reverb"))

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        showBlendTriangle.toggle()
                    }
                } label: {
                    Image(systemName: "triangle")
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(showBlendTriangle ? reflectionsAccent.opacity(0.20) : Color.white.opacity(0.05))
                        .foregroundColor(showBlendTriangle ? reflectionsAccent : .secondary)
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .help(Loc.t("显示/隐藏三角混合器", "Toggle Blend Triangle"))
            }

            Spacer(minLength: 6)

            if let feedback = importFeedbackText {
                Text(feedback)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(reflectionsAccent)
                    .lineLimit(1)
            }

            // Right Controls: Reverb Assistant + Preset Menu (< >) + Import JSON + Reset
            HStack(spacing: 6) {
                Button {
                    assistantDryWet = params.dryWet
                    showAssistantPopover.toggle()
                } label: {
                    Label(Loc.t("混响助手", "Reverb Assistant"), systemImage: "wand.and.stars")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(
                            LinearGradient(
                                colors: [plateAccent.opacity(0.32), reflectionsAccent.opacity(0.28)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .foregroundColor(.white)
                        .cornerRadius(6)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.14), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help(Loc.t("打开智能混响参数助手", "Open Reverb Assistant"))
                .popover(isPresented: $showAssistantPopover, arrowEdge: .bottom) {
                    assistantPopoverContent
                }

                // Preset Prev / Menu / Next
                HStack(spacing: 2) {
                    Button {
                        stepPreset(by: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 22, height: 22)
                            .background(Color.white.opacity(0.06))
                            .cornerRadius(5)
                    }
                    .buttonStyle(.plain)
                    .help(Loc.t("上一个预设", "Previous Preset"))

                    Menu {
                        ForEach(NeoverbUiPresetItem.allPresets) { preset in
                            let displayPresetName = NeoverbUiPresetItem.localizedPresetName(preset.name)
                            Button {
                                applyPreset(preset)
                            } label: {
                                HStack {
                                    Text("\(displayPresetName)  [\(preset.category)]")
                                    if NeoverbUiPresetItem.localizedPresetName(params.presetName) == displayPresetName {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(NeoverbUiPresetItem.localizedPresetName(params.presetName))
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9))
                                .foregroundColor(.secondary)
                        }
                        .frame(minWidth: 118, maxWidth: 158)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.06))
                        .cornerRadius(5)
                    }
                    .menuStyle(.borderlessButton)
                    .help(Loc.t("选择 Neoverb 预设", "Select Neoverb Preset"))

                    Button {
                        stepPreset(by: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 22, height: 22)
                            .background(Color.white.opacity(0.06))
                            .cornerRadius(5)
                    }
                    .buttonStyle(.plain)
                    .help(Loc.t("下一个预设", "Next Preset"))
                }

                Button(Loc.t("导入 iZotope JSON", "Import iZotope JSON")) {
                    importIzotopeJson()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)

                Button(Loc.t("重置", "Reset")) {
                    params = .defaultBalanced
                    onReset?()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    private var assistantPopoverContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "wand.and.stars")
                    .foregroundColor(reflectionsAccent)
                Text(Loc.t("混响助手", "Reverb Assistant"))
                    .font(.system(size: 13, weight: .bold))
                Spacer()
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(Loc.t("风格", "Style"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(.secondary)
                HStack(spacing: 6) {
                    ForEach(NeoverbAssistantStyle.allCases) { style in
                        Button {
                            assistantStyle = style
                        } label: {
                            Text(style.localizedTitle)
                                .font(.system(size: 11, weight: assistantStyle == style ? .semibold : .regular))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .background(assistantStyle == style ? reflectionsAccent.opacity(0.28) : Color.white.opacity(0.06))
                                .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(Loc.t("空间大小", "Size"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(.secondary)
                HStack(spacing: 5) {
                    ForEach(NeoverbAssistantSize.allCases) { size in
                        Button {
                            assistantSize = size
                        } label: {
                            Text(size.localizedTitle)
                                .font(.system(size: 10.5, weight: assistantSize == size ? .semibold : .regular))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .background(assistantSize == size ? plateAccent.opacity(0.30) : Color.white.opacity(0.06))
                                .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(Loc.t("干湿比 (Dry/Wet)", "Dry/Wet"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(NeoverbFormat.percent(assistantDryWet))
                        .font(.system(size: 11, design: .monospaced))
                        .monospacedDigit()
                }
                Slider(value: $assistantDryWet, in: 0...100)
                    .tint(reflectionsAccent)
            }

            HStack {
                Spacer()
                Button(Loc.t("应用方案", "Apply")) {
                    let generated = NeoverbAssistantEngine.generate(
                        style: assistantStyle,
                        size: assistantSize,
                        dryWet: assistantDryWet
                    )
                    params = generated
                    showAssistantPopover = false
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 310)
    }

    // MARK: - 2. 3-Engine Rows

    private var reflectionsRow: some View {
        HStack(spacing: 10) {
            // Left Space Column
            VStack(spacing: 5) {
                HStack(spacing: 5) {
                    Circle().fill(reflectionsAccent).frame(width: 6, height: 6)
                    Text("Reflections")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(reflectionsAccent)
                }
                NeoverbRotaryKnob(
                    title: "Space",
                    value: $params.reflectionsSpace,
                    range: 0...100,
                    defaultValue: 45.0,
                    accent: reflectionsAccent,
                    diameter: 50,
                    isLargeSpaceKnob: true,
                    formatter: NeoverbFormat.percent
                )
            }
            .frame(width: 104)

            engineDivider

            // EARLY 4 Knobs
            VStack(alignment: .leading, spacing: 5) {
                sectionBadge("EARLY", color: reflectionsAccent)
                HStack(spacing: 10) {
                    NeoverbRotaryKnob(
                        title: "Time",
                        value: $params.reflectionsTimeMs,
                        range: 5...80,
                        defaultValue: 24.0,
                        accent: reflectionsAccent,
                        diameter: 34,
                        formatter: NeoverbFormat.ms
                    )
                    NeoverbRotaryKnob(
                        title: "Size",
                        value: $params.reflectionsSize,
                        range: 1...20,
                        defaultValue: 8.0,
                        accent: reflectionsAccent,
                        diameter: 34,
                        formatter: NeoverbFormat.sizeUnits
                    )
                    NeoverbRotaryKnob(
                        title: "Diffusion",
                        value: $params.reflectionsDiffusion,
                        range: 0...100,
                        defaultValue: 62.0,
                        accent: reflectionsAccent,
                        diameter: 34,
                        formatter: NeoverbFormat.percent
                    )
                    NeoverbRotaryKnob(
                        title: "Angle",
                        value: $params.reflectionsAngle,
                        range: 0...100,
                        defaultValue: 50.0,
                        accent: reflectionsAccent,
                        diameter: 34,
                        formatter: NeoverbFormat.percent
                    )
                }
            }

            engineDivider

            // TONE Wide Gauge
            VStack(alignment: .leading, spacing: 6) {
                sectionBadge("TONE", color: reflectionsAccent)
                NeoverbToneGauge(
                    title: "Lowpass",
                    value: $params.reflectionsLowpassHz,
                    range: 500...20000,
                    defaultValue: 8500.0,
                    accent: reflectionsAccent,
                    isLogarithmic: true,
                    formatter: NeoverbFormat.freq
                )
                Spacer(minLength: 0)
            }
            .frame(minWidth: 150, maxWidth: .infinity)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.white.opacity(0.05))
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(reflectionsAccent.opacity(0.22), lineWidth: 1)
        )
    }

    private var plateTail1Row: some View {
        HStack(spacing: 10) {
            // Left Space & Flavor Selector
            VStack(spacing: 5) {
                HStack(spacing: 3) {
                    Button {
                        params.plateFlavor = params.plateFlavor.stepped(by: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 9, weight: .bold))
                            .frame(width: 14, height: 16)
                    }
                    .buttonStyle(.plain)

                    Text(params.plateFlavor.shortTitle)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(plateAccent)
                        .lineLimit(1)
                        .frame(minWidth: 64)

                    Button {
                        params.plateFlavor = params.plateFlavor.stepped(by: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .frame(width: 14, height: 16)
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 4) {
                    NeoverbRotaryKnob(
                        title: "Space",
                        value: $params.plateSpaceSec,
                        range: 0.2...6.0,
                        defaultValue: 1.65,
                        accent: plateAccent,
                        diameter: 50,
                        isLargeSpaceKnob: true,
                        formatter: NeoverbFormat.seconds
                    )

                    Button {
                        params.plateTempoSync.toggle()
                    } label: {
                        Image(systemName: "music.note")
                            .font(.system(size: 10, weight: .semibold))
                            .frame(width: 18, height: 18)
                            .background(params.plateTempoSync ? plateAccent.opacity(0.32) : Color.white.opacity(0.06))
                            .foregroundColor(params.plateTempoSync ? .white : .secondary)
                            .cornerRadius(4)
                    }
                    .buttonStyle(.plain)
                    .help(Loc.t("节拍同步", "Tempo Sync"))
                }
            }
            .frame(width: 104)

            engineDivider

            // TAIL 4 Knobs
            VStack(alignment: .leading, spacing: 5) {
                sectionBadge("TAIL", color: plateAccent)
                HStack(spacing: 10) {
                    NeoverbRotaryKnob(
                        title: "Time",
                        value: $params.plateTimeSec,
                        range: 0.2...6.0,
                        defaultValue: 1.65,
                        accent: plateAccent,
                        diameter: 34,
                        formatter: NeoverbFormat.seconds
                    )
                    NeoverbRotaryKnob(
                        title: "Size",
                        value: $params.plateSize,
                        range: 1...20,
                        defaultValue: 10.0,
                        accent: plateAccent,
                        diameter: 34,
                        formatter: NeoverbFormat.sizeUnits
                    )
                    NeoverbRotaryKnob(
                        title: "Diffusion",
                        value: $params.plateDiffusion,
                        range: 0...100,
                        defaultValue: 74.0,
                        accent: plateAccent,
                        diameter: 34,
                        formatter: NeoverbFormat.percent
                    )
                    NeoverbRotaryKnob(
                        title: "Attack",
                        value: $params.plateAttack,
                        range: 0...100,
                        defaultValue: 18.0,
                        accent: plateAccent,
                        diameter: 34,
                        formatter: NeoverbFormat.percent
                    )
                }
            }

            engineDivider

            // TONE Dual Gauges
            VStack(alignment: .leading, spacing: 5) {
                sectionBadge("TONE", color: plateAccent)
                NeoverbToneGauge(
                    title: "Crossover",
                    value: $params.plateCrossoverHz,
                    range: 100...2000,
                    defaultValue: 480.0,
                    accent: plateAccent,
                    isLogarithmic: true,
                    formatter: NeoverbFormat.freq
                )
                NeoverbToneGauge(
                    title: "Damping",
                    value: $params.plateDampingHz,
                    range: 500...20000,
                    defaultValue: 6800.0,
                    accent: plateAccent,
                    isLogarithmic: true,
                    formatter: NeoverbFormat.freq
                )
            }
            .frame(minWidth: 150, maxWidth: .infinity)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.white.opacity(0.05))
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(plateAccent.opacity(0.22), lineWidth: 1)
        )
    }

    private var hallTail2Row: some View {
        HStack(spacing: 10) {
            // Left Space & Flavor Selector
            VStack(spacing: 5) {
                HStack(spacing: 3) {
                    Button {
                        params.hallFlavor = params.hallFlavor.stepped(by: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 9, weight: .bold))
                            .frame(width: 14, height: 16)
                    }
                    .buttonStyle(.plain)

                    Text(params.hallFlavor.shortTitle)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(hallAccent)
                        .lineLimit(1)
                        .frame(minWidth: 64)

                    Button {
                        params.hallFlavor = params.hallFlavor.stepped(by: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .frame(width: 14, height: 16)
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 4) {
                    NeoverbRotaryKnob(
                        title: "Space",
                        value: $params.hallSpaceSec,
                        range: 0.4...12.0,
                        defaultValue: 2.80,
                        accent: hallAccent,
                        diameter: 50,
                        isLargeSpaceKnob: true,
                        formatter: NeoverbFormat.seconds
                    )

                    Button {
                        params.hallTempoSync.toggle()
                    } label: {
                        Image(systemName: "music.note")
                            .font(.system(size: 10, weight: .semibold))
                            .frame(width: 18, height: 18)
                            .background(params.hallTempoSync ? hallAccent.opacity(0.32) : Color.white.opacity(0.06))
                            .foregroundColor(params.hallTempoSync ? .white : .secondary)
                            .cornerRadius(4)
                    }
                    .buttonStyle(.plain)
                    .help(Loc.t("节拍同步", "Tempo Sync"))
                }
            }
            .frame(width: 104)

            engineDivider

            // TAIL 4 Knobs
            VStack(alignment: .leading, spacing: 5) {
                sectionBadge("TAIL", color: hallAccent)
                HStack(spacing: 10) {
                    NeoverbRotaryKnob(
                        title: "Time",
                        value: $params.hallTimeSec,
                        range: 0.4...12.0,
                        defaultValue: 2.80,
                        accent: hallAccent,
                        diameter: 34,
                        formatter: NeoverbFormat.seconds
                    )
                    NeoverbRotaryKnob(
                        title: "Size",
                        value: $params.hallSize,
                        range: 1...30,
                        defaultValue: 16.0,
                        accent: hallAccent,
                        diameter: 34,
                        formatter: NeoverbFormat.sizeUnits
                    )
                    NeoverbRotaryKnob(
                        title: "Diffusion",
                        value: $params.hallDiffusion,
                        range: 0...100,
                        defaultValue: 82.0,
                        accent: hallAccent,
                        diameter: 34,
                        formatter: NeoverbFormat.percent
                    )
                    NeoverbRotaryKnob(
                        title: "Attack",
                        value: $params.hallAttack,
                        range: 0...100,
                        defaultValue: 32.0,
                        accent: hallAccent,
                        diameter: 34,
                        formatter: NeoverbFormat.percent
                    )
                }
            }

            engineDivider

            // TONE Dual Gauges
            VStack(alignment: .leading, spacing: 5) {
                sectionBadge("TONE", color: hallAccent)
                NeoverbToneGauge(
                    title: "Crossover",
                    value: $params.hallCrossoverHz,
                    range: 100...2000,
                    defaultValue: 420.0,
                    accent: hallAccent,
                    isLogarithmic: true,
                    formatter: NeoverbFormat.freq
                )
                NeoverbToneGauge(
                    title: "Damping",
                    value: $params.hallDampingHz,
                    range: 500...20000,
                    defaultValue: 5400.0,
                    accent: hallAccent,
                    isLogarithmic: true,
                    formatter: NeoverbFormat.freq
                )
            }
            .frame(minWidth: 150, maxWidth: .infinity)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.white.opacity(0.05))
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(hallAccent.opacity(0.22), lineWidth: 1)
        )
    }

    // MARK: - 3. Right Vertical Column

    private var rightControlColumn: some View {
        VStack(spacing: 8) {
            NeoverbModPad(
                mode: $params.modMode,
                rateHz: $params.modRateHz,
                depth: $params.modDepth,
                accent: modAccent
            )

            // Pre-Delay & Smooth Knobs
            HStack(spacing: 12) {
                NeoverbRotaryKnob(
                    title: "Pre-Delay",
                    value: $params.preDelayMs,
                    range: 0...250,
                    defaultValue: 18.0,
                    accent: reflectionsAccent,
                    diameter: 34,
                    formatter: NeoverbFormat.ms
                )
                NeoverbRotaryKnob(
                    title: "Smooth",
                    value: $params.smooth,
                    range: 0...100,
                    defaultValue: 25.0,
                    accent: plateAccent,
                    diameter: 34,
                    formatter: NeoverbFormat.percent
                )
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.05))
            .cornerRadius(10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08), lineWidth: 1))

            // Tall Vertical Dry/Wet & Level Sliders
            HStack(spacing: 12) {
                NeoverbVerticalFader(
                    title: "Dry/Wet",
                    value: $params.dryWet,
                    range: 0...100,
                    defaultValue: 22.0,
                    centerZero: nil,
                    accent: reflectionsAccent,
                    formatter: NeoverbFormat.percent
                )
                NeoverbVerticalFader(
                    title: "Level",
                    value: $params.outputLevelDb,
                    range: -24...6,
                    defaultValue: 0.0,
                    centerZero: 0.0,
                    accent: hallAccent,
                    formatter: NeoverbFormat.db
                )
            }
            .frame(height: 128)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.05))
            .cornerRadius(10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08), lineWidth: 1))
        }
    }

    // MARK: - 4. Bottom Pre EQ / Reverb EQ Section

    private var activeBandsBinding: Binding<[NeoverbEqBandParams]> {
        activeEqTab == .preEq ? $params.preEqBands : $params.reverbEqBands
    }

    private var activeTabColor: Color {
        activeEqTab == .preEq ? reflectionsAccent : plateAccent
    }

    private var inactiveBands: [NeoverbEqBandParams] {
        activeEqTab == .preEq ? params.reverbEqBands : params.preEqBands
    }

    private var inactiveEqEnabled: Bool {
        activeEqTab == .preEq ? params.reverbEqEnabled : params.preEqEnabled
    }

    private var bottomEqSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            // EQ Tabs & Right Toolbar
            HStack(spacing: 10) {
                eqTabButton(
                    tab: .preEq,
                    title: NeoverbEqTab.preEq.localizedTitle,
                    isEnabled: $params.preEqEnabled,
                    accent: reflectionsAccent
                )
                eqTabButton(
                    tab: .reverbEq,
                    title: NeoverbEqTab.reverbEq.localizedTitle,
                    isEnabled: $params.reverbEqEnabled,
                    accent: plateAccent
                )

                Text(Loc.t("虚线为另一路 EQ 实时叠加曲线", "Dashed overlay shows secondary EQ"))
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                    .lineLimit(1)

                Spacer()

                // Amount Slider
                HStack(spacing: 6) {
                    Text("Amount")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(.secondary)
                    Slider(value: $params.eqAmount, in: 0...100)
                        .frame(width: 88)
                        .tint(activeTabColor)
                    Text(NeoverbFormat.percent(params.eqAmount))
                        .font(.system(size: 10.5, design: .monospaced))
                        .monospacedDigit()
                        .frame(width: 36, alignment: .trailing)
                }

                Button("Auto Cut") {
                    applyAutoCut(for: activeEqTab)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)
                .help(Loc.t("自动修剪当前 EQ 页面的低频浑浊与高频刺耳", "Automatically trim mud and harshness for the active EQ tab"))

                Button {
                    params.unmaskEnabled.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(params.unmaskEnabled ? reflectionsAccent : Color.gray.opacity(0.45))
                            .frame(width: 6, height: 6)
                        Text("Unmask")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(params.unmaskEnabled ? reflectionsAccent.opacity(0.24) : Color.white.opacity(0.06))
                    .foregroundColor(params.unmaskEnabled ? .white : .secondary)
                    .cornerRadius(6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(params.unmaskEnabled ? reflectionsAccent.opacity(0.70) : Color.white.opacity(0.10), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .help(Loc.t("启用/停用干湿声动态避让 (Unmask)", "Toggle dynamic dry/wet unmasking"))
            }

            // Interactive 3-Node EQ Canvas
            NeoverbEqCanvas(
                bands: activeBandsBinding,
                overlayBands: inactiveBands,
                activeEnabled: activeEqTab == .preEq ? params.preEqEnabled : params.reverbEqEnabled,
                overlayEnabled: inactiveEqEnabled,
                amountPercent: params.eqAmount,
                selectedBandIndex: $selectedEqBandIndex,
                activeAccent: activeTabColor,
                overlayAccent: activeEqTab == .preEq ? plateAccent : reflectionsAccent
            )
            .frame(height: 162)

            // Bottom Band Readout: Shape · Freq · Gain · Q
            eqBandReadoutBar
        }
        .padding(12)
        .background(Color.black.opacity(0.24))
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private func eqTabButton(tab: NeoverbEqTab, title: String, isEnabled: Binding<Bool>, accent: Color) -> some View {
        let isSelected = activeEqTab == tab
        return HStack(spacing: 5) {
            Button {
                isEnabled.wrappedValue.toggle()
            } label: {
                Circle()
                    .fill(isEnabled.wrappedValue ? accent : Color.gray.opacity(0.4))
                    .frame(width: 7, height: 7)
            }
            .buttonStyle(.plain)
            .help(Loc.t("启用/停用 \(title)", "Toggle \(title)"))

            Button {
                activeEqTab = tab
            } label: {
                Text(title)
                    .font(.system(size: 11, weight: isSelected ? .bold : .medium))
                    .foregroundColor(isSelected ? .white : .secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(isSelected ? accent.opacity(0.24) : Color.white.opacity(0.05))
        .cornerRadius(6)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(isSelected ? accent.opacity(0.65) : Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private var eqBandReadoutBar: some View {
        let bands = activeBandsBinding.wrappedValue
        let safeIdx = min(max(selectedEqBandIndex, 0), max(0, bands.count - 1))
        let nodeColors: [Color] = [reflectionsAccent, plateAccent, hallAccent]

        return HStack(spacing: 10) {
            // 3 compact band pills
            HStack(spacing: 6) {
                ForEach(Array(bands.enumerated()), id: \.offset) { idx, band in
                    let isSel = idx == safeIdx
                    let c = nodeColors[idx % nodeColors.count]
                    Button {
                        selectedEqBandIndex = idx
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(band.enabled ? c : Color.gray.opacity(0.4))
                                .frame(width: 6, height: 6)
                            Text("\(band.shape.shortName) · \(NeoverbFormat.freq(band.freqHz)) · \(band.shape.supportsGain ? NeoverbFormat.db(band.gainDb) : "0.0 dB") · Q \(String(format: "%.2f", band.q))")
                                .font(.system(size: 10, design: .monospaced))
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(isSel ? c.opacity(0.20) : Color.white.opacity(0.04))
                        .cornerRadius(6)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(isSel ? c.opacity(0.75) : Color.white.opacity(0.06), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer(minLength: 4)

            // Selected Band Controls: Shape Picker + Band Enable + Q Slider
            if bands.indices.contains(safeIdx) {
                let bandBinding = Binding<NeoverbEqBandParams>(
                    get: {
                        let arr = activeBandsBinding.wrappedValue
                        return arr.indices.contains(safeIdx) ? arr[safeIdx] : NeoverbEqBandParams(id: safeIdx, shape: .bell, freqHz: 1000)
                    },
                    set: { newVal in
                        if activeBandsBinding.wrappedValue.indices.contains(safeIdx) {
                            activeBandsBinding.wrappedValue[safeIdx] = newVal
                        }
                    }
                )

                HStack(spacing: 8) {
                    Button {
                        bandBinding.wrappedValue.enabled.toggle()
                    } label: {
                        Text(bandBinding.wrappedValue.enabled ? "ON" : "OFF")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(bandBinding.wrappedValue.enabled ? activeTabColor.opacity(0.26) : Color.white.opacity(0.06))
                            .cornerRadius(4)
                    }
                    .buttonStyle(.plain)

                    Menu {
                        ForEach(NeoverbEqShape.allCases) { shape in
                            Button(shape.localizedTitle) {
                                bandBinding.wrappedValue.shape = shape
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text(bandBinding.wrappedValue.shape.localizedTitle)
                                .font(.system(size: 10.5, weight: .medium))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8.5))
                                .foregroundColor(.secondary)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.07))
                        .cornerRadius(5)
                    }
                    .menuStyle(.borderlessButton)
                    .help(Loc.t("选择滤波器类型", "Select EQ filter shape"))

                    HStack(spacing: 4) {
                        Text("Q")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.secondary)
                        Slider(value: bandBinding.q, in: 0.25...8.0)
                            .frame(width: 68)
                            .tint(activeTabColor)
                        Text(String(format: "%.2f", bandBinding.wrappedValue.q))
                            .font(.system(size: 10, design: .monospaced))
                            .monospacedDigit()
                            .frame(width: 32, alignment: .trailing)
                    }
                }
            }
        }
    }

    // MARK: - Helpers & Actions

    private func sectionBadge(_ title: String, color: Color) -> some View {
        Text(title)
            .font(.system(size: 9.5, weight: .bold))
            .tracking(0.8)
            .foregroundColor(color.opacity(0.9))
    }

    private var engineDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.08))
            .frame(width: 1, height: 64)
    }

    private func applyPreset(_ preset: NeoverbUiPresetItem) {
        let keepEnabled = params.enabled
        params = preset.params
        params.enabled = keepEnabled
        params.normalizeEqBands()
        onPresetApplied?(preset)
    }

    private func stepPreset(by delta: Int) {
        let all = NeoverbUiPresetItem.allPresets
        guard !all.isEmpty else { return }
        let currentDisplay = NeoverbUiPresetItem.localizedPresetName(params.presetName)
        let idx = all.firstIndex(where: { NeoverbUiPresetItem.localizedPresetName($0.name) == currentDisplay }) ?? 0
        let nextIdx = (idx + delta + all.count) % all.count
        applyPreset(all[nextIdx])
    }

    private func applyAutoCut(for tab: NeoverbEqTab) {
        switch tab {
        case .preEq:
            params.preEqEnabled = true
            params.preEqBands = [
                NeoverbEqBandParams(id: 0, enabled: true, shape: .highPass, freqHz: 135.0, gainDb: 0.0, q: 0.71),
                NeoverbEqBandParams(id: 1, enabled: true, shape: .bell, freqHz: 340.0, gainDb: -2.6, q: 1.25),
                NeoverbEqBandParams(id: 2, enabled: true, shape: .lowPass, freqHz: 10800.0, gainDb: 0.0, q: 0.71)
            ]
        case .reverbEq:
            params.reverbEqEnabled = true
            params.reverbEqBands = [
                NeoverbEqBandParams(id: 0, enabled: true, shape: .highPass, freqHz: 185.0, gainDb: 0.0, q: 0.71),
                NeoverbEqBandParams(id: 1, enabled: true, shape: .bell, freqHz: 420.0, gainDb: -3.0, q: 1.15),
                NeoverbEqBandParams(id: 2, enabled: true, shape: .lowPass, freqHz: 8600.0, gainDb: 0.0, q: 0.71)
            ]
        }
    }

    private func importIzotopeJson() {
        let panel = NSOpenPanel()
        panel.title = Loc.t("导入 iZotope Neoverb JSON 预设", "Import iZotope Neoverb JSON Preset")
        panel.prompt = Loc.t("导入", "Import")
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            if let imported = NeoverbJsonImporter.importFromData(data, fileName: url.lastPathComponent, current: params) {
                params = imported
                importFeedbackText = Loc.t("已导入: \(url.lastPathComponent)", "Imported: \(url.lastPathComponent)")
            } else {
                importFeedbackText = Loc.t("JSON 格式不支持", "Unsupported JSON")
            }
        } catch {
            importFeedbackText = Loc.t("读取失败", "Read failed")
        }
    }
}

// MARK: - Modular Component: NeoverbRotaryKnob

public struct NeoverbRotaryKnob: View {
    public let title: String
    @Binding public var value: Double
    public let range: ClosedRange<Double>
    public let defaultValue: Double
    public let accent: Color
    public var diameter: CGFloat
    public var isLogarithmic: Bool
    public var isLargeSpaceKnob: Bool
    public let formatter: (Double) -> String

    @State private var dragStartNorm: Double? = nil

    public init(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        defaultValue: Double,
        accent: Color,
        diameter: CGFloat = 34,
        isLogarithmic: Bool = false,
        isLargeSpaceKnob: Bool = false,
        formatter: @escaping (Double) -> String
    ) {
        self.title = title
        self._value = value
        self.range = range
        self.defaultValue = defaultValue
        self.accent = accent
        self.diameter = diameter
        self.isLogarithmic = isLogarithmic
        self.isLargeSpaceKnob = isLargeSpaceKnob
        self.formatter = formatter
    }

    public var body: some View {
        let norm = NeoverbScale.normalized(value, range: range, logarithmic: isLogarithmic)
        // Map 0..1 to 135 deg (bottom-left) .. 405 deg (bottom-right) in SwiftUI clockwise coordinates
        let startTrim: CGFloat = 0.0
        let totalArcFraction: CGFloat = 0.75 // 270 deg out of 360

        VStack(spacing: 3) {
            ZStack {
                // Background track arc (270 deg rotated so gap sits at bottom)
                Circle()
                    .trim(from: startTrim, to: totalArcFraction)
                    .stroke(
                        Color.white.opacity(0.14),
                        style: StrokeStyle(lineWidth: isLargeSpaceKnob ? 4.2 : 3.0, lineCap: .round)
                    )
                    .rotationEffect(.degrees(135))

                // Active value arc
                Circle()
                    .trim(from: startTrim, to: max(0.005, totalArcFraction * CGFloat(norm)))
                    .stroke(
                        accent,
                        style: StrokeStyle(lineWidth: isLargeSpaceKnob ? 4.2 : 3.0, lineCap: .round)
                    )
                    .rotationEffect(.degrees(135))
                    .shadow(color: accent.opacity(0.45), radius: 3)

                // Inner knob body
                let innerSize = diameter - (isLargeSpaceKnob ? 12 : 9)
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color.white.opacity(0.14), Color.black.opacity(0.55)],
                            center: .topLeading,
                            startRadius: 2,
                            endRadius: innerSize
                        )
                    )
                    .frame(width: innerSize, height: innerSize)
                    .overlay(
                        Circle().stroke(Color.white.opacity(0.14), lineWidth: 0.8)
                    )

                // Pointer indicator rotating from -135 deg to +135 deg
                let angleDeg = -135.0 + norm * 270.0
                Capsule()
                    .fill(Color.white)
                    .frame(width: isLargeSpaceKnob ? 2.4 : 2.0, height: innerSize * 0.34)
                    .offset(y: -(innerSize * 0.28))
                    .rotationEffect(.degrees(angleDeg))
            }
            .frame(width: diameter, height: diameter)
            .contentShape(Circle())
            .onTapGesture(count: 2) {
                value = NeoverbScale.clamp(defaultValue, to: range)
            }
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { drag in
                        if dragStartNorm == nil {
                            dragStartNorm = NeoverbScale.normalized(value, range: range, logarithmic: isLogarithmic)
                        }
                        let base = dragStartNorm ?? norm
                        let delta = (-drag.translation.height + drag.translation.width * 0.45) / 145.0
                        let nextNorm = NeoverbScale.clamp(base + delta, to: 0...1)
                        value = NeoverbScale.value(fromNormalized: nextNorm, range: range, logarithmic: isLogarithmic)
                    }
                    .onEnded { _ in
                        dragStartNorm = nil
                    }
            )

            Text(title)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundColor(.secondary)
                .lineLimit(1)

            Text(formatter(value))
                .font(.system(size: 9.5, design: .monospaced))
                .monospacedDigit()
                .foregroundColor(.primary.opacity(0.92))
                .lineLimit(1)
        }
    }
}

// MARK: - Modular Component: NeoverbToneGauge

public struct NeoverbToneGauge: View {
    public let title: String
    @Binding public var value: Double
    public let range: ClosedRange<Double>
    public let defaultValue: Double
    public let accent: Color
    public var isLogarithmic: Bool
    public let formatter: (Double) -> String

    public init(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        defaultValue: Double,
        accent: Color,
        isLogarithmic: Bool = true,
        formatter: @escaping (Double) -> String
    ) {
        self.title = title
        self._value = value
        self.range = range
        self.defaultValue = defaultValue
        self.accent = accent
        self.isLogarithmic = isLogarithmic
        self.formatter = formatter
    }

    public var body: some View {
        let norm = NeoverbScale.normalized(value, range: range, logarithmic: isLogarithmic)

        GeometryReader { geo in
            let w = max(40, geo.size.width)
            let fillW = max(4, CGFloat(norm) * w)

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color.black.opacity(0.34))

                RoundedRectangle(cornerRadius: 5)
                    .fill(
                        LinearGradient(
                            colors: [accent.opacity(0.24), accent.opacity(0.55)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: fillW)

                // Glowing handle tick
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(accent)
                    .frame(width: 2.5, height: geo.size.height - 4)
                    .offset(x: min(max(0, fillW - 2.5), w - 3))

                HStack {
                    Text(title)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.white.opacity(0.84))
                    Spacer()
                    Text(formatter(value))
                        .font(.system(size: 10, design: .monospaced))
                        .monospacedDigit()
                        .foregroundColor(.white.opacity(0.95))
                }
                .padding(.horizontal, 8)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(Color.white.opacity(0.10), lineWidth: 1)
            )
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                value = NeoverbScale.clamp(defaultValue, to: range)
            }
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { drag in
                        let t = NeoverbScale.clamp(Double(drag.location.x / w), to: 0...1)
                        value = NeoverbScale.value(fromNormalized: t, range: range, logarithmic: isLogarithmic)
                    }
            )
        }
        .frame(height: 22)
    }
}

// MARK: - Modular Component: NeoverbModPad

public struct NeoverbModPad: View {
    @Binding public var mode: NeoverbModMode
    @Binding public var rateHz: Double
    @Binding public var depth: Double
    public let accent: Color

    private let rateRange: ClosedRange<Double> = 0.05...5.0
    private let depthRange: ClosedRange<Double> = 0...100

    public init(
        mode: Binding<NeoverbModMode>,
        rateHz: Binding<Double>,
        depth: Binding<Double>,
        accent: Color
    ) {
        self._mode = mode
        self._rateHz = rateHz
        self._depth = depth
        self.accent = accent
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text("Mod")
                    .font(.system(size: 10.5, weight: .bold))
                Spacer()
                ForEach(NeoverbModMode.allCases) { m in
                    Button {
                        mode = m
                    } label: {
                        Text(m.localizedTitle)
                            .font(.system(size: 9.5, weight: mode == m ? .semibold : .regular))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(mode == m ? accent.opacity(0.28) : Color.white.opacity(0.06))
                            .foregroundColor(mode == m ? .white : .secondary)
                            .cornerRadius(4)
                    }
                    .buttonStyle(.plain)
                }
            }

            GeometryReader { geo in
                let w = max(40, geo.size.width)
                let h = max(40, geo.size.height)
                let normX = NeoverbScale.normalized(rateHz, range: rateRange, logarithmic: true)
                let normY = NeoverbScale.normalized(depth, range: depthRange, logarithmic: false)
                let px = CGFloat(normX) * w
                let py = CGFloat(1.0 - normY) * h

                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.black.opacity(0.38))

                    Canvas { context, size in
                        // Subtle 4x4 grid
                        for i in 1..<4 {
                            let gx = size.width * CGFloat(i) / 4.0
                            let gy = size.height * CGFloat(i) / 4.0
                            var vPath = Path()
                            vPath.move(to: CGPoint(x: gx, y: 0))
                            vPath.addLine(to: CGPoint(x: gx, y: size.height))
                            context.stroke(vPath, with: .color(.white.opacity(0.06)), lineWidth: 1)

                            var hPath = Path()
                            hPath.move(to: CGPoint(x: 0, y: gy))
                            hPath.addLine(to: CGPoint(x: size.width, y: gy))
                            context.stroke(hPath, with: .color(.white.opacity(0.06)), lineWidth: 1)
                        }

                        // Waveform hint curve reflecting Rate & Depth
                        var wave = Path()
                        let cycles = 1.0 + normX * 4.5
                        let amp = size.height * 0.36 * CGFloat(normY)
                        let midY = size.height * 0.5
                        let steps = 48
                        for s in 0...steps {
                            let t = Double(s) / Double(steps)
                            let x = CGFloat(t) * size.width
                            let sample: Double
                            if mode == .sine {
                                sample = sin(t * cycles * 2.0 * .pi)
                            } else {
                                let stepIdx = floor(t * cycles * 3.0)
                                sample = sin(stepIdx * 2.17 + 0.6)
                            }
                            let y = midY - CGFloat(sample) * amp
                            if s == 0 {
                                wave.move(to: CGPoint(x: x, y: y))
                            } else {
                                wave.addLine(to: CGPoint(x: x, y: y))
                            }
                        }
                        context.stroke(wave, with: .color(accent.opacity(0.32)), lineWidth: 1.4)

                        // Crosshair
                        var ch = Path()
                        ch.move(to: CGPoint(x: px, y: 0))
                        ch.addLine(to: CGPoint(x: px, y: size.height))
                        ch.move(to: CGPoint(x: 0, y: py))
                        ch.addLine(to: CGPoint(x: size.width, y: py))
                        context.stroke(ch, with: .color(accent.opacity(0.24)), lineWidth: 1)
                    }

                    Circle()
                        .fill(accent)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(Color.white, lineWidth: 1.4))
                        .shadow(color: accent.opacity(0.6), radius: 3)
                        .position(x: min(max(5, px), w - 5), y: min(max(5, py), h - 5))
                }
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.10), lineWidth: 1))
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    rateHz = 0.65
                    depth = 28.0
                }
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { drag in
                            let nx = NeoverbScale.clamp(Double(drag.location.x / w), to: 0...1)
                            let ny = NeoverbScale.clamp(1.0 - Double(drag.location.y / h), to: 0...1)
                            rateHz = NeoverbScale.value(fromNormalized: nx, range: rateRange, logarithmic: true)
                            depth = NeoverbScale.value(fromNormalized: ny, range: depthRange, logarithmic: false)
                        }
                )
            }
            .frame(height: 82)

            HStack {
                Text(NeoverbFormat.rateHz(rateHz))
                Spacer()
                Text(NeoverbFormat.percent(depth))
            }
            .font(.system(size: 9.5, design: .monospaced))
            .monospacedDigit()
            .foregroundColor(.secondary)
        }
        .padding(8)
        .background(Color.white.opacity(0.05))
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }
}

// MARK: - Modular Component: NeoverbBlendTriangle

public struct NeoverbBlendTriangle: View {
    @Binding public var blendX: Double
    @Binding public var blendY: Double
    public let reflectionsLabel: String
    public let tail1Label: String
    public let tail2Label: String
    public let reflectionsColor: Color
    public let tail1Color: Color
    public let tail2Color: Color

    public init(
        blendX: Binding<Double>,
        blendY: Binding<Double>,
        reflectionsLabel: String,
        tail1Label: String,
        tail2Label: String,
        reflectionsColor: Color,
        tail1Color: Color,
        tail2Color: Color
    ) {
        self._blendX = blendX
        self._blendY = blendY
        self.reflectionsLabel = reflectionsLabel
        self.tail1Label = tail1Label
        self.tail2Label = tail2Label
        self.reflectionsColor = reflectionsColor
        self.tail1Color = tail1Color
        self.tail2Color = tail2Color
    }

    public var body: some View {
        let clamped = NeoverbBlendGeometry.clampInsideTriangle(x: blendX, y: blendY)
        let weights = NeoverbBlendGeometry.barycentricWeights(x: clamped.x, y: clamped.y)

        VStack(spacing: 8) {
            HStack {
                Text("Blend Pad")
                    .font(.system(size: 11, weight: .bold))
                Spacer()
                Text("3-Engine")
                    .font(.system(size: 9.5))
                    .foregroundColor(.secondary)
            }

            Text(reflectionsLabel)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(reflectionsColor)

            GeometryReader { geo in
                let pad: CGFloat = 10
                let w = max(60, geo.size.width - pad * 2)
                let h = max(60, geo.size.height - pad * 2)
                let topPt = CGPoint(x: pad + w * 0.5, y: pad)
                let leftPt = CGPoint(x: pad, y: pad + h)
                let rightPt = CGPoint(x: pad + w, y: pad + h)
                let puckPt = CGPoint(
                    x: pad + CGFloat(clamped.x) * w,
                    y: pad + CGFloat(1.0 - clamped.y) * h
                )

                ZStack {
                    Canvas { context, _ in
                        var tri = Path()
                        tri.move(to: topPt)
                        tri.addLine(to: rightPt)
                        tri.addLine(to: leftPt)
                        tri.closeSubpath()

                        context.fill(
                            tri,
                            with: .linearGradient(
                                Gradient(colors: [
                                    reflectionsColor.opacity(0.18),
                                    Color.black.opacity(0.42)
                                ]),
                                startPoint: topPt,
                                endPoint: CGPoint(x: topPt.x, y: pad + h)
                            )
                        )
                        context.stroke(tri, with: .color(.white.opacity(0.22)), lineWidth: 1.2)

                        // Connecting lines from vertices to puck
                        var spokes = Path()
                        spokes.move(to: topPt); spokes.addLine(to: puckPt)
                        spokes.move(to: leftPt); spokes.addLine(to: puckPt)
                        spokes.move(to: rightPt); spokes.addLine(to: puckPt)
                        context.stroke(spokes, with: .color(.white.opacity(0.16)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }

                    // Vertex markers
                    Circle().fill(reflectionsColor).frame(width: 7, height: 7).position(topPt)
                    Circle().fill(tail1Color).frame(width: 7, height: 7).position(leftPt)
                    Circle().fill(tail2Color).frame(width: 7, height: 7).position(rightPt)

                    // Draggable puck
                    Circle()
                        .fill(Color.white)
                        .frame(width: 14, height: 14)
                        .overlay(
                            Circle()
                                .stroke(reflectionsColor, lineWidth: 2.2)
                        )
                        .shadow(color: .black.opacity(0.6), radius: 3)
                        .position(puckPt)
                }
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    blendX = 0.50
                    blendY = 0.34
                }
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { drag in
                            let rawX = Double((drag.location.x - pad) / w)
                            let rawY = 1.0 - Double((drag.location.y - pad) / h)
                            let next = NeoverbBlendGeometry.clampInsideTriangle(x: rawX, y: rawY)
                            blendX = next.x
                            blendY = next.y
                        }
                )
            }
            .frame(height: 142)

            HStack {
                Text(tail1Label)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(tail1Color)
                Spacer()
                Text(tail2Label)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(tail2Color)
            }

            // Live weight bar
            HStack(spacing: 4) {
                weightPill("R", weights.reflections, reflectionsColor)
                weightPill("T1", weights.tail1, tail1Color)
                weightPill("T2", weights.tail2, tail2Color)
            }
        }
        .padding(10)
        .frame(maxHeight: .infinity)
        .background(Color.white.opacity(0.05))
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }

    private func weightPill(_ prefix: String, _ weight: Double, _ color: Color) -> some View {
        Text("\(prefix) \(Int(round(weight * 100)))%")
            .font(.system(size: 9, weight: .semibold, design: .monospaced))
            .monospacedDigit()
            .foregroundColor(color)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 3)
            .background(color.opacity(0.12))
            .cornerRadius(4)
    }
}

// MARK: - Modular Component: NeoverbVerticalFader

public struct NeoverbVerticalFader: View {
    public let title: String
    @Binding public var value: Double
    public let range: ClosedRange<Double>
    public let defaultValue: Double
    public let centerZero: Double?
    public let accent: Color
    public let formatter: (Double) -> String

    public init(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        defaultValue: Double,
        centerZero: Double?,
        accent: Color,
        formatter: @escaping (Double) -> String
    ) {
        self.title = title
        self._value = value
        self.range = range
        self.defaultValue = defaultValue
        self.centerZero = centerZero
        self.accent = accent
        self.formatter = formatter
    }

    public var body: some View {
        let norm = NeoverbScale.normalized(value, range: range, logarithmic: false)

        VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundColor(.secondary)

            GeometryReader { geo in
                let h = max(40, geo.size.height)
                let yPos = CGFloat(1.0 - norm) * h
                let anchorNorm = centerZero.map { NeoverbScale.normalized($0, range: range, logarithmic: false) } ?? 0.0
                let anchorY = CGFloat(1.0 - anchorNorm) * h

                ZStack {
                    if let _ = centerZero {
                        Rectangle()
                            .fill(Color.white.opacity(0.20))
                            .frame(width: 14, height: 1)
                            .position(x: geo.size.width * 0.5, y: anchorY)
                    }

                    Capsule()
                        .fill(Color.black.opacity(0.45))
                        .frame(width: 5, height: h)
                        .overlay(Capsule().stroke(Color.white.opacity(0.10), lineWidth: 0.8))

                    let fillH = abs(yPos - anchorY)
                    let fillY = (yPos + anchorY) * 0.5
                    Capsule()
                        .fill(accent)
                        .frame(width: 5, height: max(2, fillH))
                        .position(x: geo.size.width * 0.5, y: fillY)

                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.white)
                        .frame(width: 16, height: 8)
                        .shadow(color: .black.opacity(0.45), radius: 2)
                        .position(x: geo.size.width * 0.5, y: yPos)
                }
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    value = NeoverbScale.clamp(defaultValue, to: range)
                }
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { drag in
                            let ny = NeoverbScale.clamp(1.0 - Double(drag.location.y / h), to: 0...1)
                            value = NeoverbScale.value(fromNormalized: ny, range: range, logarithmic: false)
                        }
                )
            }

            Text(formatter(value))
                .font(.system(size: 9.5, design: .monospaced))
                .monospacedDigit()
                .foregroundColor(.primary.opacity(0.92))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Modular Component: NeoverbEqCanvas

public struct NeoverbEqCanvas: View {
    @Binding public var bands: [NeoverbEqBandParams]
    public let overlayBands: [NeoverbEqBandParams]
    public let activeEnabled: Bool
    public let overlayEnabled: Bool
    public let amountPercent: Double
    @Binding public var selectedBandIndex: Int
    public let activeAccent: Color
    public let overlayAccent: Color

    private let freqRange: ClosedRange<Double> = 20...20000
    private let dbRange: ClosedRange<Double> = -18...18
    private let gridFreqs: [(Double, String)] = [
        (50, "50"), (100, "100"), (200, "200"), (500, "500"),
        (1000, "1k"), (2000, "2k"), (5000, "5k"), (10000, "10k")
    ]
    private let nodePalette: [Color] = [
        Color(red: 0.42, green: 0.80, blue: 0.98),
        Color(red: 0.67, green: 0.50, blue: 0.98),
        Color(red: 0.98, green: 0.52, blue: 0.48)
    ]

    public init(
        bands: Binding<[NeoverbEqBandParams]>,
        overlayBands: [NeoverbEqBandParams],
        activeEnabled: Bool,
        overlayEnabled: Bool,
        amountPercent: Double,
        selectedBandIndex: Binding<Int>,
        activeAccent: Color,
        overlayAccent: Color
    ) {
        self._bands = bands
        self.overlayBands = overlayBands
        self.activeEnabled = activeEnabled
        self.overlayEnabled = overlayEnabled
        self.amountPercent = amountPercent
        self._selectedBandIndex = selectedBandIndex
        self.activeAccent = activeAccent
        self.overlayAccent = overlayAccent
    }

    public var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let padX: CGFloat = 8
            let padY: CGFloat = 10
            let plotW = max(60, size.width - padX * 2)
            let plotH = max(40, size.height - padY * 2)

            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.black.opacity(0.35))

                Canvas { context, _ in
                    // Horizontal dB grid (-12, -6, 0, +6, +12)
                    for dbVal in [-12.0, -6.0, 0.0, 6.0, 12.0] {
                        let y = yForDb(dbVal, plotH: plotH, padY: padY)
                        var hLine = Path()
                        hLine.move(to: CGPoint(x: padX, y: y))
                        hLine.addLine(to: CGPoint(x: padX + plotW, y: y))
                        context.stroke(
                            hLine,
                            with: .color(dbVal == 0.0 ? .white.opacity(0.20) : .white.opacity(0.06)),
                            lineWidth: 1
                        )
                    }

                    // Vertical log-frequency grid
                    for (f, label) in gridFreqs {
                        let x = xForFreq(f, plotW: plotW, padX: padX)
                        var vLine = Path()
                        vLine.move(to: CGPoint(x: x, y: padY))
                        vLine.addLine(to: CGPoint(x: x, y: padY + plotH))
                        context.stroke(vLine, with: .color(.white.opacity(0.06)), lineWidth: 1)

                        let text = Text(label)
                            .font(.system(size: 8.5, design: .monospaced))
                            .foregroundColor(.white.opacity(0.35))
                        context.draw(text, at: CGPoint(x: x, y: padY + plotH - 5))
                    }

                    // Secondary EQ Overlay Curve (dashed)
                    if overlayEnabled {
                        let overlayPath = buildCurvePath(
                            bands: overlayBands,
                            amount: amountPercent,
                            plotW: plotW,
                            plotH: plotH,
                            padX: padX,
                            padY: padY
                        )
                        context.stroke(
                            overlayPath,
                            with: .color(overlayAccent.opacity(0.45)),
                            style: StrokeStyle(lineWidth: 1.4, dash: [4, 4])
                        )
                    }

                    // Active EQ Curve + Gradient Fill
                    let activePath = buildCurvePath(
                        bands: bands,
                        amount: activeEnabled ? amountPercent : 0.0,
                        plotW: plotW,
                        plotH: plotH,
                        padX: padX,
                        padY: padY
                    )
                    let zeroY = yForDb(0.0, plotH: plotH, padY: padY)
                    var fillPath = activePath
                    fillPath.addLine(to: CGPoint(x: padX + plotW, y: zeroY))
                    fillPath.addLine(to: CGPoint(x: padX, y: zeroY))
                    fillPath.closeSubpath()

                    context.fill(
                        fillPath,
                        with: .color(activeAccent.opacity(activeEnabled ? 0.16 : 0.05))
                    )
                    context.stroke(
                        activePath,
                        with: .color(activeAccent.opacity(activeEnabled ? 0.95 : 0.35)),
                        lineWidth: 2.0
                    )
                }

                // Interactive 3 EQ Nodes
                ForEach(Array(bands.enumerated()), id: \.offset) { idx, band in
                    let x = xForFreq(band.freqHz, plotW: plotW, padX: padX)
                    let visualDb = band.shape.supportsGain ? band.gainDb : 0.0
                    let y = yForDb(visualDb, plotH: plotH, padY: padY)
                    let color = nodePalette[idx % nodePalette.count]
                    let isSel = selectedBandIndex == idx

                    ZStack {
                        Circle()
                            .fill(band.enabled ? color : Color.gray)
                            .frame(width: isSel ? 17 : 14, height: isSel ? 17 : 14)
                            .overlay(
                                Circle().stroke(Color.white, lineWidth: isSel ? 2.0 : 1.2)
                            )
                            .shadow(color: color.opacity(0.6), radius: isSel ? 5 : 2)
                        Text("\(idx + 1)")
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundColor(.black.opacity(0.85))
                    }
                    .position(x: x, y: y)
                    .onTapGesture(count: 2) {
                        if bands.indices.contains(idx) {
                            bands[idx].gainDb = 0.0
                            bands[idx].q = 0.71
                        }
                    }
                    .onTapGesture {
                        selectedBandIndex = idx
                    }
                    .gesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { drag in
                                selectedBandIndex = idx
                                guard bands.indices.contains(idx) else { return }
                                let nx = NeoverbScale.clamp(Double((drag.location.x - padX) / plotW), to: 0...1)
                                let newFreq = NeoverbScale.value(fromNormalized: nx, range: freqRange, logarithmic: true)
                                bands[idx].freqHz = newFreq

                                let ny = NeoverbScale.clamp(1.0 - Double((drag.location.y - padY) / plotH), to: 0...1)
                                if bands[idx].shape.supportsGain {
                                    bands[idx].gainDb = NeoverbScale.value(fromNormalized: ny, range: dbRange, logarithmic: false)
                                } else {
                                    bands[idx].q = NeoverbScale.value(fromNormalized: ny, range: 0.35...4.0, logarithmic: false)
                                }
                            }
                    )
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            )
        }
    }

    private func xForFreq(_ freq: Double, plotW: CGFloat, padX: CGFloat) -> CGFloat {
        let t = NeoverbScale.normalized(freq, range: freqRange, logarithmic: true)
        return padX + CGFloat(t) * plotW
    }

    private func yForDb(_ db: Double, plotH: CGFloat, padY: CGFloat) -> CGFloat {
        let t = NeoverbScale.normalized(db, range: dbRange, logarithmic: false)
        return padY + CGFloat(1.0 - t) * plotH
    }

    private func buildCurvePath(
        bands: [NeoverbEqBandParams],
        amount: Double,
        plotW: CGFloat,
        plotH: CGFloat,
        padX: CGFloat,
        padY: CGFloat
    ) -> Path {
        var path = Path()
        let steps = 128
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let freq = NeoverbScale.value(fromNormalized: t, range: freqRange, logarithmic: true)
            let db = NeoverbEqMath.magnitudeDb(at: freq, bands: bands, amountPercent: amount)
            let x = padX + CGFloat(t) * plotW
            let y = yForDb(db, plotH: plotH, padY: padY)
            if i == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        return path
    }
}
