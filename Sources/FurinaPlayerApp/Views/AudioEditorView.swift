import SwiftUI
import AppKit
import UniformTypeIdentifiers
import FurinaCoreDSP
import FurinaAudioBridge

// MARK: - Editor Workbench Models

enum EditorWorkbenchTab: Int, CaseIterable, Identifiable {
    case waveform = 0
    case insight = 1
    case parametricEq = 2
    case spatialSpeed = 3
    case pluginRack = 4

    var id: Int { rawValue }

    var indexBadge: String { "\(rawValue + 1)" }

    var title: String {
        switch self {
        case .waveform: return Loc.t("波形编辑与响度", "Waveform & Loudness")
        case .insight: return Loc.t("Insight Pro 监测分析", "Insight Pro Metering")
        case .parametricEq: return Loc.t("参数均衡 & Mix Assistant", "Parametric EQ & Mix Assistant")
        case .spatialSpeed: return Loc.t("空间与变速", "Spatial & Time-Pitch")
        case .pluginRack: return Loc.t("VST3 / AU 效果架", "VST3 / AU Effect Rack")
        }
    }

    var subtitle: String {
        switch self {
        case .waveform: return Loc.t("波形剪辑、淡入淡出与标准化", "Trim, fades & normalization")
        case .insight: return Loc.t("响度 / 电平 / 声场 / 频谱 / 语谱", "Loudness / Levels / Field / Spectrum")
        case .parametricEq: return Loc.t("10段参数EQ · 智能混音 · AutoEq", "10-Band EQ · Mix Assistant · AutoEQ")
        case .spatialSpeed: return Loc.t("空间声场工作台与高保真变速变调", "Neoverb workbench & WSOLA speed/pitch")
        case .pluginRack: return Loc.t("Audition 式插件机架", "Audition-style plugin rack")
        }
    }

    var icon: String {
        switch self {
        case .waveform: return "waveform"
        case .insight: return "chart.xyaxis.line"
        case .parametricEq: return "slider.vertical.3"
        case .spatialSpeed: return "sparkles"
        case .pluginRack: return "puzzlepiece.extension"
        }
    }
}

enum EditorInsightModule: String, CaseIterable, Identifiable {
    case loudness = "Loudness"
    case levels = "Levels"
    case soundField = "Sound Field"
    case history = "History"
    case spectrum = "Spectrum"
    case spectrogram = "Spectrogram"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .loudness: return Loc.t("响度", "Loudness")
        case .levels: return Loc.t("电平", "Levels")
        case .soundField: return Loc.t("声场", "Sound Field")
        case .history: return Loc.t("历史曲线", "History")
        case .spectrum: return Loc.t("频谱", "Spectrum")
        case .spectrogram: return Loc.t("语谱", "Spectrogram")
        }
    }

    var systemImage: String {
        switch self {
        case .loudness: return "speaker.wave.3.fill"
        case .levels: return "chart.bar.fill"
        case .soundField: return "scope"
        case .history: return "waveform.path.ecg"
        case .spectrum: return "waveform.path"
        case .spectrogram: return "cube.transparent"
        }
    }
}

enum EditorSoundFieldMode: String, CaseIterable, Identifiable {
    case polarSample = "Polar Sample"
    case polarLevel = "Polar Level"
    case lissajous = "Lissajous"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .polarSample: return Loc.t("极坐标采样", "Polar Sample")
        case .polarLevel: return Loc.t("极坐标电平", "Polar Level")
        case .lissajous: return Loc.t("李萨如", "Lissajous")
        }
    }
}

enum EditorSpectrogramCameraAngle: String, CaseIterable, Identifiable {
    case frontHigh = "Front High"
    case frontLow = "Front Low"
    case diagonal = "Diagonal"
    case sideLow = "Side Low"
    case sideHigh = "Side High"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .frontHigh: return Loc.t("前高", "Front High")
        case .frontLow: return Loc.t("前低", "Front Low")
        case .diagonal: return Loc.t("斜角", "Diagonal")
        case .sideLow: return Loc.t("侧低", "Side Low")
        case .sideHigh: return Loc.t("侧高", "Side High")
        }
    }

    var projectionAnglesDeg: (yaw: Double, pitch: Double) {
        switch self {
        case .frontHigh: return (8.0, 54.0)
        case .frontLow: return (6.0, 22.0)
        case .diagonal: return (-38.0, 34.0)
        case .sideLow: return (-72.0, 22.0)
        case .sideHigh: return (-68.0, 52.0)
        }
    }
}

enum EditorLoudnessTargetPreset: String, CaseIterable, Identifiable {
    case streaming = "Target: Streaming (-14 LUFS)"
    case apple = "Target: Apple Sound Check (-16 LUFS)"
    case ebuR128 = "Target: EBU R128 (-23 LUFS)"
    case atscA85 = "Target: ATSC A/85 (-24 LUFS)"
    case cdLoud = "Target: CD / Loud (-9 LUFS)"
    case custom = "Target: Custom"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .streaming: return Loc.t("目标: 流媒体 (-14 LUFS)", "Target: Streaming (-14 LUFS)")
        case .apple: return Loc.t("目标: Apple 音量平衡 (-16 LUFS)", "Target: Apple Sound Check (-16 LUFS)")
        case .ebuR128: return Loc.t("目标: EBU R128 (-23 LUFS)", "Target: EBU R128 (-23 LUFS)")
        case .atscA85: return Loc.t("目标: ATSC A/85 (-24 LUFS)", "Target: ATSC A/85 (-24 LUFS)")
        case .cdLoud: return Loc.t("目标: CD / 高响度 (-9 LUFS)", "Target: CD / Loud (-9 LUFS)")
        case .custom: return Loc.t("目标: 自定义", "Target: Custom")
        }
    }

    var defaultLufs: Double {
        switch self {
        case .streaming: return -14.0
        case .apple: return -16.0
        case .ebuR128: return -23.0
        case .atscA85: return -24.0
        case .cdLoud: return -9.0
        case .custom: return -14.0
        }
    }
}

private func extractInsightFloats<T>(_ field: inout T, count: Int) -> [Float] {
    withUnsafePointer(to: &field) { ptr in
        ptr.withMemoryRebound(to: Float.self, capacity: count) {
            Array(UnsafeBufferPointer(start: $0, count: count))
        }
    }
}

struct EditorInsightTelemetry {
    var shortTermLufs: Float = -70.0
    var integratedLufs: Float = -70.0
    var momentaryLufs: Float = -70.0
    var lraLu: Float = 0.0
    var truePeakDb: Float = -90.0
    var peakLeftDb: Float = -90.0
    var peakRightDb: Float = -90.0
    var rmsLeftDb: Float = -90.0
    var rmsRightDb: Float = -90.0
    var peakHoldLeftDb: Float = -90.0
    var peakHoldRightDb: Float = -90.0
    var phaseCorrelation: Float = 1.0
    var stereoBalance: Float = 0.0
    var sampleRate: Int32 = 48000
    var fftSize: Int32 = 8192
    var specCols: Int32 = 64
    var specBins: Int32 = 128
    var historyCount: Int32 = 0
    var spectrumBins: [Float] = [Float](repeating: 0.0, count: 128)
    var spectrumPeakHold: [Float] = [Float](repeating: 0.0, count: 128)
    var vectorPoints: [Float] = [Float](repeating: 0.0, count: 1024)
    var vectorTrail: [[Float]] = []
    var polarLevel: [Float] = [Float](repeating: 0.0, count: 64)
    var historyInt: [Float] = []
    var historyShort: [Float] = []
    var historyMom: [Float] = []
    var spectrogramRows: [[Float]] = []
    var hasAnySignal: Bool = false

    mutating func reset() {
        shortTermLufs = -70.0
        integratedLufs = -70.0
        momentaryLufs = -70.0
        lraLu = 0.0
        truePeakDb = -90.0
        peakLeftDb = -90.0
        peakRightDb = -90.0
        rmsLeftDb = -90.0
        rmsRightDb = -90.0
        peakHoldLeftDb = -90.0
        peakHoldRightDb = -90.0
        phaseCorrelation = 1.0
        stereoBalance = 0.0
        sampleRate = 48000
        fftSize = 8192
        specCols = 64
        specBins = 128
        historyCount = 0
        spectrumBins = [Float](repeating: 0.0, count: 128)
        spectrumPeakHold = [Float](repeating: 0.0, count: 128)
        vectorPoints = [Float](repeating: 0.0, count: 1024)
        vectorTrail.removeAll()
        polarLevel = [Float](repeating: 0.0, count: 64)
        historyInt.removeAll()
        historyShort.removeAll()
        historyMom.removeAll()
        spectrogramRows.removeAll()
        hasAnySignal = false
    }

    mutating func ingest(frame: FurinaInsightProFrame) {
        var f = frame
        let sr = f.sampleRate > 0 ? f.sampleRate : 48000
        let fft = f.fftSize > 0 ? f.fftSize : 8192
        let cols = max(0, min(64, Int(f.specCols)))
        let bins = max(0, min(128, Int(f.specBins)))
        let hCount = max(0, min(240, Int(f.historyCount)))

        let spec = extractInsightFloats(&f.spectrumBins, count: 128)
        let peakHold = extractInsightFloats(&f.spectrumPeakHold, count: 128)
        let vec = extractInsightFloats(&f.vectorPoints, count: 1024)
        let polar = extractInsightFloats(&f.polarLevel, count: 64)
        let hIntRaw = extractInsightFloats(&f.historyInt, count: 240)
        let hShortRaw = extractInsightFloats(&f.historyShort, count: 240)
        let hMomRaw = extractInsightFloats(&f.historyMom, count: 240)
        let specGridRaw: [Float] = withUnsafePointer(to: &f) { framePtr in
            guard let momOffset = MemoryLayout<FurinaInsightProFrame>.offset(of: \FurinaInsightProFrame.historyMom) else {
                return [Float](repeating: 0.0, count: 64 * 128)
            }
            let specOffset = momOffset + 240 * MemoryLayout<Float>.stride
            let count = 64 * 128
            let neededBytes = specOffset + count * MemoryLayout<Float>.stride
            guard MemoryLayout<FurinaInsightProFrame>.size >= neededBytes else {
                return [Float](repeating: 0.0, count: count)
            }
            let floatPtr = UnsafeRawPointer(framePtr).advanced(by: specOffset).assumingMemoryBound(to: Float.self)
            return Array(UnsafeBufferPointer(start: floatPtr, count: count))
        }

        let signalPresent = hCount > 0
            || f.shortTermLufs > -69.5
            || f.momentaryLufs > -69.5
            || f.peakLeftDb > -89.5
            || f.peakRightDb > -89.5
            || f.truePeakDb > -89.5
            || (spec.max() ?? 0.0) > 0.02

        if !signalPresent {
            reset()
            sampleRate = sr
            fftSize = fft
            return
        }

        shortTermLufs = f.shortTermLufs.isFinite ? f.shortTermLufs : -70.0
        integratedLufs = f.integratedLufs.isFinite ? f.integratedLufs : -70.0
        momentaryLufs = f.momentaryLufs.isFinite ? f.momentaryLufs : -70.0
        lraLu = f.lraLu.isFinite ? max(0.0, f.lraLu) : 0.0
        truePeakDb = f.truePeakDb.isFinite ? f.truePeakDb : -90.0
        peakLeftDb = f.peakLeftDb.isFinite ? f.peakLeftDb : -90.0
        peakRightDb = f.peakRightDb.isFinite ? f.peakRightDb : -90.0
        rmsLeftDb = f.rmsLeftDb.isFinite ? f.rmsLeftDb : -90.0
        rmsRightDb = f.rmsRightDb.isFinite ? f.rmsRightDb : -90.0
        peakHoldLeftDb = f.peakHoldLeftDb.isFinite ? f.peakHoldLeftDb : peakLeftDb
        peakHoldRightDb = f.peakHoldRightDb.isFinite ? f.peakHoldRightDb : peakRightDb
        phaseCorrelation = f.phaseCorrelation.isFinite ? max(-1.0, min(1.0, f.phaseCorrelation)) : 1.0
        stereoBalance = f.stereoBalance.isFinite ? max(-1.0, min(1.0, f.stereoBalance)) : 0.0
        sampleRate = sr
        fftSize = fft
        specCols = Int32(cols)
        specBins = Int32(bins)
        historyCount = Int32(hCount)
        spectrumBins = spec
        spectrumPeakHold = peakHold
        if hasAnySignal && vectorPoints.count == 1024 && vec != vectorPoints && vectorPoints.contains(where: { abs($0) > 1e-4 }) {
            vectorTrail.append(vectorPoints)
            if vectorTrail.count > 4 {
                vectorTrail.removeFirst(vectorTrail.count - 4)
            }
        }
        vectorPoints = vec
        polarLevel = polar
        historyInt = Array(hIntRaw.prefix(hCount))
        historyShort = Array(hShortRaw.prefix(hCount))
        historyMom = Array(hMomRaw.prefix(hCount))

        var rows: [[Float]] = []
        if cols > 0 && bins > 0 {
            rows.reserveCapacity(cols)
            for r in 0..<cols {
                let start = r * 128
                let end = min(specGridRaw.count, start + bins)
                if start < end {
                    rows.append(Array(specGridRaw[start..<end]))
                }
            }
        }
        spectrogramRows = rows
        hasAnySignal = true
    }

    static func snapshotSample() -> EditorInsightTelemetry {
        var t = EditorInsightTelemetry()
        t.shortTermLufs = -12.9
        t.integratedLufs = -15.6
        t.momentaryLufs = -10.5
        t.lraLu = 12.9
        t.truePeakDb = -2.1
        t.peakLeftDb = -4.2
        t.peakRightDb = -4.5
        t.rmsLeftDb = -12.4
        t.rmsRightDb = -12.6
        t.peakHoldLeftDb = -2.1
        t.peakHoldRightDb = -2.5
        t.phaseCorrelation = 0.78
        t.stereoBalance = 0.02
        t.sampleRate = 48000
        t.fftSize = 8192
        t.specCols = 64
        t.specBins = 128
        t.historyCount = 240

        var bins = [Float](repeating: 0.0, count: 128)
        var hold = [Float](repeating: 0.0, count: 128)
        for i in 0..<128 {
            let x = Float(i) / 127.0
            let shape = 0.56 * exp(-pow((x - 0.36) / 0.24, 2.0)) + 0.24 * exp(-pow((x - 0.68) / 0.22, 2.0))
            let ripple = 0.06 * sin(Float(i) * 0.42) + 0.04 * cos(Float(i) * 0.85)
            let val = max(0.10, min(0.92, 0.22 + shape + ripple))
            bins[i] = val
            hold[i] = min(0.97, val + 0.08 + 0.04 * abs(sin(Float(i) * 0.31)))
        }
        t.spectrumBins = bins
        t.spectrumPeakHold = hold

        func makeSampleCloudFrame(seedOffset: Float) -> [Float] {
            var vec = [Float](repeating: 0.0, count: 1024)
            for i in 0..<512 {
                let fi = Float(i)
                let phase = fi * 0.115 + seedOffset
                let env = 0.44 + 0.34 * sin(fi * 0.023 + seedOffset * 0.7) + 0.16 * cos(fi * 0.061)
                let mid = env * (0.64 * sin(phase) + 0.26 * cos(phase * 2.13 + 0.4) + 0.12 * sin(phase * 3.71))
                let side = env * (0.40 * cos(phase * 1.37 + 0.9) + 0.18 * sin(phase * 2.89 - 0.5))
                var l = (mid - side) * 0.70710678
                var r = (mid + side) * 0.70710678
                let mag = hypot(l, r)
                if mag > 0.94 {
                    let s = 0.94 / mag
                    l *= s
                    r *= s
                }
                vec[i * 2] = l
                vec[i * 2 + 1] = r
            }
            return vec
        }
        t.vectorTrail = [
            makeSampleCloudFrame(seedOffset: 0.0),
            makeSampleCloudFrame(seedOffset: 0.85),
            makeSampleCloudFrame(seedOffset: 1.70),
            makeSampleCloudFrame(seedOffset: 2.55)
        ]
        t.vectorPoints = makeSampleCloudFrame(seedOffset: 3.40)

        var polar = [Float](repeating: 0.0, count: 64)
        for i in 0..<64 {
            let norm = (Float(i) / 63.0) * 2.0 - 1.0
            polar[i] = max(0.08, 0.72 * exp(-norm * norm * 2.8) + 0.08 * cos(norm * 6.0))
        }
        t.polarLevel = polar

        var hInt = [Float](repeating: -20.0, count: 240)
        var hShort = [Float](repeating: -18.0, count: 240)
        var hMom = [Float](repeating: -16.0, count: 240)
        for i in 0..<240 {
            let p = Float(i) / 239.0
            hInt[i] = -26.0 + 10.4 * pow(p, 0.55)
            hShort[i] = hInt[i] + 2.4 * sin(p * 18.0) + 1.1 * cos(p * 7.0)
            hMom[i] = hShort[i] + 4.2 * sin(p * 42.0)
        }
        t.historyInt = hInt
        t.historyShort = hShort
        t.historyMom = hMom

        var rows: [[Float]] = []
        rows.reserveCapacity(64)
        for r in 0..<64 {
            let rf = Float(r) / 63.0
            var row = [Float](repeating: 0.0, count: 128)
            for b in 0..<128 {
                let bf = Float(b) / 127.0
                let ridge1 = 0.62 * exp(-pow((bf - 0.34 - 0.05 * sin(rf * 5.0)) / 0.16, 2.0))
                let ridge2 = 0.44 * exp(-pow((bf - 0.62 + 0.04 * cos(rf * 4.0)) / 0.14, 2.0))
                let mod = 0.12 * sin(rf * 10.0 + bf * 14.0)
                row[b] = max(0.04, min(0.96, 0.14 + ridge1 + ridge2 + mod))
            }
            rows.append(row)
        }
        t.spectrogramRows = rows
        t.hasAnySignal = true
        return t
    }
}

// MARK: - Neoverb Model <-> UI Params Adapter

private enum EditorNeoverbAdapter {
    static func uiParams(from m: FurinaNeoverbModel) -> NeoverbUiParams {
        let tail1: NeoverbTail1Flavor = {
            switch m.plateType {
            case 1: return .room
            case 2: return .mediumChamber
            default: return .plate
            }
        }()
        let tail2: NeoverbTail2Flavor = (m.hallType == 1) ? .largeChamber : .hall
        let mod: NeoverbModMode = (m.modMode == 1) ? .random : .sine

        return NeoverbUiParams(
            enabled: m.enabled,
            presetName: m.presetName,
            blendX: Double(m.blendX),
            blendY: Double(m.blendY),
            reflectionsSpace: Double(m.reflectionsSpace),
            reflectionsTimeMs: Double(m.reflectionsTimeMs),
            reflectionsSize: Double(m.reflectionsSize),
            reflectionsDiffusion: Double(m.reflectionsDiffusion),
            reflectionsAngle: Double(m.reflectionsAngle),
            reflectionsLowpassHz: Double(m.reflectionsLowpassHz),
            plateFlavor: tail1,
            plateSpaceSec: Double(m.plateSpace),
            plateTempoSync: m.plateSyncEnabled,
            plateTimeSec: Double(m.plateSpace),
            plateSize: Double(m.plateSize),
            plateDiffusion: Double(m.plateDiffusion),
            plateAttack: Double(m.plateAttackPct),
            plateCrossoverHz: Double(m.plateCrossoverHz),
            plateDampingHz: Double(m.plateDampingHz),
            hallFlavor: tail2,
            hallSpaceSec: Double(m.hallSpace),
            hallTempoSync: m.hallSyncEnabled,
            hallTimeSec: Double(m.hallSpace),
            hallSize: Double(m.hallSize),
            hallDiffusion: Double(m.hallDiffusion),
            hallAttack: Double(m.hallAttackPct),
            hallCrossoverHz: Double(m.hallCrossoverHz),
            hallDampingHz: Double(m.hallDampingHz),
            modMode: mod,
            modRateHz: Double(m.modRateHz),
            modDepth: Double(m.modDepthPct),
            preDelayMs: Double(m.preDelayMs),
            smooth: Double(m.smoothPct),
            dryWet: Double(m.dryWetPct),
            outputLevelDb: Double(m.levelDb),
            preEqEnabled: m.preEqEnabled,
            reverbEqEnabled: m.reverbEqEnabled,
            preEqBands: uiBands(from: m.preEqBands, fallback: NeoverbEqBandParams.defaultPreEqBands),
            reverbEqBands: uiBands(from: m.reverbEqBands, fallback: NeoverbEqBandParams.defaultReverbEqBands),
            eqAmount: 100.0,
            unmaskEnabled: m.unmaskEnabled
        )
    }

    static func apply(_ ui: NeoverbUiParams, to m: inout FurinaNeoverbModel) {
        m.enabled = ui.enabled
        m.presetName = ui.presetName
        m.blendX = Float(ui.blendX)
        m.blendY = Float(ui.blendY)

        m.reflectionsSpace = Float(ui.reflectionsSpace)
        m.reflectionsTimeMs = Float(ui.reflectionsTimeMs)
        m.reflectionsSize = Float(ui.reflectionsSize)
        m.reflectionsDiffusion = Float(ui.reflectionsDiffusion)
        m.reflectionsAngle = Float(ui.reflectionsAngle)
        m.reflectionsLowpassHz = Float(ui.reflectionsLowpassHz)

        switch ui.plateFlavor {
        case .plate: m.plateType = 0
        case .room: m.plateType = 1
        case .mediumChamber: m.plateType = 2
        }
        m.plateSpace = Float(ui.plateSpaceSec)
        m.plateSyncEnabled = ui.plateTempoSync
        m.plateSize = Float(ui.plateSize)
        m.plateDiffusion = Float(ui.plateDiffusion)
        m.plateAttackPct = Float(ui.plateAttack)
        m.plateCrossoverHz = Float(ui.plateCrossoverHz)
        m.plateDampingHz = Float(ui.plateDampingHz)

        m.hallType = (ui.hallFlavor == .largeChamber) ? 1 : 0
        m.hallSpace = Float(ui.hallSpaceSec)
        m.hallSyncEnabled = ui.hallTempoSync
        m.hallSize = Float(ui.hallSize)
        m.hallDiffusion = Float(ui.hallDiffusion)
        m.hallAttackPct = Float(ui.hallAttack)
        m.hallCrossoverHz = Float(ui.hallCrossoverHz)
        m.hallDampingHz = Float(ui.hallDampingHz)

        m.modMode = (ui.modMode == .random) ? 1 : 0
        m.modRateHz = Float(ui.modRateHz)
        m.modDepthPct = Float(ui.modDepth)

        m.preDelayMs = Float(ui.preDelayMs)
        m.smoothPct = Float(ui.smooth)
        m.dryWetPct = Float(ui.dryWet)
        m.levelDb = Float(ui.outputLevelDb)

        m.preEqEnabled = ui.preEqEnabled
        m.reverbEqEnabled = ui.reverbEqEnabled
        m.preEqBands = modelBands(from: ui.preEqBands)
        m.reverbEqBands = modelBands(from: ui.reverbEqBands)
        m.unmaskEnabled = ui.unmaskEnabled
    }

    private static func uiBands(from bands: [ParametricEqBandModel], fallback: [NeoverbEqBandParams]) -> [NeoverbEqBandParams] {
        guard !bands.isEmpty else { return fallback }
        return bands.prefix(3).enumerated().map { idx, b in
            let shape: NeoverbEqShape = {
                switch b.filterType {
                case 1: return .lowShelf
                case 2: return .highShelf
                case 3: return .lowPass
                case 4: return .highPass
                default: return .bell
                }
            }()
            return NeoverbEqBandParams(
                id: idx,
                enabled: b.enabled,
                shape: shape,
                freqHz: Double(b.freqHz),
                gainDb: Double(b.gainDb),
                q: Double(b.q)
            )
        }
    }

    private static func modelBands(from bands: [NeoverbEqBandParams]) -> [ParametricEqBandModel] {
        bands.prefix(3).map { b in
            let ft: Int32 = {
                switch b.shape {
                case .bell: return 0
                case .lowShelf: return 1
                case .highShelf: return 2
                case .lowPass: return 3
                case .highPass: return 4
                }
            }()
            return ParametricEqBandModel(
                enabled: b.enabled,
                filterType: ft,
                freqHz: Float(b.freqHz),
                gainDb: Float(b.gainDb),
                q: Float(b.q),
                scope: 0
            )
        }
    }
}

// MARK: - Formatting Helpers

private func formatEditorTime(_ sec: Double, showMillis: Bool = true) -> String {
    let clamped = max(0.0, sec)
    let totalMs = Int((clamped * 1000.0).rounded())
    let mins = totalMs / 60000
    let secs = (totalMs % 60000) / 1000
    let ms = totalMs % 1000
    if showMillis {
        return String(format: "%02d:%02d.%03d", mins, secs, ms)
    } else {
        return String(format: "%02d:%02d", mins, secs)
    }
}

// MARK: - Main AudioEditorView

struct AudioEditorView: View {
    @ObservedObject var vm: PlayerViewModel

    @State private var selectedTab: EditorWorkbenchTab = .waveform
    @State private var loadedURL: URL?
    @State private var trackName: String = ""
    @State private var hasAudio: Bool = false
    @State private var durationSec: Double = 0.0
    @State private var sampleRate: Double = 48000.0
    @State private var channels: Int32 = 2
    @State private var canUndo: Bool = false
    @State private var canRedo: Bool = false

    @State private var envelope: FurinaAuditionEnvelope?
    @State private var selectionStartSec: Double = 0.0
    @State private var selectionEndSec: Double = 0.0
    @State private var zoomFactor: Double = 1.0
    @State private var scrollRatio: Double = 0.0

    @State private var fadeInSec: Double = 0.0
    @State private var fadeOutSec: Double = 0.0
    @State private var fadeCurveType: Int32 = 0 // 0=Linear, 1=Exponential, 2=S-Curve
    @State private var normalizeTargetDbfs: Float = -0.1

    @State private var editorSpeed: Float = 1.0
    @State private var editorPitch: Float = 0.0

    @State private var isPreviewPlaying: Bool = false
    @State private var previewTimeSec: Double = 0.0
    @State private var isScrubbingPreview: Bool = false
    @State private var statusBanner: String = ""
    @State private var isBusy: Bool = false
    @State private var meterState = EditorInsightTelemetry()

    private let previewTimer = Timer.publish(every: 0.04, on: .main, in: .common).autoconnect()

    private let editorAccent = Color(red: 0.28, green: 0.78, blue: 1.0)
    private let panelBg = Color.white.opacity(0.045)

    var body: some View {
        VStack(spacing: 0) {
            topEditingToolbar
            Divider().background(Color.white.opacity(0.08))
            independentPreviewBar
            Divider().background(Color.white.opacity(0.08))

            HStack(spacing: 0) {
                workbenchSidebar
                    .frame(width: 244)
                Divider().background(Color.white.opacity(0.08))
                activeSubpageContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            syncBridgeMetadata(resetSelection: false)
            if !hasAudio, let url = vm.currentTrack?.fileURL, FileManager.default.fileExists(atPath: url.path) {
                loadEditorAudio(from: url)
            } else if hasAudio && envelope == nil {
                refreshEnvelopeAsync()
            }
        }
        .onDisappear {
            if vm.audioBridge.editorIsPlaying {
                vm.audioBridge.editorPausePreview()
                isPreviewPlaying = false
            }
        }
        .onReceive(previewTimer) { _ in
            pollPreviewAndTelemetry()
        }
        .onChange(of: vm.settings.dsp) { _ in
            pushLiveConfigIfPreviewing()
        }
        .onChange(of: selectedTab) { newTab in
            if newTab == .insight {
                pollInsightTelemetry()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("FurinaSnapshotEditorSection"))) { note in
            if let key = note.object as? String {
                switch key {
                case "insight":
                    selectedTab = .insight
                    pollInsightTelemetry()
                default:
                    selectedTab = .waveform
                }
            }
        }
    }

    // MARK: - 1. Top Editing Toolbar

    private var topEditingToolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    openAudioFilePanel()
                } label: {
                    Label(Loc.t("打开音频", "Open Audio"), systemImage: "folder.badge.plus")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .help(Loc.t("打开本地音频文件进行编辑", "Open an audio file for editing"))

                Button {
                    if let url = vm.currentTrack?.fileURL {
                        loadEditorAudio(from: url)
                    }
                } label: {
                    Label(Loc.t("载入当前播放", "Load Playing"), systemImage: "music.note")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(vm.currentTrack?.fileURL == nil)
                .help(Loc.t("载入主播放器当前曲目", "Load the currently playing track"))

                Divider().frame(height: 18)

                Button {
                    performUndo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!canUndo || isBusy)
                .keyboardShortcut("z", modifiers: .command)
                .help(Loc.t("撤销 (Cmd+Z)", "Undo (Cmd+Z)"))

                Button {
                    performRedo()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!canRedo || isBusy)
                .keyboardShortcut("y", modifiers: .command)
                .help(Loc.t("重做 (Cmd+Y)", "Redo (Cmd+Y)"))

                Divider().frame(height: 18)

                Button(Loc.t("剪辑选区", "Trim")) {
                    performTrimSelection()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!hasValidSelection || isBusy)
                .help(Loc.t("仅保留选中时间范围", "Trim audio to the selected range"))

                Button(Loc.t("删除选区", "Delete")) {
                    performDeleteSelection()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!hasValidSelection || isBusy)
                .help(Loc.t("删除选中时间范围", "Delete the selected range"))

                Button(Loc.t("淡入淡出", "Fade")) {
                    performFade()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!hasAudio || (fadeInSec <= 0.0 && fadeOutSec <= 0.0) || isBusy)
                .help(Loc.t("应用设定的淡入淡出包络", "Apply configured fade-in and fade-out"))

                Button(Loc.t("标准化", "Normalize")) {
                    performNormalize()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!hasAudio || isBusy)
                .help(Loc.t("峰值标准化到目标 dBFS", "Normalize peak amplitude to target dBFS"))

                Button(Loc.t("应用 DSP", "Apply DSP")) {
                    performApplyDsp(resetSpeedPitch: false)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!hasAudio || isBusy)
                .help(Loc.t("将当前 DSP 效果链渲染到缓冲区", "Render current DSP chain onto the buffer"))

                Button {
                    exportEditorWavPanel()
                } label: {
                    Label(Loc.t("导出 WAV", "Export WAV"), systemImage: "square.and.arrow.down")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.16, green: 0.66, blue: 0.90))
                .controlSize(.small)
                .disabled(!hasAudio || isBusy)
                .help(Loc.t("将编辑结果导出为 WAV 文件", "Export edited audio as WAV"))

                Spacer(minLength: 10)

                if hasAudio {
                    Text(String(
                        format: "%@ · %.0f Hz · %d %@ · %.2f s",
                        trackName.isEmpty ? "Untitled" : trackName,
                        sampleRate,
                        channels,
                        Loc.t("声道", "ch"),
                        durationSec
                    ))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.06))
                    .cornerRadius(6)
                    .lineLimit(1)
                } else {
                    Text(Loc.t("未载入编辑音频", "No audio loaded"))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.04))
                        .cornerRadius(6)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
        }
        .background(Color.white.opacity(0.025))
    }

    // MARK: - 2. Independent Preview Bar

    private var independentPreviewBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Circle()
                    .fill(isPreviewPlaying ? Color.green : editorAccent.opacity(0.75))
                    .frame(width: 7, height: 7)
                Text(Loc.t("独立预览 (不干扰主播放)", "Independent Preview (Isolated from Main Player)"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.primary.opacity(0.92))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(vm.isLightAppearance ? Color.black.opacity(0.06) : Color.white.opacity(0.06))
            .cornerRadius(6)

            Button {
                togglePreviewPlayback()
            } label: {
                Image(systemName: isPreviewPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 12, weight: .bold))
                    .frame(width: 26, height: 22)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(!hasAudio)
            .help(isPreviewPlaying ? Loc.t("暂停预览", "Pause Preview") : Loc.t("播放预览", "Play Preview"))

            Button {
                stopPreviewPlayback()
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 24, height: 22)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(!hasAudio)
            .help(Loc.t("停止预览并归零", "Stop Preview"))

            Slider(
                value: Binding(
                    get: { min(max(0.0, previewTimeSec), max(0.01, durationSec)) },
                    set: { newVal in
                        previewTimeSec = newVal
                        vm.audioBridge.editorSeekPreviewSeconds(newVal)
                    }
                ),
                in: 0...max(0.01, durationSec),
                onEditingChanged: { editing in
                    isScrubbingPreview = editing
                    if !editing {
                        vm.audioBridge.editorSeekPreviewSeconds(previewTimeSec)
                    }
                }
            )
            .disabled(!hasAudio)

            Text("\(formatEditorTime(previewTimeSec)) / \(formatEditorTime(durationSec))")
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundColor(editorAccent)
                .frame(minWidth: 138, alignment: .trailing)

            if !statusBanner.isEmpty {
                Text(statusBanner)
                    .font(.system(size: 11))
                    .foregroundColor(Color(red: 0.45, green: 0.88, blue: 1.0))
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(editorAccent.opacity(0.14))
                    .cornerRadius(5)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.22))
    }

    // MARK: - 3. Left Workbench Navigation

    private var workbenchSidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(Loc.t("EDITOR WORKBENCH 音频工作台", "EDITOR WORKBENCH"))
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.top, 4)

                ForEach(EditorWorkbenchTab.allCases) { tab in
                    let isSelected = selectedTab == tab
                    let neutralTint: Color = vm.isLightAppearance ? .black : .white
                    let tabBg = neutralTint.opacity(isSelected ? 0.085 : 0.03)
                    let tabStroke = isSelected ? editorAccent.opacity(0.50) : neutralTint.opacity(0.06)
                    Button {
                        selectedTab = tab
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(isSelected ? editorAccent.opacity(0.24) : neutralTint.opacity(0.06))
                                    .frame(width: 24, height: 24)
                                Image(systemName: tab.icon)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(isSelected ? editorAccent : .secondary)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(tab.indexBadge). \(tab.title)")
                                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                    .foregroundColor(.primary)
                                    .lineLimit(1)
                                Text(tab.subtitle)
                                    .font(.system(size: 10))
                                    .foregroundColor(.secondary)
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(tabBg)
                        .cornerRadius(9)
                        .overlay(
                            RoundedRectangle(cornerRadius: 9)
                                .stroke(tabStroke, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 12)

                if hasAudio {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(Loc.t("当前缓冲区", "ACTIVE BUFFER"))
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(.secondary)
                        Text(trackName)
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(2)
                        Text(String(format: "%.0f Hz · %d ch · %.2fs", sampleRate, channels, durationSec))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.secondary)
                        Text(Loc.t(String(format: "倍速 %.2fx · 变调 %+.1f st", editorSpeed, editorPitch), String(format: "Speed %.2fx · Pitch %+.1f st", editorSpeed, editorPitch)))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(editorAccent.opacity(0.9))
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.035))
                    .cornerRadius(8)
                }
            }
            .padding(12)
        }
        .background(Color.white.opacity(0.02))
    }

    // MARK: - Sub-Pages Switcher

    @ViewBuilder
    private var activeSubpageContent: some View {
        switch selectedTab {
        case .waveform:
            AudioEditorWaveformView(
                trackName: trackName,
                hasAudio: hasAudio,
                durationSec: durationSec,
                sampleRate: sampleRate,
                channels: channels,
                envelope: envelope,
                previewTimeSec: previewTimeSec,
                selectionStartSec: $selectionStartSec,
                selectionEndSec: $selectionEndSec,
                zoomFactor: $zoomFactor,
                scrollRatio: $scrollRatio,
                fadeInSec: $fadeInSec,
                fadeOutSec: $fadeOutSec,
                fadeCurveType: $fadeCurveType,
                normalizeTargetDbfs: $normalizeTargetDbfs,
                onSeekPreview: { sec in
                    previewTimeSec = sec
                    vm.audioBridge.editorSeekPreviewSeconds(sec)
                },
                onApplyFade: { performFade() },
                onApplyNormalize: { performNormalize() }
            )
        case .insight:
            AudioEditorInsightView(
                telemetry: meterState,
                onResetMeters: {
                    vm.audioBridge.editorResetInsightProMeters()
                    vm.audioBridge.resetInsightProMeters()
                    meterState.reset()
                }
            )
        case .parametricEq:
            AudioEditorParametricEqView(vm: vm)
        case .spatialSpeed:
            AudioEditorSpatialSpeedView(
                vm: vm,
                editorSpeed: $editorSpeed,
                editorPitch: $editorPitch,
                hasAudio: hasAudio,
                isBusy: isBusy,
                onLiveParamChange: { pushLiveConfigIfPreviewing() },
                onResetSpeedPitch: {
                    editorSpeed = 1.0
                    editorPitch = 0.0
                    pushLiveConfigIfPreviewing()
                },
                onApplySpatialAndSpeed: {
                    performApplyDsp(resetSpeedPitch: true)
                }
            )
        case .pluginRack:
            AudioEditorPluginRackView(pluginHost: vm.pluginHost)
        }
    }

    // MARK: - Bridge Operations & Preview Polling

    private var hasValidSelection: Bool {
        hasAudio && durationSec > 0.02 && (selectionEndSec - selectionStartSec) > 0.01
    }

    private func openAudioFilePanel() {
        let panel = NSOpenPanel()
        panel.title = Loc.t("打开音频文件", "Open Audio File")
        panel.prompt = Loc.t("打开", "Open")
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            loadEditorAudio(from: url)
        }
    }

    private func loadEditorAudio(from url: URL) {
        isBusy = true
        statusBanner = Loc.t("正在解码音频...", "Decoding audio...")
        vm.audioBridge.editorStopPreview()
        isPreviewPlaying = false
        let bridge = vm.audioBridge

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try bridge.loadEditorAudio(at: url)
                let env = bridge.editorComputeCurrentEnvelope(withBuckets: 768)
                DispatchQueue.main.async {
                    self.loadedURL = url
                    self.trackName = url.lastPathComponent
                    self.envelope = env
                    self.zoomFactor = 1.0
                    self.scrollRatio = 0.0
                    self.syncBridgeMetadata(resetSelection: true)
                    self.vm.audioBridge.editorResetInsightProMeters()
                    self.meterState.reset()
                    self.isBusy = false
                    self.statusBanner = Loc.t("已载入: \(url.lastPathComponent)", "Loaded: \(url.lastPathComponent)")
                }
            } catch {
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.statusBanner = Loc.t("载入失败: \(error.localizedDescription)", "Load failed: \(error.localizedDescription)")
                }
            }
        }
    }

    private func syncBridgeMetadata(resetSelection: Bool) {
        let bridge = vm.audioBridge
        hasAudio = bridge.editorHasAudio
        durationSec = bridge.editorDurationSeconds
        sampleRate = bridge.editorSampleRate > 0 ? bridge.editorSampleRate : 48000.0
        channels = max(1, bridge.editorChannels)
        canUndo = bridge.editorCanUndo
        canRedo = bridge.editorCanRedo
        previewTimeSec = min(bridge.editorCurrentTimeSeconds, durationSec)
        isPreviewPlaying = bridge.editorIsPlaying
        if loadedURL == nil && hasAudio && trackName.isEmpty {
            trackName = vm.currentTrack?.fileURL.lastPathComponent ?? "Editor Buffer"
        }
        if resetSelection {
            selectionStartSec = 0.0
            selectionEndSec = durationSec
        } else {
            selectionStartSec = min(max(0.0, selectionStartSec), max(0.0, durationSec))
            selectionEndSec = min(max(selectionStartSec, selectionEndSec), durationSec)
            if selectionEndSec <= selectionStartSec && durationSec > 0.0 {
                selectionStartSec = 0.0
                selectionEndSec = durationSec
            }
        }
    }

    private func refreshEnvelopeAsync() {
        let bridge = vm.audioBridge
        DispatchQueue.global(qos: .userInitiated).async {
            let env = bridge.editorComputeCurrentEnvelope(withBuckets: 768)
            DispatchQueue.main.async {
                self.envelope = env
            }
        }
    }

    private func performTrimSelection() {
        guard hasValidSelection else { return }
        runBufferEdit(status: Loc.t("正在剪辑选区...", "Trimming selection...")) { bridge in
            bridge.editorTrim(toStartSeconds: selectionStartSec, endSeconds: selectionEndSec)
        } successMessage: {
            Loc.t("已保留选区片段", "Trimmed to selection")
        }
    }

    private func performDeleteSelection() {
        guard hasValidSelection else { return }
        if (selectionEndSec - selectionStartSec) >= (durationSec - 0.01) {
            statusBanner = Loc.t("无法删除整首音频", "Cannot delete entire track")
            return
        }
        runBufferEdit(status: Loc.t("正在删除选区...", "Deleting selection...")) { bridge in
            bridge.editorDeleteStartSeconds(selectionStartSec, endSeconds: selectionEndSec)
        } successMessage: {
            Loc.t("已删除选中片段", "Deleted selection")
        }
    }

    private func performFade() {
        guard hasAudio else { return }
        runBufferEdit(status: Loc.t("正在应用淡入淡出...", "Applying fades...")) { bridge in
            bridge.editorApplyFade(inSeconds: fadeInSec, fadeOutSeconds: fadeOutSec, curveType: fadeCurveType)
        } successMessage: {
            Loc.t("已应用淡入淡出", "Applied fades")
        }
    }

    private func performNormalize() {
        guard hasAudio else { return }
        let target = normalizeTargetDbfs
        runBufferEdit(status: Loc.t("正在标准化电平...", "Normalizing...")) { bridge in
            bridge.editorNormalize(toDbfs: target)
        } successMessage: {
            String(format: Loc.t("已标准化至 %.1f dBFS", "Normalized to %.1f dBFS"), target)
        }
    }

    private func performApplyDsp(resetSpeedPitch: Bool) {
        guard hasAudio else { return }
        var cfg = vm.buildCurrentDspConfig()
        let spd = editorSpeed
        let pt = editorPitch
        isBusy = true
        statusBanner = Loc.t("正在渲染 DSP 与变速...", "Rendering DSP & time-pitch...")
        let bridge = vm.audioBridge
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = withUnsafePointer(to: &cfg) { ptr in
                bridge.editorApply(ptr, speedRatio: spd, pitchSemitones: pt)
            }
            let env = ok ? bridge.editorComputeCurrentEnvelope(withBuckets: 768) : nil
            DispatchQueue.main.async {
                self.isBusy = false
                if ok {
                    if let env = env { self.envelope = env }
                    if resetSpeedPitch {
                        self.editorSpeed = 1.0
                        self.editorPitch = 0.0
                    }
                    self.syncBridgeMetadata(resetSelection: true)
                    self.statusBanner = Loc.t("已应用 DSP 处理到编辑缓冲区", "Applied DSP to buffer")
                } else {
                    self.statusBanner = Loc.t("应用 DSP 失败", "DSP render failed")
                }
            }
        }
    }

    private func performUndo() {
        runBufferEdit(status: Loc.t("撤销中...", "Undoing...")) { bridge in
            bridge.editorUndo()
        } successMessage: {
            Loc.t("已撤销", "Undone")
        }
    }

    private func performRedo() {
        runBufferEdit(status: Loc.t("重做中...", "Redoing...")) { bridge in
            bridge.editorRedo()
        } successMessage: {
            Loc.t("已重做", "Redone")
        }
    }

    private func runBufferEdit(
        status: String,
        operation: @escaping (FurinaAudioEngineBridge) -> Bool,
        successMessage: @escaping () -> String
    ) {
        isBusy = true
        statusBanner = status
        isPreviewPlaying = false
        let bridge = vm.audioBridge
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = operation(bridge)
            let env = ok ? bridge.editorComputeCurrentEnvelope(withBuckets: 768) : nil
            DispatchQueue.main.async {
                self.isBusy = false
                if ok {
                    if let env = env { self.envelope = env }
                    self.syncBridgeMetadata(resetSelection: true)
                    self.statusBanner = successMessage()
                } else {
                    self.statusBanner = Loc.t("操作未执行", "Operation skipped")
                }
            }
        }
    }

    private func exportEditorWavPanel() {
        guard hasAudio else { return }
        let savePanel = NSSavePanel()
        savePanel.title = Loc.t("导出 WAV 音频", "Export WAV Audio")
        savePanel.prompt = Loc.t("导出", "Export")
        savePanel.allowedContentTypes = [.wav]
        let baseName = (loadedURL?.deletingPathExtension().lastPathComponent ?? "edited_audio")
        savePanel.nameFieldStringValue = "\(baseName)_edited.wav"
        guard savePanel.runModal() == .OK, let dest = savePanel.url else { return }

        isBusy = true
        statusBanner = Loc.t("正在导出 WAV...", "Exporting WAV...")
        let bridge = vm.audioBridge
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try bridge.editorExportWav(to: dest)
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.statusBanner = Loc.t("导出成功: \(dest.lastPathComponent)", "Exported: \(dest.lastPathComponent)")
                }
            } catch {
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.statusBanner = Loc.t("导出失败: \(error.localizedDescription)", "Export failed: \(error.localizedDescription)")
                }
            }
        }
    }

    private func togglePreviewPlayback() {
        guard hasAudio else { return }
        if vm.audioBridge.editorIsPlaying {
            vm.audioBridge.editorPausePreview()
            isPreviewPlaying = false
        } else {
            var cfg = vm.buildCurrentDspConfig()
            let start = previewTimeSec >= max(0.0, durationSec - 0.05) ? 0.0 : previewTimeSec
            withUnsafePointer(to: &cfg) { ptr in
                vm.audioBridge.editorPlayPreview(
                    fromSeconds: start,
                    speedRatio: editorSpeed,
                    pitchSemitones: editorPitch,
                    live: ptr
                )
            }
            isPreviewPlaying = true
        }
    }

    private func stopPreviewPlayback() {
        vm.audioBridge.editorStopPreview()
        isPreviewPlaying = false
        previewTimeSec = 0.0
    }

    private func pushLiveConfigIfPreviewing() {
        guard hasAudio else { return }
        var cfg = vm.buildCurrentDspConfig()
        withUnsafePointer(to: &cfg) { ptr in
            vm.audioBridge.editorUpdateLive(ptr, speedRatio: editorSpeed, pitchSemitones: editorPitch)
        }
    }

    private func pollPreviewAndTelemetry() {
        let bridge = vm.audioBridge
        let playing = hasAudio && bridge.editorIsPlaying
        if hasAudio {
            if isPreviewPlaying != playing {
                isPreviewPlaying = playing
            }
            if !isScrubbingPreview {
                let cur = bridge.editorCurrentTimeSeconds
                if abs(previewTimeSec - cur) > 0.005 {
                    previewTimeSec = min(max(0.0, cur), durationSec)
                }
            }
        }
        if selectedTab == .insight {
            pollInsightTelemetry()
        }
    }

    private func pollInsightTelemetry() {
        let bridge = vm.audioBridge
        let frame = bridge.editorIsPlaying
            ? bridge.editorCurrentInsightProFrame()
            : bridge.currentInsightProFrame()
        meterState.ingest(frame: frame)
        if !meterState.hasAnySignal && ProcessInfo.processInfo.arguments.contains("--snapshot-ui") {
            meterState = EditorInsightTelemetry.snapshotSample()
        }
    }
}

// MARK: - Sub-Page 1: Waveform Editing & Loudness

private struct AudioEditorWaveformView: View {
    let trackName: String
    let hasAudio: Bool
    let durationSec: Double
    let sampleRate: Double
    let channels: Int32
    let envelope: FurinaAuditionEnvelope?
    let previewTimeSec: Double

    @Binding var selectionStartSec: Double
    @Binding var selectionEndSec: Double
    @Binding var zoomFactor: Double
    @Binding var scrollRatio: Double
    @Binding var fadeInSec: Double
    @Binding var fadeOutSec: Double
    @Binding var fadeCurveType: Int32
    @Binding var normalizeTargetDbfs: Float

    let onSeekPreview: (Double) -> Void
    let onApplyFade: () -> Void
    let onApplyNormalize: () -> Void

    @State private var dragAnchorSec: Double? = nil

    private let accent = Color(red: 0.24, green: 0.80, blue: 1.0)
    private let rightChannelColor = Color(red: 0.36, green: 0.90, blue: 0.72)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                trackInfoCard
                stereoWaveformCard
                selectionSlidersCard
                fadeAndNormalizeCard
            }
            .padding(20)
        }
    }

    private var trackInfoCard: some View {
        HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(accent.opacity(0.16))
                    .frame(width: 42, height: 42)
                Image(systemName: "waveform.and.magnifyingglass")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(accent)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(Loc.t("音频信息", "AUDIO TRACK INFO"))
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.secondary)
                Text(hasAudio ? trackName : Loc.t("尚未载入音频", "No Track Loaded"))
                    .font(.system(size: 14, weight: .bold))
                    .lineLimit(1)
            }
            Spacer()
            infoMetricBadge(label: Loc.t("总时长", "DURATION"), value: formatEditorTime(durationSec))
            infoMetricBadge(label: Loc.t("采样率 / 声道", "FORMAT"), value: String(format: "%.0f Hz / %d ch", sampleRate, channels))
            infoMetricBadge(label: Loc.t("选区长度", "SELECTION"), value: String(format: "%.2f s", max(0.0, selectionEndSec - selectionStartSec)))
        }
        .padding(14)
        .background(Color.white.opacity(0.045))
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.07), lineWidth: 1))
    }

    private func infoMetricBadge(label: String, value: String) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(label)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundColor(.white)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.25))
        .cornerRadius(8)
    }

    private var stereoWaveformCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(Loc.t("双声道 L / R 波形画布 (拖拽选取 · 点击定位预览)", "Dual-Channel Stereo L / R Waveform (Drag to select · Click to seek)"))
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                HStack(spacing: 8) {
                    Text(Loc.t(String(format: "缩放 %.1fx", zoomFactor), String(format: "Zoom %.1fx", zoomFactor)))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(accent)
                    Slider(value: $zoomFactor, in: 1.0...8.0, step: 0.5)
                        .frame(width: 120)
                        .onChange(of: zoomFactor) { newZoom in
                            if newZoom <= 1.01 { scrollRatio = 0.0 }
                        }
                }
            }

            if !hasAudio || envelope == nil {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.black.opacity(0.32))
                        .frame(height: 270)
                    Text(Loc.t("请从顶部工具栏加载本地音频或当前播放曲目", "Load an audio file or currently playing track from the toolbar above"))
                        .font(.system(size: 12.5))
                        .foregroundColor(.secondary)
                }
            } else if let env = envelope {
                waveformCanvasBlock(env: env)
                if zoomFactor > 1.05 {
                    HStack(spacing: 10) {
                        Text(Loc.t("横向视口偏移", "Viewport Pan"))
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                        Slider(value: $scrollRatio, in: 0.0...1.0)
                    }
                }
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.045))
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.07), lineWidth: 1))
    }

    private func waveformCanvasBlock(env: FurinaAuditionEnvelope) -> some View {
        let dur = max(0.01, durationSec)
        let windowSpan = dur / max(1.0, zoomFactor)
        let maxStart = max(0.0, dur - windowSpan)
        let viewStartSec = scrollRatio * maxStart
        let viewEndSec = viewStartSec + windowSpan

        return GeometryReader { geo in
            let w = max(10, geo.size.width)
            let rulerH: CGFloat = 22
            let waveH = max(40, geo.size.height - rulerH)

            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    drawWaveformCanvas(
                        context: context,
                        size: size,
                        rulerH: rulerH,
                        env: env,
                        viewStartSec: viewStartSec,
                        viewEndSec: viewEndSec
                    )
                }

                // Selection overlay
                let selA = max(0.0, min(1.0, (selectionStartSec - viewStartSec) / windowSpan))
                let selB = max(0.0, min(1.0, (selectionEndSec - viewStartSec) / windowSpan))
                if selB > selA {
                    let rx = CGFloat(selA) * w
                    let rw = max(2, CGFloat(selB - selA) * w)
                    Rectangle()
                        .fill(accent.opacity(0.16))
                        .overlay(
                            Rectangle()
                                .stroke(accent.opacity(0.55), lineWidth: 1)
                        )
                        .frame(width: rw, height: waveH)
                        .offset(x: rx, y: rulerH)
                        .allowsHitTesting(false)
                }

                // Playhead needle
                if previewTimeSec >= viewStartSec && previewTimeSec <= viewEndSec {
                    let px = CGFloat((previewTimeSec - viewStartSec) / windowSpan) * w
                    Rectangle()
                        .fill(Color.orange)
                        .frame(width: 1.5, height: sizeHeight(geo))
                        .offset(x: px, y: 0)
                        .allowsHitTesting(false)
                }

                // Channel labels
                VStack(alignment: .leading) {
                    Text("L")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundColor(accent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.55))
                        .cornerRadius(4)
                    Spacer()
                    Text("R")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundColor(rightChannelColor)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.55))
                        .cornerRadius(4)
                }
                .padding(.top, rulerH + 8)
                .padding(.bottom, 8)
                .padding(.leading, 8)
                .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let startFrac = Double(min(max(0.0, value.startLocation.x / w), 1.0))
                        let curFrac = Double(min(max(0.0, value.location.x / w), 1.0))
                        let t0 = viewStartSec + startFrac * windowSpan
                        let t1 = viewStartSec + curFrac * windowSpan
                        if abs(value.translation.width) < 3 {
                            dragAnchorSec = t0
                        } else {
                            let lo = min(t0, t1)
                            let hi = max(t0, t1)
                            selectionStartSec = max(0.0, lo)
                            selectionEndSec = min(dur, hi)
                        }
                    }
                    .onEnded { value in
                        if abs(value.translation.width) < 3 {
                            let curFrac = Double(min(max(0.0, value.location.x / w), 1.0))
                            let seekT = viewStartSec + curFrac * windowSpan
                            onSeekPreview(seekT)
                        }
                        dragAnchorSec = nil
                    }
            )
        }
        .frame(height: 274)
        .background(Color.black.opacity(0.36))
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.10), lineWidth: 1))
    }

    private func sizeHeight(_ geo: GeometryProxy) -> CGFloat {
        geo.size.height
    }

    private func drawWaveformCanvas(
        context: GraphicsContext,
        size: CGSize,
        rulerH: CGFloat,
        env: FurinaAuditionEnvelope,
        viewStartSec: Double,
        viewEndSec: Double
    ) {
        let w = size.width
        let h = size.height
        let waveH = max(20, h - rulerH)
        let laneH = waveH * 0.5
        let midL = rulerH + laneH * 0.5
        let midR = rulerH + laneH + laneH * 0.5

        // Ruler background
        context.fill(Path(CGRect(x: 0, y: 0, width: w, height: rulerH)), with: .color(Color.white.opacity(0.04)))

        // Timeline ticks
        let span = max(0.01, viewEndSec - viewStartSec)
        let tickCount = 8
        for i in 0...tickCount {
            let frac = Double(i) / Double(tickCount)
            let x = CGFloat(frac) * w
            let t = viewStartSec + frac * span
            var tick = Path()
            tick.move(to: CGPoint(x: x, y: rulerH - 6))
            tick.addLine(to: CGPoint(x: x, y: h))
            context.stroke(tick, with: .color(.white.opacity(i == 0 ? 0.0 : 0.06)), lineWidth: 1)

            if i < tickCount {
                let label = Text(formatEditorTime(t, showMillis: span < 12.0))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundColor(.secondary)
                context.draw(label, at: CGPoint(x: x + 4, y: rulerH * 0.5), anchor: .leading)
            }
        }

        // Lane separator & -60 dBFS center lines
        var sep = Path()
        sep.move(to: CGPoint(x: 0, y: rulerH + laneH))
        sep.addLine(to: CGPoint(x: w, y: rulerH + laneH))
        context.stroke(sep, with: .color(.white.opacity(0.12)), lineWidth: 1)

        for cy in [midL, midR] {
            var center = Path()
            center.move(to: CGPoint(x: 0, y: cy))
            center.addLine(to: CGPoint(x: w, y: cy))
            context.stroke(center, with: .color(.white.opacity(0.18)), style: StrokeStyle(lineWidth: 0.8, dash: [4, 4]))
        }

        let dbTag = Text("-60 dBFS")
            .font(.system(size: 8.5, design: .monospaced))
            .foregroundColor(.white.opacity(0.35))
        context.draw(dbTag, at: CGPoint(x: w - 6, y: midL - 7), anchor: .trailing)
        context.draw(dbTag, at: CGPoint(x: w - 6, y: midR - 7), anchor: .trailing)

        // Waveform columns mapped to visible window
        let totalBuckets = env.leftMin.count
        guard totalBuckets > 0, durationSec > 0 else { return }

        let startRatio = max(0.0, min(1.0, viewStartSec / durationSec))
        let endRatio = max(startRatio + 0.0005, min(1.0, viewEndSec / durationSec))
        let bStart = Int(floor(startRatio * Double(totalBuckets)))
        let bEnd = min(totalBuckets - 1, Int(ceil(endRatio * Double(totalBuckets))))
        let visibleCount = max(1, bEnd - bStart + 1)

        let pxCols = max(1, Int(w))
        let halfAmp = laneH * 0.44

        var pathL = Path()
        var pathR = Path()

        for px in 0..<pxCols {
            let f0 = Double(px) / Double(pxCols)
            let f1 = Double(px + 1) / Double(pxCols)
            let i0 = bStart + Int(f0 * Double(visibleCount))
            let i1 = max(i0, min(bEnd, bStart + Int(f1 * Double(visibleCount))))

            var lMin: Float = 0.0, lMax: Float = 0.0
            var rMin: Float = 0.0, rMax: Float = 0.0
            for idx in i0...i1 where idx >= 0 && idx < totalBuckets {
                lMin = min(lMin, env.leftMin[idx].floatValue)
                lMax = max(lMax, env.leftMax[idx].floatValue)
                rMin = min(rMin, env.rightMin[idx].floatValue)
                rMax = max(rMax, env.rightMax[idx].floatValue)
            }

            let x = CGFloat(px)
            let topL = midL - CGFloat(max(0.005, lMax)) * halfAmp
            let botL = midL - CGFloat(min(-0.005, lMin)) * halfAmp
            pathL.addRect(CGRect(x: x, y: topL, width: 1.0, height: max(1.0, botL - topL)))

            let topR = midR - CGFloat(max(0.005, rMax)) * halfAmp
            let botR = midR - CGFloat(min(-0.005, rMin)) * halfAmp
            pathR.addRect(CGRect(x: x, y: topR, width: 1.0, height: max(1.0, botR - topR)))
        }

        context.fill(pathL, with: .color(accent.opacity(0.85)))
        context.fill(pathR, with: .color(rightChannelColor.opacity(0.85)))
    }

    private var selectionSlidersCard: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(Loc.t("选区起点", "Selection Start"))
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text(String(format: "%.2f s", selectionStartSec))
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundColor(accent)
                }
                Slider(
                    value: Binding(
                        get: { selectionStartSec },
                        set: { val in
                            selectionStartSec = min(val, max(0.0, selectionEndSec - 0.02))
                        }
                    ),
                    in: 0.0...max(0.05, durationSec)
                )
                .disabled(!hasAudio)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(Loc.t("选区终点", "Selection End"))
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text(String(format: "%.2f s", selectionEndSec))
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundColor(accent)
                }
                Slider(
                    value: Binding(
                        get: { selectionEndSec },
                        set: { val in
                            selectionEndSec = max(val, min(durationSec, selectionStartSec + 0.02))
                        }
                    ),
                    in: 0.0...max(0.05, durationSec)
                )
                .disabled(!hasAudio)
            }

            Button(Loc.t("全选", "Select All")) {
                selectionStartSec = 0.0
                selectionEndSec = durationSec
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(!hasAudio)
        }
        .padding(14)
        .background(Color.white.opacity(0.045))
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.07), lineWidth: 1))
    }

    private var fadeAndNormalizeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(Loc.t("淡入淡出 / 标准化", "Fade In & Out / Normalize"))
                    .font(.system(size: 13, weight: .bold))
                Spacer()
                Button(Loc.t("执行淡入淡出", "Apply Fades")) {
                    onApplyFade()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!hasAudio || (fadeInSec <= 0.0 && fadeOutSec <= 0.0))

                Button(Loc.t("执行标准化", "Normalize Now")) {
                    onApplyNormalize()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(!hasAudio)
            }

            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(Loc.t("淡入 (秒)", "Fade In (s)")).font(.system(size: 11.5))
                        Spacer()
                        Text(String(format: "%.2f s", fadeInSec)).font(.system(size: 11, design: .monospaced)).foregroundColor(.secondary)
                    }
                    Slider(value: $fadeInSec, in: 0.0...10.0)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(Loc.t("淡出 (秒)", "Fade Out (s)")).font(.system(size: 11.5))
                        Spacer()
                        Text(String(format: "%.2f s", fadeOutSec)).font(.system(size: 11, design: .monospaced)).foregroundColor(.secondary)
                    }
                    Slider(value: $fadeOutSec, in: 0.0...10.0)
                }
            }

            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Loc.t("淡入淡出曲线", "Fade Curve")).font(.system(size: 11.5))
                    Picker("", selection: $fadeCurveType) {
                        Text(Loc.t("线性", "Linear")).tag(Int32(0))
                        Text(Loc.t("指数", "Exponential")).tag(Int32(1))
                        Text(Loc.t("S 曲线", "S-Curve")).tag(Int32(2))
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 240)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(Loc.t("标准化目标 (dBFS)", "Normalize Target (dBFS)")).font(.system(size: 11.5))
                        Spacer()
                        Text(String(format: "%.1f dBFS", normalizeTargetDbfs))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(accent)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(normalizeTargetDbfs) },
                            set: { normalizeTargetDbfs = Float($0) }
                        ),
                        in: -20.0...0.0,
                        step: 0.1
                    )
                }
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.045))
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.07), lineWidth: 1))
    }
}

// MARK: - Sub-Page 2: Insight Pro Metering

private enum InsightThemeColors {
    static let outerBg = Color(red: 18/255, green: 21/255, blue: 26/255)
    static let cardBg = Color(red: 22/255, green: 26/255, blue: 32/255)
    static let cardHeaderBg = Color(red: 25/255, green: 30/255, blue: 37/255)
    static let cardBorder = Color(red: 42/255, green: 49/255, blue: 60/255)
    static let headerDivider = Color(red: 36/255, green: 43/255, blue: 53/255)
    static let gridLine = Color(red: 44/255, green: 52/255, blue: 64/255).opacity(0.68)
    static let axisText = Color(red: 148/255, green: 163/255, blue: 184/255)
    static let labelText = Color(red: 203/255, green: 213/255, blue: 225/255)
    static let greenAccent = Color(red: 52/255, green: 224/255, blue: 130/255)
    static let greenPill = Color(red: 63/255, green: 191/255, blue: 111/255)
    static let activePillText = Color(red: 110/255, green: 231/255, blue: 160/255)
    static let amberWarn = Color(red: 245/255, green: 166/255, blue: 35/255)
    static let redOver = Color(red: 255/255, green: 68/255, blue: 97/255)
    static let shortTermWhite = Color(red: 235/255, green: 235/255, blue: 235/255)
    static let momentarySlate = Color(red: 135/255, green: 148/255, blue: 164/255)
    static let meterTrack = Color(red: 38/255, green: 46/255, blue: 56/255)
    static let inactivePillBg = Color(red: 28/255, green: 33/255, blue: 41/255)
    static let inactivePillBorder = Color(red: 52/255, green: 60/255, blue: 74/255)
}

private extension View {
    @ViewBuilder
    func onInsightSpectrumHover(_ handler: @escaping (CGPoint?) -> Void) -> some View {
        if #available(macOS 13.0, *) {
            self.onContinuousHover { phase in
                switch phase {
                case .active(let pt):
                    handler(pt)
                case .ended:
                    handler(nil)
                }
            }
        } else {
            self
        }
    }
}

private struct AudioEditorInsightView: View {
    let telemetry: EditorInsightTelemetry
    let onResetMeters: () -> Void

    @State private var showLoudness: Bool = true
    @State private var showLevels: Bool = true
    @State private var showSoundField: Bool = true
    @State private var showHistory: Bool = true
    @State private var showSpectrum: Bool = true
    @State private var showSpectrogram: Bool = true

    @State private var soundFieldMode: EditorSoundFieldMode = .polarSample
    @State private var cameraAngle: EditorSpectrogramCameraAngle = .diagonal
    @State private var targetPreset: EditorLoudnessTargetPreset = .streaming
    @State private var customTargetLufs: Double = -14.0
    @State private var spectrumPinkTilt: Bool = false
    @State private var spectrumHoverPoint: CGPoint? = nil

    private var activeTargetLufs: Double {
        targetPreset == .custom ? customTargetLufs : targetPreset.defaultLufs
    }

    private var anyModuleVisible: Bool {
        showLoudness || showLevels || showSoundField || showHistory || showSpectrum || showSpectrogram
    }

    var body: some View {
        VStack(spacing: 0) {
            insightToolbar
            InsightThemeColors.headerDivider.frame(height: 1)

            GeometryReader { geo in
                if !anyModuleVisible {
                    emptyFallbackView
                        .frame(width: geo.size.width, height: geo.size.height)
                } else if geo.size.width >= 740 && geo.size.height >= 540 {
                    wideFittedGrid(size: geo.size)
                        .padding(8)
                        .frame(width: geo.size.width, height: geo.size.height)
                } else {
                    compactScrollStack
                        .padding(10)
                }
            }
            .background(InsightThemeColors.outerBg)
        }
    }

    // MARK: - Top Module Toggle Toolbar

    private var insightToolbar: some View {
        HStack(spacing: 8) {
            Color.clear.frame(width: 96, height: 1)

            Spacer(minLength: 4)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    moduleTogglePill(.loudness, isOn: $showLoudness)
                    moduleTogglePill(.levels, isOn: $showLevels)
                    moduleTogglePill(.soundField, isOn: $showSoundField)
                    moduleTogglePill(.history, isOn: $showHistory)
                    moduleTogglePill(.spectrum, isOn: $showSpectrum)
                    moduleTogglePill(.spectrogram, isOn: $showSpectrogram)
                }
            }

            Spacer(minLength: 4)

            Button {
                onResetMeters()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .semibold))
                    Text(Loc.t("重置计量", "Reset Meters"))
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundColor(Color(red: 226/255, green: 232/255, blue: 240/255))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color(red: 32/255, green: 38/255, blue: 48/255))
                .cornerRadius(5)
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(Color(red: 62/255, green: 72/255, blue: 88/255), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(InsightThemeColors.outerBg)
    }

    private func moduleTogglePill(_ module: EditorInsightModule, isOn: Binding<Bool>) -> some View {
        let active = isOn.wrappedValue
        return Button {
            isOn.wrappedValue.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: module.systemImage)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(module.localizedTitle)
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundColor(active ? InsightThemeColors.activePillText : InsightThemeColors.axisText)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(active ? InsightThemeColors.greenPill.opacity(0.14) : InsightThemeColors.inactivePillBg)
            .cornerRadius(5)
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(active ? InsightThemeColors.greenPill : InsightThemeColors.inactivePillBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var emptyFallbackView: some View {
        VStack(spacing: 12) {
            Text(Loc.t("所有分析模块已隐藏", "All analysis modules are hidden"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(InsightThemeColors.labelText)
            Button {
                showLoudness = true
                showLevels = true
                showSoundField = true
                showHistory = true
                showSpectrum = true
                showSpectrogram = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text(Loc.t("恢复全部仪表", "Restore All Meters"))
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundColor(Color(red: 226/255, green: 232/255, blue: 240/255))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Color(red: 32/255, green: 38/255, blue: 48/255))
                .cornerRadius(6)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color(red: 62/255, green: 72/255, blue: 88/255), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(24)
        .background(InsightThemeColors.cardBg)
        .cornerRadius(6)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(InsightThemeColors.cardBorder, lineWidth: 1))
    }

    // MARK: - Dynamic Grid & Compact Layout

    @ViewBuilder
    private func wideFittedGrid(size: CGSize) -> some View {
        let gap: CGFloat = 8
        let usableW = max(100, size.width - 16)
        let usableH = max(100, size.height - 16)
        let hasLeft = showLoudness || showLevels || showSoundField
        let hasRight = showSpectrum || showSpectrogram
        let hasTop = hasLeft || hasRight

        let topH: CGFloat = {
            if !hasTop { return 0 }
            if !showHistory { return usableH }
            return usableH * (2.55 / 3.55) - gap * 0.5
        }()
        let bottomH: CGFloat = {
            if !showHistory { return 0 }
            if !hasTop { return usableH }
            return usableH - topH - gap
        }()

        let leftW: CGFloat = {
            if !hasLeft { return 0 }
            if !hasRight { return usableW }
            return (usableW - gap) * (0.95 / 2.0)
        }()
        let rightW: CGFloat = {
            if !hasRight { return 0 }
            if !hasLeft { return usableW }
            return usableW - leftW - gap
        }()

        VStack(spacing: gap) {
            if hasTop {
                HStack(spacing: gap) {
                    if hasLeft {
                        leftColumnCards(height: topH, gap: gap)
                            .frame(width: leftW, height: topH)
                    }
                    if hasRight {
                        rightColumnCards(height: topH, gap: gap)
                            .frame(width: rightW, height: topH)
                    }
                }
                .frame(width: usableW, height: topH)
            }

            if showHistory {
                historyCard
                    .frame(width: usableW, height: bottomH)
            }
        }
    }

    @ViewBuilder
    private func leftColumnCards(height: CGFloat, gap: CGFloat) -> some View {
        let visibleWeights: [(EditorInsightModule, CGFloat)] = [
            showLoudness ? (.loudness, 1.08) : nil,
            showLevels ? (.levels, 0.92) : nil,
            showSoundField ? (.soundField, 1.38) : nil
        ].compactMap { $0 }

        let totalGap = CGFloat(max(0, visibleWeights.count - 1)) * gap
        let availH = max(60, height - totalGap)
        let sumW = max(0.1, visibleWeights.reduce(0) { $0 + $1.1 })

        VStack(spacing: gap) {
            ForEach(visibleWeights, id: \.0.id) { item in
                let cardH = availH * (item.1 / sumW)
                switch item.0 {
                case .loudness:
                    loudnessCard.frame(height: cardH)
                case .levels:
                    levelsCard.frame(height: cardH)
                case .soundField:
                    soundFieldCard.frame(height: cardH)
                default:
                    EmptyView()
                }
            }
        }
    }

    @ViewBuilder
    private func rightColumnCards(height: CGFloat, gap: CGFloat) -> some View {
        let visibleWeights: [(EditorInsightModule, CGFloat)] = [
            showSpectrum ? (.spectrum, 1.00) : nil,
            showSpectrogram ? (.spectrogram, 1.08) : nil
        ].compactMap { $0 }

        let totalGap = CGFloat(max(0, visibleWeights.count - 1)) * gap
        let availH = max(60, height - totalGap)
        let sumW = max(0.1, visibleWeights.reduce(0) { $0 + $1.1 })

        VStack(spacing: gap) {
            ForEach(visibleWeights, id: \.0.id) { item in
                let cardH = availH * (item.1 / sumW)
                switch item.0 {
                case .spectrum:
                    spectrumCard.frame(height: cardH)
                case .spectrogram:
                    spectrogramCard.frame(height: cardH)
                default:
                    EmptyView()
                }
            }
        }
    }

    private var compactScrollStack: some View {
        ScrollView {
            VStack(spacing: 10) {
                if showLoudness { loudnessCard.frame(height: 190) }
                if showLevels { levelsCard.frame(height: 185) }
                if showSoundField { soundFieldCard.frame(height: 245) }
                if showSpectrum { spectrumCard.frame(height: 235) }
                if showSpectrogram { spectrogramCard.frame(height: 255) }
                if showHistory { historyCard.frame(height: 185) }
            }
        }
    }

    private func insightCardShell<Content: View, Trailing: View>(
        title: String,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() },
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(spacing: 0) {
            ZStack {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(InsightThemeColors.labelText)
                HStack {
                    Spacer()
                    trailing()
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(InsightThemeColors.cardHeaderBg)

            InsightThemeColors.headerDivider.frame(height: 1)

            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(InsightThemeColors.cardBg)
        }
        .background(InsightThemeColors.cardBg)
        .cornerRadius(5)
        .overlay(
            RoundedRectangle(cornerRadius: 5)
                .stroke(InsightThemeColors.cardBorder, lineWidth: 1)
        )
    }

    // MARK: - 1. Loudness Card

    private var loudnessCard: some View {
        insightCardShell(title: EditorInsightModule.loudness.localizedTitle) {
            VStack(spacing: 0) {
                Spacer(minLength: 4)

                HStack(alignment: .center, spacing: 8) {
                    loudnessBigMetric(
                        title: "Short Term",
                        value: telemetry.shortTermLufs,
                        unit: "LUFS",
                        color: shortTermMomentaryColor(telemetry.shortTermLufs)
                    )
                    loudnessBigMetric(
                        title: "Integrated",
                        value: telemetry.integratedLufs,
                        unit: "LUFS",
                        color: integratedColor(telemetry.integratedLufs)
                    )
                    loudnessBigMetric(
                        title: "Momentary",
                        value: telemetry.momentaryLufs,
                        unit: "LUFS",
                        color: shortTermMomentaryColor(telemetry.momentaryLufs)
                    )
                }
                .padding(.horizontal, 12)

                Spacer(minLength: 6)

                HStack(spacing: 28) {
                    Spacer()
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("LRA")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(InsightThemeColors.axisText)
                        Text(String(format: "%.1f", telemetry.lraLu))
                            .font(.system(size: 15, weight: .bold, design: .monospaced))
                            .foregroundColor(InsightThemeColors.shortTermWhite)
                        Text("LU")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(InsightThemeColors.axisText)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("True Peak")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(InsightThemeColors.axisText)
                        let tpSilent = telemetry.truePeakDb <= -89.5
                        Text(tpSilent ? "-inf" : String(format: "%.1f", telemetry.truePeakDb))
                            .font(.system(size: 15, weight: .bold, design: .monospaced))
                            .foregroundColor(tpSilent ? InsightThemeColors.axisText : (telemetry.truePeakDb > -1.0 ? InsightThemeColors.redOver : InsightThemeColors.shortTermWhite))
                        Text("dBTP")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(InsightThemeColors.axisText)
                    }
                    Spacer()
                }
                .padding(.horizontal, 12)

                Spacer(minLength: 6)

                InsightThemeColors.headerDivider.frame(height: 1)

                HStack(spacing: 10) {
                    Spacer()
                    Picker("", selection: $targetPreset) {
                        ForEach(EditorLoudnessTargetPreset.allCases) { p in
                            Text(p.localizedTitle).tag(p)
                        }
                    }
                    .labelsHidden()
                    .frame(minWidth: 205, maxWidth: 250)
                    .controlSize(.small)

                    if targetPreset == .custom {
                        HStack(spacing: 6) {
                            Slider(value: $customTargetLufs, in: -30.0...(-6.0), step: 0.5)
                                .frame(width: 96)
                            Text(String(format: "%.1f LUFS", customTargetLufs))
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundColor(InsightThemeColors.labelText)
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
            }
        }
    }

    private func loudnessBigMetric(title: String, value: Float, unit: String, color: Color) -> some View {
        let isSilent = value <= -69.5
        return VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(InsightThemeColors.axisText)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(isSilent ? "-inf" : String(format: "%.1f", value))
                    .font(.system(size: 25, weight: .bold, design: .monospaced))
                    .foregroundColor(isSilent ? InsightThemeColors.axisText : color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Text(unit)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(Color(red: 115/255, green: 128/255, blue: 148/255))
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func shortTermMomentaryColor(_ val: Float) -> Color {
        if val <= -69.5 { return InsightThemeColors.axisText }
        return Double(val) > (activeTargetLufs + 0.5) ? InsightThemeColors.redOver : InsightThemeColors.greenAccent
    }

    private func integratedColor(_ val: Float) -> Color {
        if val <= -69.5 { return InsightThemeColors.axisText }
        let diff = Double(val) - activeTargetLufs
        if diff > 1.5 { return InsightThemeColors.redOver }
        if diff > 0.5 { return InsightThemeColors.amberWarn }
        return InsightThemeColors.greenAccent
    }

    // MARK: - 2. Levels Card

    private var levelsCard: some View {
        insightCardShell(title: EditorInsightModule.levels.localizedTitle) {
            GeometryReader { geo in
                Canvas { context, size in
                    drawLevelsCanvas(context: context, size: size)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
    }

    private func drawLevelsCanvas(context: GraphicsContext, size: CGSize) {
        let topPad: CGFloat = 32
        let bottomPad: CGFloat = 22
        let meterH = max(24, size.height - topPad - bottomPad)
        let barW = max(30, min(72, size.width * 0.14))
        let leftCenterX = size.width * 0.34
        let rightCenterX = size.width * 0.66
        let minDb = -60.0

        func dbToY(_ db: Double) -> CGFloat {
            let clamped = max(minDb, min(0.0, db))
            let frac = (0.0 - clamped) / (0.0 - minDb)
            return topPad + CGFloat(frac) * meterH
        }

        // Top numeric Peak / RMS readouts
        let headerLabelX = max(12, leftCenterX - barW * 0.5 - 32)
        context.draw(
            Text("Peak").font(.system(size: 9.5, weight: .medium)).foregroundColor(InsightThemeColors.axisText),
            at: CGPoint(x: headerLabelX, y: 10),
            anchor: .leading
        )
        context.draw(
            Text("RMS").font(.system(size: 9.5, weight: .medium)).foregroundColor(InsightThemeColors.axisText),
            at: CGPoint(x: headerLabelX, y: 22),
            anchor: .leading
        )

        func formatLevel(_ db: Float) -> (String, Color) {
            if db <= -89.5 { return ("-inf", InsightThemeColors.axisText) }
            let txt = String(format: "%.1f", db)
            let col = db >= -0.5 ? InsightThemeColors.redOver : InsightThemeColors.shortTermWhite
            return (txt, col)
        }

        let peakL = formatLevel(telemetry.peakHoldLeftDb)
        let rmsL = formatLevel(telemetry.rmsLeftDb)
        let peakR = formatLevel(telemetry.peakHoldRightDb)
        let rmsR = formatLevel(telemetry.rmsRightDb)

        context.draw(Text(peakL.0).font(.system(size: 10.5, weight: .semibold, design: .monospaced)).foregroundColor(peakL.1), at: CGPoint(x: leftCenterX, y: 10))
        context.draw(Text(rmsL.0).font(.system(size: 10, design: .monospaced)).foregroundColor(rmsL.1 == InsightThemeColors.redOver ? InsightThemeColors.redOver : InsightThemeColors.axisText), at: CGPoint(x: leftCenterX, y: 22))
        context.draw(Text(peakR.0).font(.system(size: 10.5, weight: .semibold, design: .monospaced)).foregroundColor(peakR.1), at: CGPoint(x: rightCenterX, y: 10))
        context.draw(Text(rmsR.0).font(.system(size: 10, design: .monospaced)).foregroundColor(rmsR.1 == InsightThemeColors.redOver ? InsightThemeColors.redOver : InsightThemeColors.axisText), at: CGPoint(x: rightCenterX, y: 22))

        func drawChannelBar(centerX: CGFloat, peakDb: Float, rmsDb: Float, holdDb: Float, label: String) {
            let x = centerX - barW * 0.5
            let trackRect = CGRect(x: x, y: topPad, width: barW, height: meterH)
            context.fill(Path(trackRect), with: .color(InsightThemeColors.meterTrack))

            let segCount = max(18, Int(meterH / 3.5))
            let gap: CGFloat = 1.0
            let segH = max(1.0, (meterH - CGFloat(segCount - 1) * gap) / CGFloat(segCount))

            for i in 0..<segCount {
                let fracBottom = Double(i) / Double(segCount)
                let segDb = minDb + fracBottom * (0.0 - minDb)
                let segTopDb = minDb + (Double(i + 1) / Double(segCount)) * (0.0 - minDb)
                let y = topPad + meterH - CGFloat(i + 1) * segH - CGFloat(i) * gap
                let segRect = CGRect(x: x, y: y, width: barW, height: segH)

                let rmsActive = Double(rmsDb) >= segDb
                let peakActive = Double(peakDb) >= segDb
                guard rmsActive || peakActive else { continue }

                let baseColor: Color = {
                    if segTopDb >= -0.5 { return InsightThemeColors.redOver }
                    if segTopDb >= -6.0 { return InsightThemeColors.amberWarn }
                    if segTopDb >= -14.0 { return Color(red: 234/255, green: 196/255, blue: 53/255) }
                    return InsightThemeColors.greenPill
                }()
                let alpha: Double = rmsActive ? 0.94 : 0.42
                context.fill(Path(segRect), with: .color(baseColor.opacity(alpha)))
            }

            // Major scale horizontal dividers inside bar
            let ticks: [Double] = [0, -6, -12, -20, -36, -54]
            for t in ticks {
                let ty = dbToY(t)
                var line = Path()
                line.move(to: CGPoint(x: x, y: ty))
                line.addLine(to: CGPoint(x: x + barW, y: ty))
                context.stroke(line, with: .color(InsightThemeColors.outerBg.opacity(0.75)), lineWidth: 1.0)
            }

            // Peak hold cap
            if holdDb > Float(minDb) {
                let hy = dbToY(Double(holdDb))
                let holdColor = holdDb >= -0.5 ? InsightThemeColors.redOver : Color(red: 236/255, green: 242/255, blue: 248/255)
                var holdPath = Path()
                holdPath.move(to: CGPoint(x: x, y: hy))
                holdPath.addLine(to: CGPoint(x: x + barW, y: hy))
                context.stroke(holdPath, with: .color(holdColor), lineWidth: 2.0)
            }

            // Clip cap at 0 dB
            if holdDb >= -0.1 || peakDb >= -0.1 {
                let clipRect = CGRect(x: x, y: topPad - 3, width: barW, height: 3)
                context.fill(Path(clipRect), with: .color(InsightThemeColors.redOver))
            }

            context.draw(
                Text(label).font(.system(size: 10.5, weight: .semibold)).foregroundColor(InsightThemeColors.labelText),
                at: CGPoint(x: centerX, y: topPad + meterH + 12)
            )
        }

        drawChannelBar(centerX: leftCenterX, peakDb: telemetry.peakLeftDb, rmsDb: telemetry.rmsLeftDb, holdDb: telemetry.peakHoldLeftDb, label: "L")
        drawChannelBar(centerX: rightCenterX, peakDb: telemetry.peakRightDb, rmsDb: telemetry.rmsRightDb, holdDb: telemetry.peakHoldRightDb, label: "R")

        // Scale tick labels to left of L bar and right of R bar
        let tickValues: [Double] = [0, -6, -12, -20, -36, -54]
        for t in tickValues {
            let ty = dbToY(t)
            let labelStr = "\(Int(t))"
            context.draw(
                Text(labelStr).font(.system(size: 8.5, design: .monospaced)).foregroundColor(InsightThemeColors.axisText),
                at: CGPoint(x: leftCenterX - barW * 0.5 - 6, y: ty),
                anchor: .trailing
            )
            context.draw(
                Text(labelStr).font(.system(size: 8.5, design: .monospaced)).foregroundColor(InsightThemeColors.axisText),
                at: CGPoint(x: rightCenterX + barW * 0.5 + 6, y: ty),
                anchor: .leading
            )
        }
    }

    // MARK: - 3. Sound Field Card

    private var soundFieldCard: some View {
        insightCardShell(title: EditorInsightModule.soundField.localizedTitle) {
            VStack(spacing: 0) {
                GeometryReader { geo in
                    Canvas { context, size in
                        drawSoundFieldCanvas(context: context, size: size)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }

                HStack(spacing: 2) {
                    ForEach(EditorSoundFieldMode.allCases) { mode in
                        let active = soundFieldMode == mode
                        Button {
                            soundFieldMode = mode
                        } label: {
                            Text(mode.localizedTitle)
                                .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                                .foregroundColor(active ? InsightThemeColors.activePillText : InsightThemeColors.axisText)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 3)
                                .background(active ? InsightThemeColors.greenPill.opacity(0.16) : Color.clear)
                                .cornerRadius(3)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 3)
                                        .stroke(active ? InsightThemeColors.greenPill : Color.clear, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(InsightThemeColors.outerBg)
                .cornerRadius(4)
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(Color(red: 48/255, green: 56/255, blue: 68/255), lineWidth: 1)
                )
                .padding(.bottom, 6)
            }
        }
    }

    private func drawSoundFieldCanvas(context: GraphicsContext, size: CGSize) {
        let gridStroke = Color(red: 58/255, green: 69/255, blue: 84/255).opacity(0.75)
        let diagStroke = Color(red: 72/255, green: 85/255, blue: 102/255).opacity(0.78)

        let corrPanelW: CGFloat = 34
        let plotW = max(60, size.width - corrPanelW - 12)
        let plotH = max(50, size.height - 20)

        func mapPolarSamplePoint(l: Float, rVal: Float, cx: CGFloat, cy: CGFloat, radius: CGFloat) -> CGPoint? {
            guard l.isFinite, rVal.isFinite else { return nil }
            let dl = CGFloat(l)
            let dr = CGFloat(rVal)
            let rawMid = (dl + dr) * 0.70710678
            let rawSide = (dr - dl) * 0.70710678
            let foldedSide = rawMid >= 0 ? rawSide : -rawSide
            let rawAbsMid = abs(rawMid)
            let mag = hypot(foldedSide, rawAbsMid)
            guard mag > 0.0001 else { return nil }
            let compressedMag = min(0.975, pow(mag, 0.72))
            let scale = compressedMag / mag
            let ux = foldedSide * scale
            let uy = rawAbsMid * scale
            return CGPoint(x: cx + ux * radius, y: cy - uy * radius)
        }

        func mapLissajousPoint(l: Float, rVal: Float, cx: CGFloat, cy: CGFloat, radius: CGFloat) -> CGPoint? {
            guard l.isFinite, rVal.isFinite else { return nil }
            let dl = CGFloat(l)
            let dr = CGFloat(rVal)
            let rawMid = (dl + dr) * 0.70710678
            let rawSide = (dr - dl) * 0.70710678
            let mag = hypot(rawSide, rawMid)
            guard mag > 0.0001 else { return CGPoint(x: cx, y: cy) }
            let compressedMag = min(0.975, pow(mag, 0.78))
            let scale = compressedMag / mag
            return CGPoint(x: cx + rawSide * scale * radius, y: cy - rawMid * scale * radius)
        }

        if soundFieldMode == .lissajous {
            let cx = plotW * 0.5 + 4
            let cy = plotH * 0.5 + 4
            let r = max(18, min(plotW * 0.44, plotH * 0.44))

            context.stroke(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), with: .color(gridStroke), lineWidth: 1)
            context.stroke(Path(ellipseIn: CGRect(x: cx - r * 0.5, y: cy - r * 0.5, width: r, height: r)), with: .color(gridStroke), lineWidth: 1)

            var axes = Path()
            axes.move(to: CGPoint(x: cx - r, y: cy))
            axes.addLine(to: CGPoint(x: cx + r, y: cy))
            axes.move(to: CGPoint(x: cx, y: cy - r))
            axes.addLine(to: CGPoint(x: cx, y: cy + r))
            let d = r * 0.7071
            axes.move(to: CGPoint(x: cx - d, y: cy - d))
            axes.addLine(to: CGPoint(x: cx + d, y: cy + d))
            axes.move(to: CGPoint(x: cx - d, y: cy + d))
            axes.addLine(to: CGPoint(x: cx + d, y: cy - d))
            context.stroke(axes, with: .color(diagStroke), lineWidth: 1)

            context.draw(Text("L").font(.system(size: 9.5)).foregroundColor(InsightThemeColors.axisText), at: CGPoint(x: cx - d - 8, y: cy - d - 6))
            context.draw(Text("R").font(.system(size: 9.5)).foregroundColor(InsightThemeColors.axisText), at: CGPoint(x: cx + d + 8, y: cy - d - 6))

            if telemetry.hasAnySignal {
                let trailCount = telemetry.vectorTrail.count
                for (tIdx, trailPts) in telemetry.vectorTrail.enumerated() {
                    let frac = CGFloat(tIdx + 1) / CGFloat(trailCount + 1)
                    let dotSize = 1.1 + 0.35 * frac
                    let half = dotSize * 0.5
                    var dots = Path()
                    var trace = Path()
                    var hasStarted = false
                    let pairs = trailPts.count / 2
                    for i in 0..<pairs {
                        if let pt = mapLissajousPoint(l: trailPts[i * 2], rVal: trailPts[i * 2 + 1], cx: cx, cy: cy, radius: r) {
                            dots.addEllipse(in: CGRect(x: pt.x - half, y: pt.y - half, width: dotSize, height: dotSize))
                            if !hasStarted {
                                trace.move(to: pt)
                                hasStarted = true
                            } else {
                                trace.addLine(to: pt)
                            }
                        }
                    }
                    let trailColor = Color(red: 105/255, green: 225/255, blue: 210/255).opacity(0.12 + 0.18 * frac)
                    context.stroke(trace, with: .color(trailColor.opacity(0.65)), lineWidth: 0.9)
                    context.fill(dots, with: .color(trailColor))
                }

                let pts = telemetry.vectorPoints
                let pairCount = pts.count / 2
                if pairCount > 1 {
                    var path = Path()
                    var dots = Path()
                    var hasStarted = false
                    for i in 0..<pairCount {
                        if let pt = mapLissajousPoint(l: pts[i * 2], rVal: pts[i * 2 + 1], cx: cx, cy: cy, radius: r) {
                            dots.addEllipse(in: CGRect(x: pt.x - 0.75, y: pt.y - 0.75, width: 1.5, height: 1.5))
                            if !hasStarted {
                                path.move(to: pt)
                                hasStarted = true
                            } else {
                                path.addLine(to: pt)
                            }
                        }
                    }
                    context.stroke(path, with: .color(InsightThemeColors.greenAccent.opacity(0.24)), lineWidth: 2.6)
                    context.stroke(path, with: .color(InsightThemeColors.activePillText.opacity(0.75)), lineWidth: 1.1)
                    context.fill(dots, with: .color(Color(red: 228/255, green: 248/255, blue: 255/255).opacity(0.88)))
                }
            }
        } else {
            // Semicircular dome (Polar Sample / Polar Level)
            let cx = plotW * 0.5 + 4
            let cy = size.height - 18
            let r = max(24, min(plotW * 0.45, cy - 10))

            var outerArc = Path()
            outerArc.addArc(center: CGPoint(x: cx, y: cy), radius: r, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
            context.stroke(outerArc, with: .color(gridStroke), lineWidth: 1)

            var innerArc = Path()
            innerArc.addArc(center: CGPoint(x: cx, y: cy), radius: r * 0.5, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
            context.stroke(innerArc, with: .color(gridStroke), lineWidth: 1)

            var axes = Path()
            axes.move(to: CGPoint(x: cx - r, y: cy))
            axes.addLine(to: CGPoint(x: cx + r, y: cy))
            axes.move(to: CGPoint(x: cx, y: cy))
            axes.addLine(to: CGPoint(x: cx, y: cy - r))
            let d = r * 0.7071
            axes.move(to: CGPoint(x: cx, y: cy))
            axes.addLine(to: CGPoint(x: cx - d, y: cy - d))
            axes.move(to: CGPoint(x: cx, y: cy))
            axes.addLine(to: CGPoint(x: cx + d, y: cy - d))
            context.stroke(axes, with: .color(diagStroke), lineWidth: 1)

            context.draw(Text("L").font(.system(size: 9.5)).foregroundColor(InsightThemeColors.axisText), at: CGPoint(x: cx - r - 8, y: cy))
            context.draw(Text("R").font(.system(size: 9.5)).foregroundColor(InsightThemeColors.axisText), at: CGPoint(x: cx + r + 8, y: cy))

            if telemetry.hasAnySignal {
                if soundFieldMode == .polarSample {
                    let trailCount = telemetry.vectorTrail.count
                    for (tIdx, trailPts) in telemetry.vectorTrail.enumerated() {
                        let frac = CGFloat(tIdx + 1) / CGFloat(trailCount + 1)
                        let dotSize = 1.15 + 0.4 * frac
                        let half = dotSize * 0.5
                        var trailPath = Path()
                        let pairs = trailPts.count / 2
                        for i in 0..<pairs {
                            if let pt = mapPolarSamplePoint(l: trailPts[i * 2], rVal: trailPts[i * 2 + 1], cx: cx, cy: cy, radius: r) {
                                trailPath.addEllipse(in: CGRect(x: pt.x - half, y: pt.y - half, width: dotSize, height: dotSize))
                            }
                        }
                        let trailColor = Color(red: 105/255, green: 225/255, blue: 210/255).opacity(0.14 + 0.18 * frac)
                        context.fill(trailPath, with: .color(trailColor))
                    }

                    let pts = telemetry.vectorPoints
                    let pairCount = pts.count / 2
                    var glowPath = Path()
                    var corePath = Path()
                    for i in 0..<pairCount {
                        if let pt = mapPolarSamplePoint(l: pts[i * 2], rVal: pts[i * 2 + 1], cx: cx, cy: cy, radius: r) {
                            glowPath.addEllipse(in: CGRect(x: pt.x - 1.45, y: pt.y - 1.45, width: 2.9, height: 2.9))
                            corePath.addEllipse(in: CGRect(x: pt.x - 0.8, y: pt.y - 0.8, width: 1.6, height: 1.6))
                        }
                    }
                    context.fill(glowPath, with: .color(Color(red: 130/255, green: 240/255, blue: 225/255).opacity(0.22)))
                    context.fill(corePath, with: .color(Color(red: 228/255, green: 248/255, blue: 255/255).opacity(0.88)))
                } else {
                    // Polar Level using polarLevel[64] (with vectorPoints fallback)
                    var bins = telemetry.polarLevel
                    let hasPolar = (bins.max() ?? 0.0) > 0.001
                    if !hasPolar {
                        var fallbackBins = [Float](repeating: 0.04, count: 64)
                        let pts = telemetry.vectorPoints
                        let pairCount = pts.count / 2
                        for i in 0..<pairCount {
                            let l = Double(pts[i * 2])
                            let rVal = Double(pts[i * 2 + 1])
                            let mid = abs((l + rVal) * 0.7071)
                            let side = (rVal - l) * 0.7071 * (((l + rVal) >= 0) ? 1.0 : -1.0)
                            let theta = atan2(side, max(1e-4, mid)) // -pi/2 .. +pi/2
                            let norm = (theta + .pi * 0.5) / .pi
                            let idx = max(0, min(63, Int((norm * 63.0).rounded())))
                            fallbackBins[idx] = max(fallbackBins[idx], Float(min(0.985, hypot(side, mid))))
                        }
                        bins = fallbackBins
                    }
                    let n = bins.count
                    if n > 1 {
                        var envPath = Path()
                        envPath.move(to: CGPoint(x: cx, y: cy))
                        for i in 0..<n {
                            let frac = Double(i) / Double(n - 1)
                            let theta = -.pi * 0.5 + frac * .pi // -90deg (L) to +90deg (R)
                            let mag = CGFloat(max(0.03, min(0.985, bins[i]))) * r
                            let px = cx + CGFloat(sin(theta)) * mag
                            let py = cy - CGFloat(cos(theta)) * mag
                            envPath.addLine(to: CGPoint(x: px, y: py))
                        }
                        envPath.closeSubpath()
                        context.fill(envPath, with: .color(InsightThemeColors.greenPill.opacity(0.33)))
                        context.stroke(envPath, with: .color(InsightThemeColors.greenPill), lineWidth: 1.6)
                    }
                }
            }
        }

        // Right-side Phase Correlation bar (+1 to -1)
        let barX = size.width - 26
        let barTop: CGFloat = 14
        let barH = max(40, size.height - 32)
        let barW: CGFloat = 5
        let barRect = CGRect(x: barX, y: barTop, width: barW, height: barH)
        context.fill(Path(roundedRect: barRect, cornerRadius: 2.5), with: .color(InsightThemeColors.meterTrack))

        context.draw(Text("+1").font(.system(size: 8.5, design: .monospaced)).foregroundColor(InsightThemeColors.axisText), at: CGPoint(x: barX + barW + 7, y: barTop + 2))
        context.draw(Text("0").font(.system(size: 8.5, design: .monospaced)).foregroundColor(InsightThemeColors.axisText), at: CGPoint(x: barX + barW + 7, y: barTop + barH * 0.5))
        context.draw(Text("-1").font(.system(size: 8.5, design: .monospaced)).foregroundColor(InsightThemeColors.axisText), at: CGPoint(x: barX + barW + 7, y: barTop + barH - 2))

        let corr = max(-1.0, min(1.0, Double(telemetry.phaseCorrelation)))
        let midY = barTop + barH * 0.5
        let corrY = barTop + CGFloat((1.0 - corr) * 0.5) * barH
        let corrColor: Color = corr >= 0.2 ? InsightThemeColors.greenPill : (corr >= -0.2 ? InsightThemeColors.amberWarn : InsightThemeColors.redOver)

        let fillTop = min(midY, corrY)
        let fillH = max(2, abs(corrY - midY))
        context.fill(Path(roundedRect: CGRect(x: barX, y: fillTop, width: barW, height: fillH), cornerRadius: 2), with: .color(corrColor.opacity(0.75)))
        context.fill(Path(ellipseIn: CGRect(x: barX + barW * 0.5 - 3.2, y: corrY - 3.2, width: 6.4, height: 6.4)), with: .color(corrColor))

        // Bottom-left Corr & Balance numerical readout
        let balPct = Int((telemetry.stereoBalance * 100.0).rounded())
        let balText = balPct == 0 ? "0%" : (balPct > 0 ? "R+\(balPct)%" : "L+\(-balPct)%")
        context.draw(
            Text(String(format: "Corr %+.2f  Bal %@", telemetry.phaseCorrelation, balText))
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundColor(InsightThemeColors.axisText.opacity(0.9)),
            at: CGPoint(x: 10, y: size.height - 9),
            anchor: .leading
        )
    }

    // MARK: - 4. Spectrum Card

    private var spectrumCard: some View {
        insightCardShell(
            title: EditorInsightModule.spectrum.localizedTitle,
            trailing: {
                Button {
                    spectrumPinkTilt.toggle()
                } label: {
                    Text("+3 dB/oct")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(spectrumPinkTilt ? InsightThemeColors.activePillText : InsightThemeColors.axisText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(spectrumPinkTilt ? InsightThemeColors.greenPill.opacity(0.16) : InsightThemeColors.inactivePillBg)
                        .cornerRadius(4)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(spectrumPinkTilt ? InsightThemeColors.greenPill : InsightThemeColors.inactivePillBorder, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .help(Loc.t("切换 +3 dB/oct 粉红噪声倾斜补偿", "Toggle +3 dB/oct pink-noise tilt"))
            }
        ) {
            GeometryReader { geo in
                Canvas { context, size in
                    drawSpectrumCanvas(context: context, size: size)
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .contentShape(Rectangle())
                .onInsightSpectrumHover { pt in
                    spectrumHoverPoint = pt
                }
            }
        }
    }

    private func drawSpectrumCanvas(context: GraphicsContext, size: CGSize) {
        let padLeft: CGFloat = 12
        let padRight: CGFloat = 34
        let padTop: CGFloat = 22
        let padBottom: CGFloat = 22
        let plotW = max(20, size.width - padLeft - padRight)
        let plotH = max(20, size.height - padTop - padBottom)
        let logMin = log10(20.0)
        let logMax = log10(20000.0)
        let minDb = -100.0
        let maxDb = 0.0

        func freqToX(_ hz: Double) -> CGFloat {
            let clamped = max(20.0, min(20000.0, hz))
            let frac = (log10(clamped) - logMin) / (logMax - logMin)
            return padLeft + CGFloat(frac) * plotW
        }

        func dbToY(_ db: Double) -> CGFloat {
            let clamped = max(minDb, min(maxDb, db))
            let frac = (maxDb - clamped) / (maxDb - minDb)
            return padTop + CGFloat(frac) * plotH
        }

        func tiltAt(_ hz: Double) -> Double {
            guard spectrumPinkTilt else { return 0.0 }
            return 3.0 * log2(max(20.0, hz) / 1000.0)
        }

        // Caption
        context.draw(
            Text("FFT \(telemetry.fftSize > 0 ? telemetry.fftSize : 8192) · Blackman-Harris · Peak + Avg · 128 Bins")
                .font(.system(size: 9.5))
                .foregroundColor(InsightThemeColors.axisText),
            at: CGPoint(x: padLeft, y: 10),
            anchor: .leading
        )

        // Horizontal dB grid & right-hand ticks
        for db in stride(from: 0, through: -100, by: -20) {
            let y = dbToY(Double(db))
            var line = Path()
            line.move(to: CGPoint(x: padLeft, y: y))
            line.addLine(to: CGPoint(x: padLeft + plotW, y: y))
            context.stroke(line, with: .color(InsightThemeColors.gridLine), lineWidth: 1)
            context.draw(
                Text("\(db)").font(.system(size: 9, design: .monospaced)).foregroundColor(InsightThemeColors.axisText),
                at: CGPoint(x: padLeft + plotW + 5, y: y),
                anchor: .leading
            )
        }

        // Vertical log-frequency grid & bottom ticks
        let freqTicks: [(Double, String)] = [
            (20, "20"), (50, "50"), (100, "100"), (200, "200"), (500, "500"),
            (1000, "1k"), (2000, "2k"), (5000, "5k"), (10000, "10k"), (20000, "20k")
        ]
        for (hz, label) in freqTicks {
            let x = freqToX(hz)
            var line = Path()
            line.move(to: CGPoint(x: x, y: padTop))
            line.addLine(to: CGPoint(x: x, y: padTop + plotH))
            context.stroke(line, with: .color(InsightThemeColors.gridLine), lineWidth: 1)
            context.draw(
                Text(label).font(.system(size: 9, design: .monospaced)).foregroundColor(InsightThemeColors.axisText),
                at: CGPoint(x: x, y: padTop + plotH + 11)
            )
        }

        let bins = telemetry.spectrumBins
        let hold = telemetry.spectrumPeakHold
        let n = min(bins.count, hold.count)
        if n > 1 && telemetry.hasAnySignal {
            var livePts: [CGPoint] = []
            var holdPts: [CGPoint] = []
            livePts.reserveCapacity(n)
            holdPts.reserveCapacity(n)

            for i in 0..<n {
                let frac = Double(i) / Double(n - 1)
                let hz = 20.0 * pow(20000.0 / 20.0, frac)
                let tilt = tiltAt(hz)

                // spectrumBins & spectrumPeakHold are already normalized 0..1 over -90..0 dB
                let liveDb = -90.0 + Double(max(0.0, min(1.0, bins[i]))) * 90.0 + tilt
                let holdDb = -90.0 + Double(max(0.0, min(1.0, hold[i]))) * 90.0 + tilt

                let x = freqToX(hz)
                livePts.append(CGPoint(x: x, y: dbToY(liveDb)))
                holdPts.append(CGPoint(x: x, y: dbToY(holdDb)))
            }

            let livePath = buildSmoothCatmullRomPath(livePts)
            var fillPath = livePath
            if let last = livePts.last, let first = livePts.first {
                fillPath.addLine(to: CGPoint(x: last.x, y: padTop + plotH))
                fillPath.addLine(to: CGPoint(x: first.x, y: padTop + plotH))
                fillPath.closeSubpath()
            }

            context.fill(fillPath, with: .linearGradient(
                Gradient(colors: [
                    Color(red: 210/255, green: 220/255, blue: 232/255).opacity(0.31),
                    Color(red: 100/255, green: 116/255, blue: 139/255).opacity(0.05)
                ]),
                startPoint: CGPoint(x: 0, y: padTop),
                endPoint: CGPoint(x: 0, y: padTop + plotH)
            ))

            let holdPath = buildSmoothCatmullRomPath(holdPts)
            context.stroke(
                holdPath,
                with: .color(InsightThemeColors.greenPill.opacity(0.55)),
                style: StrokeStyle(lineWidth: 1.1, dash: [4, 3])
            )
            context.stroke(
                livePath,
                with: .color(Color(red: 224/255, green: 232/255, blue: 240/255).opacity(0.92)),
                lineWidth: 1.5
            )
        }

        // Interactive hover crosshair + frequency/note/dB readout
        if let hover = spectrumHoverPoint,
           hover.x >= padLeft, hover.x <= padLeft + plotW,
           hover.y >= padTop, hover.y <= padTop + plotH {
            var cross = Path()
            cross.move(to: CGPoint(x: hover.x, y: padTop))
            cross.addLine(to: CGPoint(x: hover.x, y: padTop + plotH))
            cross.move(to: CGPoint(x: padLeft, y: hover.y))
            cross.addLine(to: CGPoint(x: padLeft + plotW, y: hover.y))
            context.stroke(cross, with: .color(InsightThemeColors.labelText.opacity(0.45)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

            let xFrac = Double((hover.x - padLeft) / plotW)
            let hoverHz = pow(10.0, logMin + xFrac * (logMax - logMin))
            let cursorDb = maxDb - Double((hover.y - padTop) / plotH) * (maxDb - minDb)
            let sampledDb: Double = {
                guard n > 1 && telemetry.hasAnySignal else { return cursorDb }
                let idxF = xFrac * Double(n - 1)
                let i0 = max(0, min(n - 1, Int(floor(idxF))))
                let i1 = max(0, min(n - 1, i0 + 1))
                let t = idxF - Double(i0)
                let norm = Double(bins[i0]) * (1.0 - t) + Double(bins[i1]) * t
                return -90.0 + norm * 90.0 + tiltAt(hoverHz)
            }()

            let freqLabel = hoverHz >= 1000.0 ? String(format: "%.2f kHz", hoverHz / 1000.0) : String(format: "%.0f Hz", hoverHz)
            let noteLabel = freqToNoteName(hoverHz)
            let badgeText = String(format: "%@ (%@)  %.1f dB", freqLabel, noteLabel, sampledDb)

            let boxW: CGFloat = 178
            let boxH: CGFloat = 20
            let bx = min(padLeft + plotW - boxW - 4, max(padLeft + 4, hover.x + 8))
            let by = max(padTop + 4, min(padTop + plotH - boxH - 4, hover.y - boxH - 6))
            let badgeRect = CGRect(x: bx, y: by, width: boxW, height: boxH)
            context.fill(Path(roundedRect: badgeRect, cornerRadius: 4), with: .color(InsightThemeColors.outerBg.opacity(0.92)))
            context.stroke(Path(roundedRect: badgeRect, cornerRadius: 4), with: .color(InsightThemeColors.cardBorder), lineWidth: 1)
            context.draw(
                Text(badgeText).font(.system(size: 9.5, weight: .semibold, design: .monospaced)).foregroundColor(InsightThemeColors.shortTermWhite),
                at: CGPoint(x: bx + boxW * 0.5, y: by + boxH * 0.5)
            )
        }
    }

    private func buildSmoothCatmullRomPath(_ pts: [CGPoint]) -> Path {
        var path = Path()
        guard let first = pts.first else { return path }
        path.move(to: first)
        guard pts.count > 1 else { return path }
        for i in 0..<(pts.count - 1) {
            let p0 = pts[max(0, i - 1)]
            let p1 = pts[i]
            let p2 = pts[i + 1]
            let p3 = pts[min(pts.count - 1, i + 2)]
            let cp1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6.0, y: p1.y + (p2.y - p0.y) / 6.0)
            let cp2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6.0, y: p2.y - (p3.y - p1.y) / 6.0)
            path.addCurve(to: p2, control1: cp1, control2: cp2)
        }
        return path
    }

    private func freqToNoteName(_ hz: Double) -> String {
        guard hz >= 20.0, hz <= 20000.0 else { return "-" }
        let midiFloat = 69.0 + 12.0 * log2(hz / 440.0)
        let midi = Int(midiFloat.rounded())
        let cents = Int(((midiFloat - Double(midi)) * 100.0).rounded())
        let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
        let noteIdx = ((midi % 12) + 12) % 12
        let octave = (midi / 12) - 1
        return String(format: "%@%d %+dc", names[noteIdx], octave, cents)
    }

    // MARK: - 5. Spectrogram Card (3D Isometric Mountain Terrain Waterfall)

    private var spectrogramCard: some View {
        insightCardShell(title: EditorInsightModule.spectrogram.localizedTitle) {
            VStack(spacing: 0) {
                GeometryReader { geo in
                    Canvas { context, size in
                        drawSpectrogram3DCanvas(context: context, size: size)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }

                HStack(spacing: 2) {
                    ForEach(EditorSpectrogramCameraAngle.allCases) { angle in
                        let active = cameraAngle == angle
                        Button {
                            cameraAngle = angle
                        } label: {
                            Text(angle.localizedTitle)
                                .font(.system(size: 10, weight: active ? .semibold : .medium))
                                .foregroundColor(active ? Color(red: 253/255, green: 211/255, blue: 128/255) : InsightThemeColors.axisText)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(active ? InsightThemeColors.amberWarn.opacity(0.17) : Color.clear)
                                .cornerRadius(3)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 3)
                                        .stroke(active ? InsightThemeColors.amberWarn : Color.clear, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(InsightThemeColors.outerBg)
                .cornerRadius(4)
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(Color(red: 48/255, green: 56/255, blue: 68/255), lineWidth: 1)
                )
                .padding(.bottom, 6)
            }
        }
    }

    private func drawSpectrogram3DCanvas(context: GraphicsContext, size: CGSize) {
        let (yawDeg, pitchDeg) = cameraAngle.projectionAnglesDeg
        let yawRad = yawDeg * .pi / 180.0
        let pitchRad = pitchDeg * .pi / 180.0
        let cosY = cos(yawRad), sinY = sin(yawRad)
        let cosP = cos(pitchRad), sinP = sin(pitchRad)
        let scale = Double(min(size.width, size.height)) * 0.34
        let cx = Double(size.width) * 0.49
        let cy = Double(size.height) * 0.56

        func project(_ x: Double, _ y: Double, _ z: Double) -> (pt: CGPoint, depth: Double) {
            let x1 = x * cosY - z * sinY
            let z1 = x * sinY + z * cosY
            let yScaled = y * 0.62
            let y2 = yScaled * cosP - z1 * sinP
            let depth = yScaled * sinP + z1 * cosP
            return (CGPoint(x: cx + x1 * scale, y: cy - y2 * scale), depth)
        }

        // Base grid rectangle
        let c0 = project(-1, 0, -1).pt
        let c1 = project(1, 0, -1).pt
        let c2 = project(1, 0, 1).pt
        let c3 = project(-1, 0, 1).pt
        var basePath = Path()
        basePath.move(to: c0)
        basePath.addLine(to: c1)
        basePath.addLine(to: c2)
        basePath.addLine(to: c3)
        basePath.closeSubpath()
        context.stroke(basePath, with: .color(Color(red: 52/255, green: 62/255, blue: 76/255).opacity(0.66)), lineWidth: 1)

        // Internal crosshairs on floor
        var floorGrid = Path()
        floorGrid.move(to: project(-1, 0, 0).pt)
        floorGrid.addLine(to: project(1, 0, 0).pt)
        floorGrid.move(to: project(0, 0, -1).pt)
        floorGrid.addLine(to: project(0, 0, 1).pt)
        context.stroke(floorGrid, with: .color(InsightThemeColors.gridLine.opacity(0.55)), lineWidth: 0.8)

        // 3D Frequency ticks along front edge (z = 1.04)
        let logMin = log10(20.0)
        let logMax = log10(20000.0)
        let freqLabels: [(Double, String)] = [
            (25, "25"), (100, "100"), (500, "500"), (1000, "1k"),
            (2000, "2k"), (5000, "5k"), (10000, "10k"), (20000, "20k")
        ]
        for (hz, text) in freqLabels {
            let xNorm = -1.0 + 2.0 * (log10(hz) - logMin) / (logMax - logMin)
            let p = project(xNorm, 0, 1.10).pt
            context.draw(
                Text(text).font(.system(size: 8.5, design: .monospaced)).foregroundColor(InsightThemeColors.axisText),
                at: p
            )
        }

        // 3D Time ticks along left edge (x = -1.10)
        let timeTicks: [(Double, String)] = [(1.0, "0"), (1.0 / 3.0, "5"), (-1.0 / 3.0, "10"), (-1.0, "15")]
        for (zNorm, text) in timeTicks {
            let p = project(-1.12, 0, zNorm).pt
            context.draw(
                Text(text).font(.system(size: 8.5, design: .monospaced)).foregroundColor(InsightThemeColors.axisText),
                at: p
            )
        }

        // 3D dB vertical axis along back-left corner (-1, 0..1, -1)
        let dbBase = project(-1.0, 0.0, -1.0).pt
        let dbTop = project(-1.0, 1.0, -1.0).pt
        var dbAxis = Path()
        dbAxis.move(to: dbBase)
        dbAxis.addLine(to: dbTop)
        context.stroke(dbAxis, with: .color(InsightThemeColors.gridLine), lineWidth: 0.9)
        let dbTicks: [(Double, String)] = [(0.0, "-90"), (0.5, "-45"), (1.0, "0 dB")]
        for (yNorm, text) in dbTicks {
            let p = project(-1.08, yNorm, -1.04).pt
            context.draw(
                Text(text).font(.system(size: 8, design: .monospaced)).foregroundColor(InsightThemeColors.axisText),
                at: p,
                anchor: .trailing
            )
        }

        // Draw 3D mountain terrain surface using painter's algorithm (back-to-front)
        let rows = telemetry.spectrogramRows
        guard telemetry.hasAnySignal, rows.count >= 2, let firstRow = rows.first, firstRow.count >= 2 else {
            return
        }

        let targetR = min(40, rows.count)
        let targetC = min(48, firstRow.count)
        var grid = [[Double]](repeating: [Double](repeating: 0.0, count: targetC), count: targetR)
        for r in 0..<targetR {
            let srcR = min(rows.count - 1, (r * (rows.count - 1)) / max(1, targetR - 1))
            let row = rows[srcR]
            for c in 0..<targetC {
                let srcC = min(row.count - 1, (c * (row.count - 1)) / max(1, targetC - 1))
                grid[r][c] = Double(max(0.0, min(1.0, row[srcC])))
            }
        }

        var projectedVerts = [[(pt: CGPoint, depth: Double)]](
            repeating: Array(repeating: (pt: CGPoint.zero, depth: 0.0), count: targetC),
            count: targetR
        )
        for r in 0..<targetR {
            // r=0 oldest (z=-1), r=targetR-1 newest (z=+1)
            let z = -1.0 + 2.0 * Double(r) / Double(max(1, targetR - 1))
            for c in 0..<targetC {
                let x = -1.0 + 2.0 * Double(c) / Double(max(1, targetC - 1))
                projectedVerts[r][c] = project(x, grid[r][c], z)
            }
        }

        struct TerrainQuad {
            let p0: CGPoint
            let p1: CGPoint
            let p2: CGPoint
            let p3: CGPoint
            let depth: Double
            let mag: Double
        }

        var quads: [TerrainQuad] = []
        quads.reserveCapacity((targetR - 1) * (targetC - 1))
        for r in 0..<(targetR - 1) {
            for c in 0..<(targetC - 1) {
                let v0 = projectedVerts[r][c]
                let v1 = projectedVerts[r][c + 1]
                let v2 = projectedVerts[r + 1][c + 1]
                let v3 = projectedVerts[r + 1][c]
                let avgDepth = (v0.depth + v1.depth + v2.depth + v3.depth) * 0.25
                let avgMag = (grid[r][c] + grid[r][c + 1] + grid[r + 1][c + 1] + grid[r + 1][c]) * 0.25
                quads.append(TerrainQuad(p0: v0.pt, p1: v1.pt, p2: v2.pt, p3: v3.pt, depth: avgDepth, mag: avgMag))
            }
        }
        quads.sort { $0.depth < $1.depth }

        for q in quads {
            var path = Path()
            path.move(to: q.p0)
            path.addLine(to: q.p1)
            path.addLine(to: q.p2)
            path.addLine(to: q.p3)
            path.closeSubpath()

            let fillCol = evaluateMagmaColor(q.mag)
            context.fill(path, with: .color(fillCol))
            let ridgeAlpha = q.mag > 0.12 ? 0.36 : 0.15
            context.stroke(path, with: .color(evaluateMagmaColor(min(1.0, q.mag + 0.10)).opacity(ridgeAlpha)), lineWidth: 0.55)
        }
    }

    private func evaluateMagmaColor(_ tRaw: Double) -> Color {
        let t = max(0.0, min(1.0, tRaw))
        let stops: [(Double, Double, Double, Double)] = [
            (0.00, 18/255, 12/255, 42/255),
            (0.28, 92/255, 18/255, 110/255),
            (0.56, 187/255, 55/255, 84/255),
            (0.80, 249/255, 140/255, 10/255),
            (1.00, 252/255, 244/255, 166/255)
        ]
        for i in 0..<(stops.count - 1) {
            let s0 = stops[i]
            let s1 = stops[i + 1]
            if t <= s1.0 {
                let span = max(1e-5, s1.0 - s0.0)
                let f = (t - s0.0) / span
                return Color(
                    red: s0.1 + (s1.1 - s0.1) * f,
                    green: s0.2 + (s1.2 - s0.2) * f,
                    blue: s0.3 + (s1.3 - s0.3) * f
                )
            }
        }
        return Color(red: 252/255, green: 244/255, blue: 166/255)
    }

    // MARK: - 6. History Card

    private var historyCard: some View {
        insightCardShell(title: EditorInsightModule.history.localizedTitle) {
            GeometryReader { geo in
                Canvas { context, size in
                    drawHistoryCanvas(context: context, size: size)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
    }

    private func drawHistoryCanvas(context: GraphicsContext, size: CGSize) {
        let padLeft: CGFloat = 10
        let padRight: CGFloat = 34
        let padTop: CGFloat = 24
        let padBottom: CGFloat = 18
        let plotW = max(20, size.width - padLeft - padRight)
        let plotH = max(20, size.height - padTop - padBottom)
        let minLufs = -70.0
        let maxLufs = 0.0

        func lufsToY(_ lufs: Double) -> CGFloat {
            let clamped = max(minLufs, min(maxLufs, lufs))
            let frac = (maxLufs - clamped) / (maxLufs - minLufs)
            return padTop + CGFloat(frac) * plotH
        }

        // Horizontal LUFS grid & right-hand axis ticks
        for val in stride(from: 0, through: -70, by: -10) {
            let y = lufsToY(Double(val))
            var line = Path()
            line.move(to: CGPoint(x: padLeft, y: y))
            line.addLine(to: CGPoint(x: padLeft + plotW, y: y))
            context.stroke(line, with: .color(InsightThemeColors.gridLine), lineWidth: 1)
            context.draw(
                Text("\(val)").font(.system(size: 8.5, design: .monospaced)).foregroundColor(InsightThemeColors.axisText),
                at: CGPoint(x: padLeft + plotW + 5, y: y),
                anchor: .leading
            )
        }

        // Vertical time ticks (0.0s .. 24.0s over 240 samples @ ~10Hz)
        let totalSecs = max(24.0, Double(max(1, telemetry.historyInt.count)) * 0.1)
        let tickCount = 12
        for i in 0...tickCount {
            let frac = CGFloat(i) / CGFloat(tickCount)
            let x = padLeft + frac * plotW
            var vLine = Path()
            vLine.move(to: CGPoint(x: x, y: padTop))
            vLine.addLine(to: CGPoint(x: x, y: padTop + plotH))
            context.stroke(vLine, with: .color(InsightThemeColors.gridLine.opacity(0.6)), lineWidth: 0.8)
            let secLabel = String(format: "%.1fs", totalSecs * Double(frac))
            context.draw(
                Text(secLabel).font(.system(size: 8.5, design: .monospaced)).foregroundColor(InsightThemeColors.axisText),
                at: CGPoint(x: x, y: padTop + plotH + 9)
            )
        }

        // Top-left legend
        let legendItems: [(String, Color)] = [
            ("Integrated", InsightThemeColors.greenPill),
            ("Short Term", InsightThemeColors.shortTermWhite),
            ("Momentary", InsightThemeColors.momentarySlate),
            (String(format: "Target (%.0f LUFS)", activeTargetLufs), InsightThemeColors.redOver)
        ]
        var lx = padLeft + 4
        let ly: CGFloat = 11
        for (label, col) in legendItems {
            context.fill(Path(ellipseIn: CGRect(x: lx, y: ly - 3, width: 6, height: 6)), with: .color(col))
            context.draw(
                Text(label).font(.system(size: 9.5)).foregroundColor(InsightThemeColors.labelText),
                at: CGPoint(x: lx + 9, y: ly),
                anchor: .leading
            )
            lx += CGFloat(label.count) * 5.6 + 24
        }

        // Dashed target reference line
        let targetY = lufsToY(activeTargetLufs)
        var targetPath = Path()
        targetPath.move(to: CGPoint(x: padLeft, y: targetY))
        targetPath.addLine(to: CGPoint(x: padLeft + plotW, y: targetY))
        context.stroke(
            targetPath,
            with: .color(InsightThemeColors.redOver.opacity(0.82)),
            style: StrokeStyle(lineWidth: 1.3, dash: [5, 4])
        )

        let count = min(telemetry.historyInt.count, min(telemetry.historyShort.count, telemetry.historyMom.count))
        guard count > 1 && telemetry.hasAnySignal else { return }

        func buildTrace(_ values: [Float]) -> Path {
            var p = Path()
            for i in 0..<count {
                let x = padLeft + (CGFloat(i) / CGFloat(max(1, count - 1))) * plotW
                let y = lufsToY(Double(values[i]))
                if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
            }
            return p
        }

        context.stroke(buildTrace(telemetry.historyMom), with: .color(InsightThemeColors.momentarySlate.opacity(0.82)), lineWidth: 1.2)
        context.stroke(buildTrace(telemetry.historyShort), with: .color(InsightThemeColors.shortTermWhite.opacity(0.85)), lineWidth: 1.5)
        let intExceeds = Double(telemetry.integratedLufs) > (activeTargetLufs + 0.5)
        context.stroke(
            buildTrace(telemetry.historyInt),
            with: .color(intExceeds ? InsightThemeColors.redOver : InsightThemeColors.greenPill),
            lineWidth: 2.0
        )
    }
}

// MARK: - Sub-Page 3: Parametric EQ & Mix Assistant

private struct AudioEditorParametricEqView: View {
    @ObservedObject var vm: PlayerViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ParametricEqWorkbench(vm: vm)
            }
            .padding(20)
        }
    }
}

// MARK: - Sub-Page 4: Spatial & Speed/Pitch Workbench

private struct AudioEditorSpatialSpeedView: View {
    @ObservedObject var vm: PlayerViewModel
    @Binding var editorSpeed: Float
    @Binding var editorPitch: Float
    let hasAudio: Bool
    let isBusy: Bool
    let onLiveParamChange: () -> Void
    let onResetSpeedPitch: () -> Void
    let onApplySpatialAndSpeed: () -> Void

    private let accent = Color(red: 0.28, green: 0.78, blue: 1.0)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                NeoverbWorkbenchView(
                    params: Binding(
                        get: { EditorNeoverbAdapter.uiParams(from: vm.settings.dsp.neoverb) },
                        set: { updated in
                            EditorNeoverbAdapter.apply(updated, to: &vm.settings.dsp.neoverb)
                            vm.saveAndSyncDsp()
                            onLiveParamChange()
                        }
                    ),
                    onReset: {
                        vm.settings.dsp.neoverb = FurinaNeoverbModel()
                        vm.saveAndSyncDsp()
                        onLiveParamChange()
                    },
                    onPresetApplied: { _ in
                        vm.saveAndSyncDsp()
                        onLiveParamChange()
                    }
                )

                wsolaSpeedPitchCard
            }
            .padding(20)
        }
    }

    private var wsolaSpeedPitchCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Loc.t("独立变速与变调工作台 (高保真 WSOLA)", "Independent Time & Pitch Workbench (High-Fidelity WSOLA)"))
                        .font(.system(size: 14.5, weight: .bold))
                    Text(Loc.t("实时独立预览变速变调，点击右侧按钮可永久渲染至当前音频缓冲区", "Real-time non-destructive preview; click Apply to render onto the edit buffer"))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button(Loc.t("归位原速原调 (1.00x / 0 st)", "Reset (1.00x / 0 st)")) {
                    onResetSpeedPitch()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(Loc.t("应用空间与变速到音轨", "Apply Spatial & Speed to Track")) {
                    onApplySpatialAndSpeed()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(!hasAudio || isBusy)
            }

            HStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(Loc.t("播放倍速 (保持音调 0.50x - 2.00x)", "Playback Speed (Preserve Pitch 0.50x - 2.00x)"))
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                        Text(String(format: "%.2fx", editorSpeed))
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundColor(accent)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(editorSpeed) },
                            set: { newVal in
                                editorSpeed = Float(newVal)
                                onLiveParamChange()
                            }
                        ),
                        in: 0.50...2.00,
                        step: 0.01
                    )
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(Loc.t("音频移调 (升降半音 -12 - +12 st)", "Pitch Shift (-12 - +12 st)"))
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                        Text(String(format: "%+.1f st", editorPitch))
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundColor(accent)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(editorPitch) },
                            set: { newVal in
                                editorPitch = Float(newVal)
                                onLiveParamChange()
                            }
                        ),
                        in: -12.0...12.0,
                        step: 0.5
                    )
                }
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }
}

// MARK: - Sub-Page 5: VST3 / AU Effect Rack

private enum EditorPluginFormatFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case au = "AU"
    case vst3 = "VST3"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .all: return Loc.t("全部", "All")
        case .au: return Loc.t("AU", "AU")
        case .vst3: return Loc.t("VST3", "VST3")
        }
    }
}

private struct AudioEditorPluginRackView: View {
    @ObservedObject var pluginHost: PluginHostManager

    @State private var searchQuery: String = ""
    @State private var formatFilter: EditorPluginFormatFilter = .all
    @State private var bypassedIds: Set<String> = []

    private let accent = Color(red: 0.28, green: 0.78, blue: 1.0)

    private var filteredPlugins: [DiscoveredAudioPlugin] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return pluginHost.discoveredPlugins.filter { plugin in
            let matchesFormat: Bool = {
                switch formatFilter {
                case .all: return true
                case .au: return plugin.format == .audioUnit
                case .vst3: return plugin.format == .vst3
                }
            }()
            let matchesQuery = q.isEmpty ||
                plugin.name.localizedCaseInsensitiveContains(q) ||
                plugin.manufacturer.localizedCaseInsensitiveContains(q)
            return matchesFormat && matchesQuery
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                rackBrowserCard
                activeSlotsCard
            }
            .padding(20)
        }
        .onAppear {
            if pluginHost.discoveredPlugins.isEmpty && !pluginHost.isScanning {
                pluginHost.scanAllPlugins()
            }
        }
    }

    private var rackBrowserCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Loc.t("VST3 / AU 插件浏览器", "VST3 / AU Plugin Browser"))
                        .font(.system(size: 14.5, weight: .bold))
                    Text(Loc.t("扫描系统 AudioUnit 与 VST3 效果插件并挂载到机架插槽", "Scan macOS AudioUnits and VST3 plugins to mount onto the effect rack"))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button(pluginHost.isScanning ? Loc.t("扫描中...", "Scanning...") : Loc.t("扫描插件", "Scan Plugins")) {
                    pluginHost.scanAllPlugins()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(pluginHost.isScanning)
            }

            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    TextField(Loc.t("搜索插件名称、厂商...", "Search plugin name, vendor..."), text: $searchQuery)
                        .textFieldStyle(.plain)
                    if !searchQuery.isEmpty {
                        Button { searchQuery = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.28))
                .cornerRadius(8)

                Picker("", selection: $formatFilter) {
                    ForEach(EditorPluginFormatFilter.allCases) { f in
                        Text(f.localizedTitle).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 190)
            }

            if filteredPlugins.isEmpty {
                Text(pluginHost.discoveredPlugins.isEmpty
                     ? Loc.t("尚未发现插件，请点击「扫描插件」", "No plugins discovered yet. Click 'Scan Plugins'.")
                     : Loc.t("没有匹配的插件", "No matching plugins"))
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(18)
                    .background(Color.black.opacity(0.20))
                    .cornerRadius(8)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 10)], spacing: 10) {
                    ForEach(filteredPlugins) { plugin in
                        let alreadyAdded = pluginHost.rackPlugins.contains(where: { $0.id == plugin.id })
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(plugin.name)
                                    .font(.system(size: 12, weight: .semibold))
                                    .lineLimit(1)
                                Text("\(plugin.manufacturer) · \(localizedPluginFormat(plugin.format))")
                                    .font(.system(size: 10))
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button(alreadyAdded ? Loc.t("已添加", "Added") : Loc.t("添加到效果架", "Add to Rack")) {
                                pluginHost.addToRack(plugin)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(alreadyAdded)
                        }
                        .padding(10)
                        .background(Color.black.opacity(0.24))
                        .cornerRadius(8)
                    }
                }
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.045))
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.07), lineWidth: 1))
    }

    private var activeSlotsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(Loc.t("效果架插槽串联链 (Effect Rack Slots)", "Active Effect Rack Slots"))
                    .font(.system(size: 14, weight: .bold))
                Spacer()
                Text("\(pluginHost.rackPlugins.count) \(Loc.t("个插槽", "slots"))")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary)
            }

            if pluginHost.rackPlugins.isEmpty {
                Text(Loc.t("当前效果架为空，请从上方浏览器添加 AU / VST3 插件。", "Effect rack is empty. Add AU or VST3 plugins from the browser above."))
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(20)
                    .background(Color.black.opacity(0.22))
                    .cornerRadius(8)
            } else {
                VStack(spacing: 8) {
                    ForEach(Array(pluginHost.rackPlugins.enumerated()), id: \.element.id) { idx, plugin in
                        let isBypassed = bypassedIds.contains(plugin.id)
                        let statusText: String = {
                            if !plugin.isEnabled { return Loc.t("已停用 (Disabled)", "Disabled") }
                            if isBypassed { return Loc.t("已旁路 (Bypassed)", "Bypassed") }
                            return Loc.t("处理激活 (Active)", "Active")
                        }()
                        let statusColor: Color = (!plugin.isEnabled ? .secondary : (isBypassed ? .orange : .green))

                        HStack(spacing: 10) {
                            Text("#\(idx + 1)")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(accent)
                                .frame(width: 24)

                            Toggle(Loc.t("启用", "Enabled"), isOn: Binding(
                                get: { plugin.isEnabled },
                                set: { _ in pluginHost.toggleInRack(plugin) }
                            ))
                            .toggleStyle(.switch)
                            .controlSize(.mini)

                            Toggle(Loc.t("旁路", "Bypass"), isOn: Binding(
                                get: { isBypassed },
                                set: { on in
                                    if on { bypassedIds.insert(plugin.id) } else { bypassedIds.remove(plugin.id) }
                                }
                            ))
                            .toggleStyle(.checkbox)
                            .controlSize(.small)

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(plugin.name)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .lineLimit(1)
                                    Text(localizedPluginFormat(plugin.format))
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1.5)
                                        .background(accent.opacity(0.20))
                                        .cornerRadius(4)
                                }
                                Text("\(statusText) · \(plugin.manufacturer) · \(plugin.architectureInfo)")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(statusColor)
                                    .lineLimit(1)
                            }

                            Spacer()

                            Button(Loc.t("打开界面", "Open UI")) {
                                pluginHost.openPluginEditor(plugin)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                            .help(Loc.t("打开插件原生编辑界面", "Open plugin editor UI"))

                            Button {
                                pluginHost.moveInRack(fromIndex: idx, direction: -1)
                            } label: {
                                Image(systemName: "chevron.up")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .disabled(idx == 0)
                            .help(Loc.t("上移插件", "Move Up"))

                            Button {
                                pluginHost.moveInRack(fromIndex: idx, direction: 1)
                            } label: {
                                Image(systemName: "chevron.down")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .disabled(idx == pluginHost.rackPlugins.count - 1)
                            .help(Loc.t("下移插件", "Move Down"))

                            Button {
                                bypassedIds.remove(plugin.id)
                                pluginHost.removeFromRack(plugin)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .help(Loc.t("从效果架移除", "Remove from Rack"))
                        }
                        .padding(10)
                        .background(Color.black.opacity(0.24))
                        .cornerRadius(8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(plugin.isEnabled && !isBypassed ? accent.opacity(0.35) : Color.white.opacity(0.06), lineWidth: 1)
                        )
                    }
                }
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.045))
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.07), lineWidth: 1))
    }

    private func localizedPluginFormat(_ format: PluginFormat) -> String {
        switch format {
        case .audioUnit: return Loc.t("AU / AUv3", "AU / AUv3")
        case .vst3: return Loc.t("VST3", "VST3")
        }
    }
}
