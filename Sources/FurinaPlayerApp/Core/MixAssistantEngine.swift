import Foundation
import AVFoundation
import Accelerate

// MARK: - 1. EQ Preset Catalog & Bidirectional Sync

struct ClassicEqPreset: Identifiable, Equatable {
    let id: String
    let nameZh: String
    let nameEn: String
    let preampDb: Float
    let bands10: [Float]

    var name: String { Loc.t(nameZh, nameEn) }
}

struct ParametricEqPreset: Identifiable, Equatable {
    let id: String
    let name: String
    let preampDb: Float
    let tiltDb: Float
    let bands: [ParametricEqBandModel]
}

enum EqPresetCatalog {
    static let standardFrequencies: [Float] = [31.25, 62.5, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

    static let classicPresets: [ClassicEqPreset] = [
        ClassicEqPreset(id: "flat", nameZh: "平坦 Flat", nameEn: "Flat", preampDb: 0.0, bands10: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        ClassicEqPreset(id: "pop", nameZh: "流行 Pop", nameEn: "Pop", preampDb: -2.0, bands10: [-1.5, -0.5, 1.5, 3.0, 2.5, 0.5, -1.0, 0.5, 2.0, 2.5]),
        ClassicEqPreset(id: "rock", nameZh: "摇滚 Rock", nameEn: "Rock", preampDb: -3.5, bands10: [4.0, 3.0, 1.5, -1.0, -2.0, -0.5, 2.0, 3.5, 4.5, 3.5]),
        ClassicEqPreset(id: "jazz", nameZh: "爵士 Jazz", nameEn: "Jazz", preampDb: -2.5, bands10: [2.5, 1.5, 0.5, 1.8, -1.0, -1.0, 0.5, 2.0, 3.0, 2.5]),
        ClassicEqPreset(id: "classical", nameZh: "古典 Classical", nameEn: "Classical", preampDb: -2.0, bands10: [2.5, 1.5, 0.5, 0.0, -0.5, 0.0, 0.5, 2.0, 3.0, 3.5]),
        ClassicEqPreset(id: "electronic", nameZh: "电子 Electronic", nameEn: "Electronic", preampDb: -4.0, bands10: [5.0, 4.0, 1.5, -1.0, -2.0, 0.5, 1.5, 3.5, 4.5, 4.0]),
        ClassicEqPreset(id: "country", nameZh: "乡村 Country", nameEn: "Country", preampDb: -2.0, bands10: [1.0, 0.5, 0.0, 1.5, 2.0, 1.5, 2.5, 2.0, 1.5, 1.0]),
        ClassicEqPreset(id: "bass_boost", nameZh: "低音增强 Bass Boost", nameEn: "Bass Boost", preampDb: -5.0, bands10: [6.0, 5.0, 3.5, 1.5, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]),
        ClassicEqPreset(id: "treble_boost", nameZh: "高音增强 Treble Boost", nameEn: "Treble Boost", preampDb: -4.5, bands10: [0.0, 0.0, 0.0, 0.0, 0.0, 0.5, 2.0, 3.5, 5.0, 5.5])
    ]

    static let parametricPresets: [ParametricEqPreset] = [
        ParametricEqPreset(
            id: "para_flat",
            name: "Flat",
            preampDb: 0.0,
            tiltDb: 0.0,
            bands: DspSettingsModel.defaultTenBandParametricNodes()
        ),
        ParametricEqPreset(
            id: "para_harman_warm",
            name: "Harman Warm",
            preampDb: -3.5,
            tiltDb: -0.6,
            bands: [
                ParametricEqBandModel(filterType: 1, freqHz: 90, gainDb: 3.5, q: 0.71),
                ParametricEqBandModel(filterType: 0, freqHz: 240, gainDb: -1.4, q: 1.25),
                ParametricEqBandModel(filterType: 0, freqHz: 1100, gainDb: 0.4, q: 1.1),
                ParametricEqBandModel(filterType: 0, freqHz: 3200, gainDb: 1.6, q: 1.4),
                ParametricEqBandModel(filterType: 2, freqHz: 9500, gainDb: 1.2, q: 0.71)
            ]
        ),
        ParametricEqPreset(
            id: "para_vocal_air",
            name: "Vocal Air",
            preampDb: -3.0,
            tiltDb: 0.5,
            bands: [
                ParametricEqBandModel(filterType: 1, freqHz: 100, gainDb: -1.2, q: 0.71),
                ParametricEqBandModel(filterType: 0, freqHz: 280, gainDb: -1.8, q: 1.4),
                ParametricEqBandModel(filterType: 0, freqHz: 2400, gainDb: 2.6, q: 1.2),
                ParametricEqBandModel(filterType: 0, freqHz: 5500, gainDb: -1.0, q: 2.2),
                ParametricEqBandModel(filterType: 2, freqHz: 10500, gainDb: 3.2, q: 0.71)
            ]
        ),
        ParametricEqPreset(
            id: "para_bass_punch",
            name: "Bass Punch",
            preampDb: -4.5,
            tiltDb: -0.8,
            bands: [
                ParametricEqBandModel(filterType: 1, freqHz: 75, gainDb: 4.5, q: 0.75),
                ParametricEqBandModel(filterType: 0, freqHz: 135, gainDb: 2.0, q: 1.4),
                ParametricEqBandModel(filterType: 0, freqHz: 340, gainDb: -1.8, q: 1.3),
                ParametricEqBandModel(filterType: 0, freqHz: 2800, gainDb: 1.2, q: 1.3),
                ParametricEqBandModel(filterType: 2, freqHz: 10000, gainDb: 1.5, q: 0.71)
            ]
        )
    ]

    /// Evaluates RBJ biquad magnitude response in dB at a target frequency, matching FurinaCoreDSP.
    static func evaluateBiquadMagnitudeDb(
        band: ParametricEqBandModel,
        at freqHz: Float,
        sampleRate: Float = 48000.0
    ) -> Float {
        guard band.enabled, sampleRate > 0, freqHz > 0, freqHz < sampleRate * 0.495 else { return 0 }
        let f0 = min(max(band.freqHz, 10.0), sampleRate * 0.49)
        let q = max(band.q, 0.1)
        let w0 = 2.0 * Float.pi * f0 / sampleRate
        let cosW0 = cosf(w0)
        let sinW0 = sinf(w0)

        var b0: Float = 1, b1: Float = 0, b2: Float = 0
        var a0: Float = 1, a1: Float = 0, a2: Float = 0

        switch band.filterType {
        case 0: // Peak
            if abs(band.gainDb) < 0.005 { return 0 }
            let A = powf(10.0, band.gainDb / 40.0)
            let alpha = sinW0 / (2.0 * q)
            b0 = 1.0 + alpha * A
            b1 = -2.0 * cosW0
            b2 = 1.0 - alpha * A
            a0 = 1.0 + alpha / A
            a1 = -2.0 * cosW0
            a2 = 1.0 - alpha / A

        case 1: // LowShelf
            if abs(band.gainDb) < 0.005 { return 0 }
            let A = powf(10.0, band.gainDb / 40.0)
            let alpha = sinW0 / (2.0 * max(q, 0.25))
            let twoSqrtAAlpha = 2.0 * sqrtf(A) * alpha
            b0 = A * ((A + 1.0) - (A - 1.0) * cosW0 + twoSqrtAAlpha)
            b1 = 2.0 * A * ((A - 1.0) - (A + 1.0) * cosW0)
            b2 = A * ((A + 1.0) - (A - 1.0) * cosW0 - twoSqrtAAlpha)
            a0 = (A + 1.0) + (A - 1.0) * cosW0 + twoSqrtAAlpha
            a1 = -2.0 * ((A - 1.0) + (A + 1.0) * cosW0)
            a2 = (A + 1.0) + (A - 1.0) * cosW0 - twoSqrtAAlpha

        case 2: // HighShelf
            if abs(band.gainDb) < 0.005 { return 0 }
            let A = powf(10.0, band.gainDb / 40.0)
            let alpha = sinW0 / (2.0 * max(q, 0.25))
            let twoSqrtAAlpha = 2.0 * sqrtf(A) * alpha
            b0 = A * ((A + 1.0) + (A - 1.0) * cosW0 + twoSqrtAAlpha)
            b1 = -2.0 * A * ((A - 1.0) + (A + 1.0) * cosW0)
            b2 = A * ((A + 1.0) + (A - 1.0) * cosW0 - twoSqrtAAlpha)
            a0 = (A + 1.0) - (A - 1.0) * cosW0 + twoSqrtAAlpha
            a1 = 2.0 * ((A - 1.0) - (A + 1.0) * cosW0)
            a2 = (A + 1.0) - (A - 1.0) * cosW0 - twoSqrtAAlpha

        case 3: // LowPass
            let alpha = sinW0 / (2.0 * q)
            b0 = (1.0 - cosW0) * 0.5
            b1 = 1.0 - cosW0
            b2 = (1.0 - cosW0) * 0.5
            a0 = 1.0 + alpha
            a1 = -2.0 * cosW0
            a2 = 1.0 - alpha

        case 4: // HighPass
            let alpha = sinW0 / (2.0 * q)
            b0 = (1.0 + cosW0) * 0.5
            b1 = -(1.0 + cosW0)
            b2 = (1.0 + cosW0) * 0.5
            a0 = 1.0 + alpha
            a1 = -2.0 * cosW0
            a2 = 1.0 - alpha

        case 5: // Notch
            let alpha = sinW0 / (2.0 * q)
            b0 = 1.0
            b1 = -2.0 * cosW0
            b2 = 1.0
            a0 = 1.0 + alpha
            a1 = -2.0 * cosW0
            a2 = 1.0 - alpha

        default:
            return 0
        }

        let invA0 = 1.0 / max(a0, 1e-12)
        let nb0 = Double(b0 * invA0)
        let nb1 = Double(b1 * invA0)
        let nb2 = Double(b2 * invA0)
        let na1 = Double(a1 * invA0)
        let na2 = Double(a2 * invA0)

        let omega = 2.0 * Double.pi * Double(freqHz) / Double(sampleRate)
        let cos1 = cos(omega)
        let sin1 = sin(omega)
        let cos2 = cos(2.0 * omega)
        let sin2 = sin(2.0 * omega)

        let numRe = nb0 + nb1 * cos1 + nb2 * cos2
        let numIm = -nb1 * sin1 - nb2 * sin2
        let denRe = 1.0 + na1 * cos1 + na2 * cos2
        let denIm = -na1 * sin1 - na2 * sin2

        let numSq = numRe * numRe + numIm * numIm
        let denSq = max(denRe * denRe + denIm * denIm, 1e-14)
        let ratio = max(numSq / denSq, 1e-12)
        return Float(10.0 * log10(ratio))
    }

    static func evaluateCurveDb(bands: [ParametricEqBandModel], at frequencies: [Float]) -> [Float] {
        frequencies.map { freq in
            bands.reduce(Float(0)) { acc, band in
                acc + evaluateBiquadMagnitudeDb(band: band, at: freq)
            }
        }
    }

    static func sync10BandsFromParametric(_ bands: [ParametricEqBandModel]) -> [Float] {
        let evaluated = evaluateCurveDb(bands: bands, at: standardFrequencies)
        return evaluated.map { raw in
            let clamped = min(max(raw, -24.0), 24.0)
            let rounded = (clamped * 10.0).rounded() / 10.0
            return abs(rounded) < 0.05 ? 0.0 : rounded
        }
    }

    static func syncParametric10FromBands(
        _ bands10: [Float],
        existing: [ParametricEqBandModel]
    ) -> [ParametricEqBandModel] {
        standardFrequencies.enumerated().map { idx, freq in
            let gain: Float = idx < bands10.count ? min(max(bands10[idx], -24.0), 24.0) : 0.0
            let filterType: Int32 = idx == 0 ? 1 : (idx == standardFrequencies.count - 1 ? 2 : 0)
            let q: Float = (idx == 0 || idx == standardFrequencies.count - 1) ? 0.71 : 1.41
            let existingId = existing.indices.contains(idx) ? existing[idx].id : UUID()
            return ParametricEqBandModel(
                id: existingId,
                enabled: true,
                filterType: filterType,
                freqHz: freq,
                gainDb: (gain * 10.0).rounded() / 10.0,
                q: q,
                scope: 0
            )
        }
    }

    static func recommendedAutoPreamp(
        bands10: [Float],
        parametric: [ParametricEqBandModel]
    ) -> Float {
        let maxGraphic = bands10.max() ?? 0.0
        var maxParametric: Float = 0.0
        if !parametric.isEmpty {
            let sweepCount = 64
            let minLog = log10(Float(20.0))
            let maxLog = log10(Float(20000.0))
            var freqs = [Float]()
            freqs.reserveCapacity(sweepCount)
            for i in 0..<sweepCount {
                let t = Float(i) / Float(sweepCount - 1)
                freqs.append(powf(10.0, minLog + t * (maxLog - minLog)))
            }
            maxParametric = evaluateCurveDb(bands: parametric, at: freqs).max() ?? 0.0
        }
        let peakGain = max(0.0, max(maxGraphic, maxParametric))
        let rounded = (min(peakGain, 24.0) * 10.0).rounded() / 10.0
        return rounded < 0.05 ? 0.0 : -rounded
    }
}

// MARK: - 2. Mix Assistant Analyzer

struct MixTargetProfile: Identifiable, Hashable {
    let id: String
    let nameZh: String
    let nameEn: String
    let subtitleZh: String
    let subtitleEn: String
    let anchors: [(freq: Float, db: Float)]
    let descriptionZh: String
    let descriptionEn: String

    var name: String { Loc.t(nameZh, nameEn) }
    var subtitle: String { Loc.t(subtitleZh, subtitleEn) }
    var description: String { Loc.t(descriptionZh, descriptionEn) }

    static func == (lhs: MixTargetProfile, rhs: MixTargetProfile) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

struct MixAssistantAnalysisResult: Equatable {
    var targetId: String
    var targetName: String
    var detectedGenreName: String
    var spectralIssueSummary: String
    var dynamicRangeDb: Float
    var bands10: [Float]
    var parametricBands: [ParametricEqBandModel]
    var preampDb: Float
    var bandEnergiesDb: [Float]
}

enum MixAssistantAnalyzer {
    static let targetProfiles: [MixTargetProfile] = [
        MixTargetProfile(
            id: "auto_genre",
            nameZh: "智能曲风识别 (Auto)",
            nameEn: "Auto Match (Genre)",
            subtitleZh: "根据当前曲目频谱与动态自动匹配最佳目标曲线",
            subtitleEn: "Automatically matches the best target curve from track spectrum and dynamics",
            anchors: [
                (31.25, 0.5), (62.5, 0.8), (125, 0.3), (250, -0.5), (500, 0.0),
                (1000, 0.2), (2000, 0.6), (4000, 0.8), (8000, 0.5), (16000, 0.4)
            ],
            descriptionZh: "分析音频频段分布与动态范围，自动切换到最契合曲风的目标频响。",
            descriptionEn: "Analyzes spectral energy distribution and dynamic range to select the best-fitting genre target."
        ),
        MixTargetProfile(
            id: "balanced_master",
            nameZh: "母带均衡 (Balanced Master)",
            nameEn: "Balanced Master",
            subtitleZh: "中性参考级全频平衡，保留自然空间与结像",
            subtitleEn: "Neutral reference full-band balance preserving natural space and imaging",
            anchors: [
                (31.25, 0.2), (62.5, 0.4), (125, 0.0), (250, -0.4), (500, 0.0),
                (1000, 0.0), (2000, 0.3), (4000, 0.5), (8000, 0.4), (16000, 0.2)
            ],
            descriptionZh: "修正局部频段堆积与凹陷，维持平滑自然的母带级参考响应。",
            descriptionEn: "Corrects localized resonances and dips while maintaining a smooth mastering-grade reference response."
        ),
        MixTargetProfile(
            id: "warm_vocals",
            nameZh: "温润人声 (Warm Vocals)",
            nameEn: "Warm Vocals",
            subtitleZh: "突出中频质感与唇齿清晰度，柔化高频刺耳感",
            subtitleEn: "Enhances midrange intimacy and vocal articulation while smoothing harsh highs",
            anchors: [
                (31.25, -0.5), (62.5, 0.4), (125, 0.8), (250, -0.8), (500, 0.6),
                (1000, 1.4), (2000, 2.0), (4000, 0.6), (8000, -0.5), (16000, 0.3)
            ],
            descriptionZh: "适度清理 250 Hz 浑浊感，强化 1-2 kHz 人声临场厚度并控制齿音。",
            descriptionEn: "Cleans up 250 Hz muddiness, reinforces 1-2 kHz vocal presence, and tames sibilance."
        ),
        MixTargetProfile(
            id: "bass_punch",
            nameZh: "饱满低潜 (Bass Punch)",
            nameEn: "Bass Punch",
            subtitleZh: "增强超低频下潜与底鼓冲击力，中低频不糊",
            subtitleEn: "Boosts sub-bass extension and kick impact without low-mid mud",
            anchors: [
                (31.25, 3.6), (62.5, 3.2), (125, 1.4), (250, -1.2), (500, -0.4),
                (1000, 0.0), (2000, 0.6), (4000, 0.8), (8000, 0.6), (16000, 0.5)
            ],
            descriptionZh: "抬升 31-80 Hz 下潜与冲击感，同时挖空 250 Hz 防止低频掩蔽。",
            descriptionEn: "Lifts 31-80 Hz weight and punch while dipping 250 Hz to prevent bass masking."
        ),
        MixTargetProfile(
            id: "drums_transient",
            nameZh: "鼓组瞬态 (Drums & Transient)",
            nameEn: "Drums & Transient",
            subtitleZh: "强调底鼓弹性、军鼓敲击感与镲片空气感",
            subtitleEn: "Emphasizes kick snap, snare crack, and cymbal air",
            anchors: [
                (31.25, 2.2), (62.5, 2.8), (125, -0.8), (250, -1.6), (500, 0.4),
                (1000, 0.6), (2000, 1.8), (4000, 2.4), (8000, 2.0), (16000, 1.4)
            ],
            descriptionZh: "收紧中低频冗余，放大鼓皮瞬态与 4-8 kHz 打击乐泛音细节。",
            descriptionEn: "Tightens low-mid overhang and brings out drum skin transients and 4-8 kHz percussion shimmer."
        ),
        MixTargetProfile(
            id: "modern_pop",
            nameZh: "现代流行 (Modern Pop)",
            nameEn: "Modern Pop",
            subtitleZh: "紧致低频 + 贴耳人声 + 明亮细腻的高频光泽",
            subtitleEn: "Tight bass, upfront vocals, and polished top-end sheen",
            anchors: [
                (31.25, 1.6), (62.5, 2.0), (125, 0.5), (250, -1.0), (500, 0.2),
                (1000, 0.8), (2000, 1.5), (4000, 1.8), (8000, 1.6), (16000, 1.2)
            ],
            descriptionZh: "兼顾商业流行音乐的律动低频与明快人声分离度。",
            descriptionEn: "Balances tight commercial pop low-end groove with crisp vocal separation."
        ),
        MixTargetProfile(
            id: "acg_vibrant",
            nameZh: "日系燃曲 / ACG (ACG Vibrant)",
            nameEn: "ACG Vibrant",
            subtitleZh: "高解析华丽高频与富有张力的女声中高频段",
            subtitleEn: "High-definition sparkle and expressive upper-mid vocal energy",
            anchors: [
                (31.25, 1.2), (62.5, 1.6), (125, 0.2), (250, -1.2), (500, 0.4),
                (1000, 1.0), (2000, 2.2), (4000, 2.0), (8000, 2.4), (16000, 2.6)
            ],
            descriptionZh: "为二次元编曲与日系高亢人声优化瞬态亮度、弦乐光泽与低频速度感。",
            descriptionEn: "Optimizes transient clarity, string sheen, and fast low-end response for J-Pop and ACG arrangements."
        ),
        MixTargetProfile(
            id: "rock_energy",
            nameZh: "摇滚能量 (Rock Energy)",
            nameEn: "Rock Energy",
            subtitleZh: "厚实失真吉他密度与有力的鼓组中低频支撑",
            subtitleEn: "Dense guitar body and driving drum low-mid weight",
            anchors: [
                (31.25, 1.8), (62.5, 2.2), (125, 1.0), (250, -1.0), (500, -0.5),
                (1000, 0.6), (2000, 1.8), (4000, 2.2), (8000, 1.4), (16000, 0.8)
            ],
            descriptionZh: "平衡贝斯下潜与电吉他中高频冲劲，避免长时间聆听产生疲惫。",
            descriptionEn: "Balances bass drive and electric guitar bite while preventing listener fatigue."
        ),
        MixTargetProfile(
            id: "classical_reference",
            nameZh: "古典交响 (Classical Reference)",
            nameEn: "Classical Reference",
            subtitleZh: "自然厅堂基频与弦乐泛音延伸，无人工音染",
            subtitleEn: "Natural hall fundamentals and airy string harmonics without coloration",
            anchors: [
                (31.25, 0.6), (62.5, 0.4), (125, 0.2), (250, 0.0), (500, 0.0),
                (1000, 0.0), (2000, 0.4), (4000, 0.8), (8000, 1.4), (16000, 1.8)
            ],
            descriptionZh: "忠实还原大编制交响与室内乐的自然动态与高音空气延伸。",
            descriptionEn: "Faithfully preserves the natural dynamics and upper-air extension of orchestral and chamber recordings."
        ),
        MixTargetProfile(
            id: "bright_airy",
            nameZh: "通透空气 (Bright & Airy)",
            nameEn: "Bright & Airy",
            subtitleZh: "拉开空间纵深与极高频泛音，声场更通透明亮",
            subtitleEn: "Opens spatial depth and ultra-high harmonics for an airy soundstage",
            anchors: [
                (31.25, -0.4), (62.5, -0.2), (125, -0.4), (250, -1.0), (500, 0.0),
                (1000, 0.5), (2000, 1.4), (4000, 2.0), (8000, 3.0), (16000, 3.6)
            ],
            descriptionZh: "适度收敛低频能量，重点延展 8-16 kHz 空气感与细节解析力。",
            descriptionEn: "Moderates low-end weight and extends 8-16 kHz air for greater detail and openness."
        ),
        MixTargetProfile(
            id: "late_night",
            nameZh: "深夜舒缓 (Late Night)",
            nameEn: "Late Night",
            subtitleZh: "低音量等响度补偿，柔和高频并保持低音丰满",
            subtitleEn: "Low-volume equal-loudness contour with gentle highs and full bass",
            anchors: [
                (31.25, 2.4), (62.5, 2.0), (125, 1.0), (250, 0.2), (500, 0.4),
                (1000, 0.6), (2000, -0.6), (4000, -1.8), (8000, -2.2), (16000, -1.5)
            ],
            descriptionZh: "贴合夜间低声压听音习惯，补足人耳在低音量下衰减的低频与中频暖意。",
            descriptionEn: "Tailored for quiet late-night listening, restoring low-end fullness and midrange warmth lost at low SPL."
        )
    ]

    static func targetProfile(for id: String) -> MixTargetProfile {
        targetProfiles.first(where: { $0.id == id }) ?? targetProfiles[0]
    }

    static func analyzeAudioAndSolve(
        fileURL: URL?,
        liveSpectrum64: [Float],
        settings: MixAssistantSettingsModel,
        opraActive: Bool,
        opraModelName: String
    ) -> MixAssistantAnalysisResult {
        var bandEnergiesDb = [Float](repeating: 0, count: 10)
        var dynamicRangeDb: Float = 10.5
        var hasMeasuredSpectrum = false

        if let url = fileURL, FileManager.default.fileExists(atPath: url.path),
           let fileResult = measureSpectrumFromAudioFile(url: url) {
            bandEnergiesDb = fileResult.bandEnergiesDb
            dynamicRangeDb = fileResult.dynamicRangeDb
            hasMeasuredSpectrum = true
        } else if liveSpectrum64.count >= 16 {
            let maxBin = liveSpectrum64.max() ?? 0
            if maxBin > 0.005 {
                let mapped = map64BinsTo10BandsDb(liveSpectrum64)
                bandEnergiesDb = mapped.bandEnergiesDb
                dynamicRangeDb = mapped.dynamicRangeDb
                hasMeasuredSpectrum = true
            }
        }

        if !hasMeasuredSpectrum {
            bandEnergiesDb = [0.0, 0.3, 0.2, -0.2, 0.0, 0.1, -0.1, -0.3, -0.5, -0.8]
            dynamicRangeDb = 11.0
        }

        // Normalize band energies around mid-band mean (250..2000 Hz)
        let midMean = (bandEnergiesDb[3] + bandEnergiesDb[4] + bandEnergiesDb[5] + bandEnergiesDb[6]) * 0.25
        let relativeBands = bandEnergiesDb.map { $0 - midMean }

        let (detectedGenre, autoTargetId) = classifyGenre(relativeBands: relativeBands, dynamicRangeDb: dynamicRangeDb)
        let effectiveTargetId = (settings.targetId == "auto_genre") ? autoTargetId : settings.targetId
        let profile = targetProfile(for: effectiveTargetId)

        let issueSummary = detectSpectralIssues(relativeBands: relativeBands)

        // Intensity multiplier: 0=Gentle (0.45), 1=Balanced (0.72), 2=Deep (1.0)
        let intensityScale: Float
        switch settings.intensityMode {
        case 0: intensityScale = 0.45
        case 2: intensityScale = 1.0
        default: intensityScale = 0.72
        }
        let amountScale = min(max(settings.amountPct, 0), 100) / 100.0
        let totalScale = intensityScale * amountScale

        // Target curve interpolation across the 10 standard bands
        var solved = [Float](repeating: 0, count: 10)
        for i in 0..<10 {
            let targetOffset = i < profile.anchors.count ? profile.anchors[i].db : 0.0
            // Corrective pull toward target curve (damped to avoid harsh over-correction)
            let correction = (targetOffset - relativeBands[i]) * 0.45 + targetOffset * 0.55
            solved[i] = correction * totalScale
        }

        // De-Masking pass: clean 250 Hz mud, 500 Hz boxiness, 1 kHz nasal, 3.2-4 kHz harshness
        if settings.deMaskEnabled {
            let deMaskScale = intensityScale * amountScale
            if relativeBands[3] > 1.2 { // 250 Hz
                solved[3] -= min(3.5, (relativeBands[3] - 0.8) * 0.65) * deMaskScale
            } else {
                solved[3] -= 0.6 * deMaskScale
            }
            if relativeBands[4] > 1.4 { // 500 Hz
                solved[4] -= min(2.5, (relativeBands[4] - 1.0) * 0.55) * deMaskScale
            }
            if relativeBands[5] > 1.8 { // 1 kHz
                solved[5] -= min(2.2, (relativeBands[5] - 1.4) * 0.55) * deMaskScale
            }
            if relativeBands[7] > 1.8 { // 4 kHz / 3.2 kHz harshness
                solved[7] -= min(3.0, (relativeBands[7] - 1.4) * 0.6) * deMaskScale
            }
        }

        // Bass & Treble sculpt controls
        let bassWeights: [Float] = [1.0, 0.9, 0.65, 0.25, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
        let trebleWeights: [Float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.25, 0.65, 0.9, 1.0]
        for i in 0..<10 {
            solved[i] += settings.bassSculptDb * bassWeights[i]
            solved[i] += settings.trebleSculptDb * trebleWeights[i]
        }

        // Headphone / OPRA acoustic voicing compensation
        let opraComp = computeHeadphoneCompensation(
            settings: settings,
            opraActive: opraActive,
            opraModelName: opraModelName
        )
        for i in 0..<10 {
            solved[i] += opraComp[i]
        }

        // Clamp and round to 0.1 dB
        solved = solved.map { val in
            let clamped = min(max(val, -12.0), 12.0)
            let rounded = (clamped * 10.0).rounded() / 10.0
            return abs(rounded) < 0.05 ? 0.0 : rounded
        }

        let parametric = EqPresetCatalog.syncParametric10FromBands(solved, existing: [])
        let preamp = EqPresetCatalog.recommendedAutoPreamp(bands10: solved, parametric: parametric)

        return MixAssistantAnalysisResult(
            targetId: effectiveTargetId,
            targetName: profile.name,
            detectedGenreName: detectedGenre,
            spectralIssueSummary: issueSummary,
            dynamicRangeDb: (dynamicRangeDb * 10.0).rounded() / 10.0,
            bands10: solved,
            parametricBands: parametric,
            preampDb: preamp,
            bandEnergiesDb: relativeBands.map { ($0 * 10.0).rounded() / 10.0 }
        )
    }

    // MARK: - Audio File FFT Measurement

    private struct MeasuredAudioSpectrum {
        var bandEnergiesDb: [Float]
        var dynamicRangeDb: Float
    }

    private static func measureSpectrumFromAudioFile(url: URL) -> MeasuredAudioSpectrum? {
        guard let audioFile = try? AVAudioFile(forReading: url) else { return nil }
        let format = audioFile.processingFormat
        let sampleRate = Float(format.sampleRate)
        let totalFrames = audioFile.length
        guard sampleRate >= 8000, totalFrames >= 2048 else { return nil }

        let fftSize = 4096
        let halfSize = fftSize / 2
        let log2n = vDSP_Length(log2(Float(fftSize)))
        guard let fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else { return nil }
        defer { vDSP_destroy_fftsetup(fftSetup) }

        var window = [Float](repeating: 0, count: fftSize)
        vDSP_hann_window(&window, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))

        // Sample up to 6 windows evenly distributed across the track
        let windowCount = min(6, max(1, Int(totalFrames / AVAudioFramePosition(fftSize))))
        let usableFrames = max(AVAudioFramePosition(fftSize), totalFrames - AVAudioFramePosition(fftSize))
        var accumMag = [Float](repeating: 0, count: halfSize)
        var measuredWindows = 0
        var rmsValues = [Float]()
        var peakGlobal: Float = 1e-6

        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(fftSize)) else {
            return nil
        }

        var mono = [Float](repeating: 0, count: fftSize)
        var windowed = [Float](repeating: 0, count: fftSize)
        var realPart = [Float](repeating: 0, count: halfSize)
        var imagPart = [Float](repeating: 0, count: halfSize)

        for wIdx in 0..<windowCount {
            let fraction = windowCount == 1 ? 0.25 : (0.1 + 0.8 * Double(wIdx) / Double(windowCount - 1))
            let startFrame = min(usableFrames, AVAudioFramePosition(Double(usableFrames) * fraction))
            audioFile.framePosition = startFrame
            buffer.frameLength = 0
            do {
                try audioFile.read(into: buffer, frameCount: AVAudioFrameCount(fftSize))
            } catch {
                continue
            }
            let count = Int(buffer.frameLength)
            guard count >= 1024, let channelData = buffer.floatChannelData else { continue }
            let channels = Int(format.channelCount)
            guard channels > 0 else { continue }

            for i in 0..<fftSize {
                if i < count {
                    var sum: Float = 0
                    for ch in 0..<channels {
                        sum += channelData[ch][i]
                    }
                    let sample = sum / Float(channels)
                    mono[i] = sample
                    peakGlobal = max(peakGlobal, abs(sample))
                } else {
                    mono[i] = 0
                }
            }

            var rms: Float = 0
            vDSP_rmsqv(mono, 1, &rms, vDSP_Length(count))
            if rms > 1e-5 {
                rmsValues.append(20.0 * log10f(rms))
            }

            vDSP_vmul(mono, 1, window, 1, &windowed, 1, vDSP_Length(fftSize))

            realPart.withUnsafeMutableBufferPointer { rBuf in
                imagPart.withUnsafeMutableBufferPointer { iBuf in
                    var split = DSPSplitComplex(realp: rBuf.baseAddress!, imagp: iBuf.baseAddress!)
                    windowed.withUnsafeBufferPointer { wPtr in
                        wPtr.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: halfSize) { complexPtr in
                            vDSP_ctoz(complexPtr, 2, &split, 1, vDSP_Length(halfSize))
                        }
                    }
                    vDSP_fft_zrip(fftSetup, &split, 1, log2n, FFTDirection(kFFTDirection_Forward))

                    var mags = [Float](repeating: 0, count: halfSize)
                    vDSP_zvmags(&split, 1, &mags, 1, vDSP_Length(halfSize))
                    for bin in 0..<halfSize {
                        accumMag[bin] += mags[bin]
                    }
                }
            }
            measuredWindows += 1
        }

        guard measuredWindows > 0 else { return nil }

        let binHz = sampleRate / Float(fftSize)
        var bandEnergiesDb = [Float](repeating: 0, count: 10)
        let centerFreqs = EqPresetCatalog.standardFrequencies

        for (idx, center) in centerFreqs.enumerated() {
            let lowF = center / 1.4142
            let highF = min(sampleRate * 0.48, center * 1.4142)
            let lowBin = max(1, Int(floor(lowF / binHz)))
            let highBin = min(halfSize - 1, max(lowBin, Int(ceil(highF / binHz))))
            var sumPower: Float = 0
            var bins = 0
            for b in lowBin...highBin {
                sumPower += accumMag[b] / Float(measuredWindows)
                bins += 1
            }
            let avgPower = max(sumPower / Float(max(1, bins)), 1e-12)
            // Compensate natural pink-music roll-off (+3 dB/oct relative to 1 kHz) so balanced music reads ~0 dB flat
            let pinkComp = 3.0 * log2f(max(center, 20.0) / 1000.0)
            bandEnergiesDb[idx] = 10.0 * log10f(avgPower) + pinkComp
        }

        let avgRmsDb = rmsValues.isEmpty ? -16.0 : (rmsValues.reduce(0, +) / Float(rmsValues.count))
        let peakDb = 20.0 * log10f(max(peakGlobal, 1e-5))
        let crestDb = min(max(peakDb - avgRmsDb, 3.0), 26.0)

        return MeasuredAudioSpectrum(bandEnergiesDb: bandEnergiesDb, dynamicRangeDb: crestDb)
    }

    private static func map64BinsTo10BandsDb(_ bins64: [Float]) -> MeasuredAudioSpectrum {
        let count = bins64.count
        var bands = [Float](repeating: 0, count: 10)
        // Map 64 log-spaced bins (20 Hz .. 20 kHz) to 10 octave bands
        let minLog = log10(Float(20.0))
        let maxLog = log10(Float(20000.0))

        for (idx, center) in EqPresetCatalog.standardFrequencies.enumerated() {
            let lowF = max(20.0, center / 1.4142)
            let highF = min(20000.0, center * 1.4142)
            let b0 = max(0, min(count - 1, Int(((log10(lowF) - minLog) / (maxLog - minLog)) * Float(count - 1))))
            let b1 = max(b0, min(count - 1, Int(((log10(highF) - minLog) / (maxLog - minLog)) * Float(count - 1))))
            var acc: Float = 0
            for b in b0...b1 {
                acc += max(bins64[b], 0.0005)
            }
            let avg = acc / Float(b1 - b0 + 1)
            let pinkComp = 2.0 * log2f(center / 1000.0)
            bands[idx] = 20.0 * log10f(avg) + pinkComp
        }

        let mean = bands.reduce(0, +) / Float(bands.count)
        let variance = bands.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(bands.count)
        let dr = min(max(7.5 + sqrtf(variance) * 0.85, 5.0), 20.0)
        return MeasuredAudioSpectrum(bandEnergiesDb: bands, dynamicRangeDb: dr)
    }

    private static func classifyGenre(
        relativeBands: [Float],
        dynamicRangeDb: Float
    ) -> (genreName: String, recommendedTargetId: String) {
        let bassAvg = (relativeBands[0] + relativeBands[1] + relativeBands[2]) / 3.0
        let lowMid = relativeBands[3]
        let midVocal = (relativeBands[4] + relativeBands[5] + relativeBands[6]) / 3.0
        let trebleAvg = (relativeBands[7] + relativeBands[8] + relativeBands[9]) / 3.0

        if dynamicRangeDb >= 14.5 && bassAvg < 2.0 {
            return (Loc.t("古典 / 原声交响", "Classical / Acoustic"), "classical_reference")
        }
        if bassAvg > 3.2 && trebleAvg > 0.5 && dynamicRangeDb < 10.0 {
            return (Loc.t("电子舞曲 / EDM", "Electronic / EDM"), "bass_punch")
        }
        if trebleAvg > 1.8 && relativeBands[6] > 0.8 {
            return (Loc.t("ACG / 日系燃曲", "ACG / J-Pop"), "acg_vibrant")
        }
        if bassAvg > 1.8 && relativeBands[7] > 1.2 && dynamicRangeDb < 11.5 {
            return (Loc.t("摇滚 / 金属 Rock", "Rock / Metal"), "rock_energy")
        }
        if midVocal > 0.6 && lowMid < 0.8 {
            return (Loc.t("流行人声 / Vocal Pop", "Vocal Pop"), "warm_vocals")
        }
        if bassAvg > 1.2 && midVocal >= -0.5 {
            return (Loc.t("现代流行 Modern Pop", "Modern Pop"), "modern_pop")
        }
        return (Loc.t("标准均衡录音", "Balanced Studio Mix"), "balanced_master")
    }

    private static func detectSpectralIssues(relativeBands: [Float]) -> String {
        var issues = [String]()
        let midRef = (relativeBands[4] + relativeBands[5]) * 0.5

        if relativeBands[0] > midRef + 4.5 || relativeBands[1] > midRef + 4.5 {
            issues.append(Loc.t("低频轰鸣过量", "Excessive sub-bass boom"))
        }
        if relativeBands[3] - midRef > 2.8 {
            issues.append(Loc.t("250 Hz 浑浊堆积", "250 Hz low-mid mud"))
        }
        if relativeBands[5] - ((relativeBands[4] + relativeBands[6]) * 0.5) > 2.5 {
            issues.append(Loc.t("1 kHz 鼻音突出", "1 kHz nasal peak"))
        }
        if relativeBands[7] - relativeBands[5] > 2.8 || relativeBands[6] - relativeBands[5] > 3.0 {
            issues.append(Loc.t("3.2 kHz 齿音尖刺", "3.2 kHz sibilance spike"))
        }
        if (relativeBands[8] + relativeBands[9]) * 0.5 - relativeBands[5] < -5.5 {
            issues.append(Loc.t("高频延伸不足", "Rolled-off high extension"))
        }

        return issues.isEmpty
            ? Loc.t("频谱分布均衡，无明显掩蔽", "Balanced spectrum, no obvious masking")
            : issues.joined(separator: " · ")
    }

    private static func computeHeadphoneCompensation(
        settings: MixAssistantSettingsModel,
        opraActive: Bool,
        opraModelName: String
    ) -> [Float] {
        var comp = [Float](repeating: 0, count: 10)
        var strength = min(max(settings.opraFitStrengthPct, 0), 100) / 100.0
        if opraActive && settings.linkOpraEnabled {
            // OPRA already applies primary ear-curve EQ; keep secondary voicing subtle
            strength *= 0.45
        }

        // 1. Wearing style: 0=Auto, 1=OverEar, 2=OnEar, 3=IEM, 4=TWS, 5=Earbud
        let wearCurve: [Float]
        switch settings.wearingStyle {
        case 1: // Over-Ear: slight sub-bass seal support & 6 kHz peak taming
            wearCurve = [1.0, 0.6, 0.0, -0.3, 0.0, 0.2, 0.4, -0.5, -0.4, 0.5]
        case 2: // On-Ear: compensate low-end leak and 1-2 kHz clamp boost
            wearCurve = [2.2, 1.5, 0.5, -0.4, -0.5, -0.6, 0.4, 0.8, 0.6, 0.8]
        case 3: // IEM: tame 4-8 kHz ear-canal resonance, open air above 10 kHz
            wearCurve = [0.6, 0.3, 0.0, -0.4, 0.2, 0.4, 0.5, -1.2, -1.0, 1.2]
        case 4: // TWS: clean upper-bass bloat & boost crispness
            wearCurve = [1.2, 0.4, -0.6, -1.0, 0.2, 0.5, 0.8, 0.6, 0.8, 1.0]
        case 5: // Earbud: strong sub-bass roll-off compensation
            wearCurve = [3.5, 2.4, 1.0, -0.4, 0.0, 0.0, 0.4, 0.6, 0.4, 0.5]
        default:
            wearCurve = [Float](repeating: 0, count: 10)
        }

        // 2. Driver type: 0=Auto, 1=DD, 2=Planar, 3=BA, 4=Hybrid, 5=EST
        let driverCurve: [Float]
        switch settings.driverType {
        case 1: // DD: tighten mid-bass bloom, add air
            driverCurve = [0.4, 0.0, -0.5, -0.6, 0.0, 0.2, 0.4, 0.5, 0.7, 0.8]
        case 2: // Planar: fill 1-2 kHz dip and mild sub-bass warmth
            driverCurve = [0.8, 0.5, 0.2, 0.0, 0.2, 0.8, 1.2, -0.4, -0.3, 0.3]
        case 3: // BA: boost sub-bass body & smooth metallic 4-8 kHz
            driverCurve = [1.6, 1.0, 0.4, 0.0, 0.2, 0.0, -0.3, -1.2, -0.8, 0.4]
        case 4: // Hybrid: smooth crossover zone around 500-2k & 6k
            driverCurve = [0.3, 0.0, -0.4, -0.4, 0.4, 0.5, 0.3, -0.8, -0.4, 0.4]
        case 5: // EST: tame ultra-high sparkle if overly bright, balance sub-bass
            driverCurve = [0.8, 0.5, 0.0, -0.2, 0.2, 0.3, 0.2, -0.3, -0.9, -1.2]
        default:
            driverCurve = [Float](repeating: 0, count: 10)
        }

        // 3. Tuning style: 0=Auto, 1=Harman, 2=Warm, 3=Bright, 4=VShaped, 5=BassHeavy, 6=MidCentric
        let tuningCurve: [Float]
        switch settings.tuningStyle {
        case 1: // Harman
            tuningCurve = [1.2, 0.8, 0.0, -0.6, 0.0, 0.4, 1.2, 0.8, 0.4, 0.2]
        case 2: // Warm
            tuningCurve = [0.8, 1.0, 0.8, 0.2, 0.4, 0.2, -0.4, -0.8, -1.0, -0.6]
        case 3: // Bright
            tuningCurve = [-0.4, -0.2, 0.0, -0.4, 0.0, 0.4, 1.0, 1.4, 1.8, 2.0]
        case 4: // V-Shaped
            tuningCurve = [1.8, 1.4, 0.6, -0.6, -0.8, -0.4, 0.8, 1.4, 1.6, 1.4]
        case 5: // Bass Heavy
            tuningCurve = [2.6, 2.2, 1.0, -0.5, -0.4, 0.0, 0.4, 0.4, 0.2, 0.2]
        case 6: // Mid Centric
            tuningCurve = [-0.6, -0.4, 0.0, 0.4, 0.8, 1.2, 1.0, 0.0, -0.5, -0.4]
        default:
            tuningCurve = [Float](repeating: 0, count: 10)
        }

        for i in 0..<10 {
            comp[i] = (wearCurve[i] + driverCurve[i] + tuningCurve[i]) * strength
        }

        // Gentle inference boost if wearingStyle == Auto and OPRA model name hints IEM/HD/Planar
        if settings.wearingStyle == 0 && opraActive && !opraModelName.isEmpty {
            let lower = opraModelName.lowercased()
            if lower.contains("ie") || lower.contains("iem") || lower.contains("blessing") || lower.contains("aria") {
                comp[7] -= 0.4 * strength
                comp[9] += 0.4 * strength
            }
        }
        return comp
    }
}

// MARK: - 3. Pure-Tone Hearing Test Analyzer

struct HearingAnalysisResult: Equatable {
    var leftPtaDb: Double
    var rightPtaDb: Double
    var goldenEarScore: Int
    var gradeLabel: String
    var summaryText: String
    var recommendedBands10: [Float]
    var recommendedPreampDb: Float
}

enum HearingTestAnalyzer {
    static let testFrequenciesHz: [Double] = [125, 250, 500, 1000, 2000, 4000, 8000, 12000, 16000]

    /// Converts threshold in dB HL (-10...90) to safe linear playback amplitude (capped to protect hearing).
    static func dbHlToSafeLinearGain(_ dbHl: Double, frequencyHz: Double) -> Float {
        let clampedHl = min(max(dbHl, -10.0), 90.0)
        // ISO-389 / RETSPL approximate offset so 15 dB HL sounds comfortably audible at moderate macOS volume
        let freqOffsetDb: Double
        switch frequencyHz {
        case ..<200: freqOffsetDb = 12.0
        case ..<400: freqOffsetDb = 6.0
        case ..<1500: freqOffsetDb = 0.0
        case ..<6000: freqOffsetDb = -2.0
        case ..<10000: freqOffsetDb = 3.0
        case ..<14000: freqOffsetDb = 8.0
        default: freqOffsetDb = 14.0
        }
        // Map 0 dB HL -> ~ -54 dBFS, 90 dB HL -> ~ -12 dBFS (never exceeding 0.25 linear)
        let dbFs = -54.0 + clampedHl * 0.46 + freqOffsetDb * 0.35
        let linear = pow(10.0, min(dbFs, -12.0) / 20.0)
        return Float(min(max(linear, 0.0005), 0.25))
    }

    static func analyzeAudiogram(leftDbHl: [Double], rightDbHl: [Double]) -> HearingAnalysisResult {
        let left = normalizeThresholds(leftDbHl)
        let right = normalizeThresholds(rightDbHl)

        // Pure Tone Average across 500, 1000, 2000, 4000 Hz (indices 2, 3, 4, 5)
        let leftPta = (left[2] + left[3] + left[4] + left[5]) / 4.0
        let rightPta = (right[2] + right[3] + right[4] + right[5]) / 4.0
        let avgPta = (leftPta + rightPta) * 0.5

        // High-frequency extension (8k, 12k, 16k)
        let hfAvg = ((left[6] + left[7] + left[8]) + (right[6] + right[7] + right[8])) / 6.0
        let asymmetry = abs(leftPta - rightPta)

        // Score 10..100
        let ptaPenalty = max(0.0, avgPta - 8.0) * 1.15
        let hfPenalty = max(0.0, hfAvg - 18.0) * 0.55
        let asymPenalty = max(0.0, asymmetry - 5.0) * 0.65
        let rawScore = 100.0 - ptaPenalty - hfPenalty - asymPenalty
        let goldenScore = min(max(Int(rawScore.rounded()), 10), 100)

        let gradeLabel: String
        if goldenScore >= 88 && avgPta <= 15.0 {
            gradeLabel = Loc.t("黄金听感 · 极佳", "Golden Ear · Excellent")
        } else if avgPta <= 25.0 && hfAvg <= 35.0 {
            gradeLabel = Loc.t("正常听力 · 均衡", "Normal Hearing · Balanced")
        } else if avgPta <= 25.0 && hfAvg > 35.0 {
            gradeLabel = Loc.t("高频轻微衰减", "Mild High-Frequency Roll-off")
        } else if avgPta <= 40.0 {
            gradeLabel = Loc.t("轻度听力衰减", "Mild Hearing Loss")
        } else {
            gradeLabel = Loc.t("中度及以上衰减", "Moderate+ Hearing Loss")
        }

        // Map 9 audiometry thresholds -> 10 EQ bands [31.25, 62.5, 125, 250, 500, 1k, 2k, 4k, 8k, 16k]
        let combined = zip(left, right).map { ($0 + $1) * 0.5 }
        let mappedThresholds: [Double] = [
            combined[0],                         // 31.25 Hz <- 125 Hz
            combined[0],                         // 62.5 Hz  <- 125 Hz
            combined[0],                         // 125 Hz
            combined[1],                         // 250 Hz
            combined[2],                         // 500 Hz
            combined[3],                         // 1000 Hz
            combined[4],                         // 2000 Hz
            combined[5],                         // 4000 Hz
            combined[6],                         // 8000 Hz
            (combined[7] + combined[8]) * 0.5    // 16000 Hz <- 12k/16k average
        ]

        let rawBands10: [Float] = mappedThresholds.enumerated().map { idx, thresh in
            let excess = max(0.0, thresh - 20.0)
            // Gentle half-gain / 0.35x compensation, slightly softer at extreme 31/16k ends
            let weight: Double = (idx == 0 || idx == 9) ? 0.28 : 0.36
            let gain = Float(min(8.0, excess * weight))
            return (gain * 10.0).rounded() / 10.0
        }

        let maxBoost = rawBands10.max() ?? 0.0
        let safePreamp = -min(9.0, (maxBoost * 10.0).rounded() / 10.0)
        let normalizedPreamp = abs(safePreamp) < 0.05 ? 0.0 : safePreamp

        let asymNote = asymmetry >= 8.0
            ? Loc.t(
                String(format: "左右耳差异 %.1f dB HL，建议微调声道平衡。", asymmetry),
                String(format: "L/R asymmetry %.1f dB HL; consider slight channel balance trim.", asymmetry)
            )
            : Loc.t("左右耳听力对称性良好。", "Good L/R hearing symmetry.")
        let summary = Loc.t(
            String(
                format: "左耳 PTA %.1f dB HL · 右耳 PTA %.1f dB HL · 极高频均值 %.1f dB HL。%@ 已生成安全线性听感补偿曲线（上限 +8.0 dB）。",
                leftPta, rightPta, hfAvg, asymNote
            ),
            String(
                format: "Left PTA %.1f dB HL · Right PTA %.1f dB HL · Ultra-HF Avg %.1f dB HL. %@ Safe linear compensation curve generated (max +8.0 dB).",
                leftPta, rightPta, hfAvg, asymNote
            )
        )

        return HearingAnalysisResult(
            leftPtaDb: (leftPta * 10.0).rounded() / 10.0,
            rightPtaDb: (rightPta * 10.0).rounded() / 10.0,
            goldenEarScore: goldenScore,
            gradeLabel: gradeLabel,
            summaryText: summary,
            recommendedBands10: rawBands10,
            recommendedPreampDb: normalizedPreamp
        )
    }

    private static func normalizeThresholds(_ input: [Double]) -> [Double] {
        var out = [Double](repeating: 15.0, count: 9)
        for i in 0..<min(9, input.count) {
            out[i] = min(max(input[i], -10.0), 90.0)
        }
        return out
    }
}

// MARK: - 4. Neoverb Preset Catalog & Assistant

struct NeoverbCatalogPreset: Identifiable, Equatable {
    let id: String
    let nameZh: String
    let nameEn: String
    let category: String
    let model: FurinaNeoverbModel

    var name: String { Loc.t(nameZh, nameEn) }
}

enum NeoverbPresetCatalog {
    static var presets: [NeoverbCatalogPreset] { buildPresets() }

    private static func makePreset(
        id: String,
        nameZh: String,
        nameEn: String? = nil,
        category: String,
        configure: (inout FurinaNeoverbModel) -> Void
    ) -> NeoverbCatalogPreset {
        let en = nameEn ?? nameZh
        var m = FurinaNeoverbModel()
        m.enabled = true
        m.presetName = Loc.t(nameZh, en)
        configure(&m)
        return NeoverbCatalogPreset(id: id, nameZh: nameZh, nameEn: en, category: category, model: m)
    }

    private static func buildPresets() -> [NeoverbCatalogPreset] {
        [
            makePreset(id: "default_balance", nameZh: "Neoverb 默认平衡", nameEn: "Neoverb Default Balance", category: "Balanced") { _ in },

            makePreset(id: "add_texture", nameZh: "Add Texture", category: "Creative") { m in
                m.blendX = 0.28; m.blendY = 0.62
                m.reflectionsSpace = 38; m.reflectionsTimeMs = 42; m.reflectionsSize = 8; m.reflectionsDiffusion = 90; m.reflectionsAngle = 55; m.reflectionsLowpassHz = 6200
                m.plateSpace = 1.4; m.plateType = 2; m.plateSize = 10; m.plateDiffusion = 65; m.plateDampingHz = 5400
                m.hallSpace = 1.9; m.hallSize = 14; m.hallDiffusion = 55
                m.modMode = 1; m.modRateHz = 0.85; m.modDepthPct = 42
                m.preDelayMs = 14; m.smoothPct = 68; m.dryWetPct = 28
            },

            makePreset(id: "dark_spacious", nameZh: "Dark and Spacious", category: "Hall") { m in
                m.blendX = 0.68; m.blendY = 0.25
                m.reflectionsLowpassHz = 2800
                m.plateSpace = 1.8; m.plateDampingHz = 2600
                m.hallSpace = 3.8; m.hallType = 0; m.hallSize = 24; m.hallDiffusion = 55; m.hallDampingHz = 2900; m.hallHiLoBalance = 0.3
                m.modRateHz = 0.35; m.modDepthPct = 30
                m.preDelayMs = 34; m.smoothPct = 88; m.dryWetPct = 34
                m.reverbEqBands = [
                    ParametricEqBandModel(filterType: 1, freqHz: 180, gainDb: 1.5, q: 0.8),
                    ParametricEqBandModel(filterType: 0, freqHz: 2200, gainDb: -2.0, q: 0.8),
                    ParametricEqBandModel(filterType: 2, freqHz: 6500, gainDb: -4.5, q: 0.8)
                ]
            },

            makePreset(id: "fresh_air", nameZh: "Fresh Air", category: "Airy") { m in
                m.blendX = 0.42; m.blendY = 0.55
                m.reflectionsSpace = 26; m.reflectionsLowpassHz = 9500
                m.plateSpace = 1.25; m.plateDampingHz = 8400; m.plateHiLoBalance = 0.68
                m.hallSpace = 2.0; m.hallDampingHz = 9200; m.hallHiLoBalance = 0.65
                m.preDelayMs = 24; m.smoothPct = 76; m.dryWetPct = 24
                m.reverbEqBands = [
                    ParametricEqBandModel(filterType: 1, freqHz: 200, gainDb: -3.5, q: 0.8),
                    ParametricEqBandModel(filterType: 0, freqHz: 2400, gainDb: 0.8, q: 0.9),
                    ParametricEqBandModel(filterType: 2, freqHz: 7500, gainDb: 3.2, q: 0.8)
                ]
            },

            makePreset(id: "clear_vocal_plate", nameZh: "清澈人声 Plate", nameEn: "Clear Vocal Plate", category: "Vocal") { m in
                m.blendX = 0.22; m.blendY = 0.38
                m.reflectionsSpace = 24; m.reflectionsTimeMs = 24; m.reflectionsLowpassHz = 5600
                m.plateSpace = 1.45; m.plateType = 0; m.plateSize = 9; m.plateDiffusion = 58; m.plateAttackPct = 18; m.plateDampingHz = 6200; m.plateHiLoBalance = 0.55
                m.hallSpace = 1.8
                m.preDelayMs = 32; m.smoothPct = 82; m.dryWetPct = 22
                m.preEqBands = [
                    ParametricEqBandModel(filterType: 1, freqHz: 140, gainDb: -4.0, q: 0.8),
                    ParametricEqBandModel(filterType: 0, freqHz: 1800, gainDb: 0.5, q: 0.8),
                    ParametricEqBandModel(filterType: 2, freqHz: 6000, gainDb: -1.5, q: 0.8)
                ]
            },

            makePreset(id: "lead_vocal_sheen", nameZh: "Lead Vocal Sheen", category: "Vocal") { m in
                m.blendX = 0.30; m.blendY = 0.42
                m.plateSpace = 1.65; m.plateType = 0; m.plateSize = 11; m.plateDiffusion = 62; m.plateDampingHz = 7800; m.plateHiLoBalance = 0.62
                m.hallSpace = 2.2; m.hallDampingHz = 6800
                m.modRateHz = 0.6; m.modDepthPct = 28
                m.preDelayMs = 38; m.smoothPct = 85; m.dryWetPct = 26
            },

            makePreset(id: "warm_ballad_chamber", nameZh: "Warm Ballad Chamber", category: "Chamber") { m in
                m.blendX = 0.56; m.blendY = 0.40
                m.plateSpace = 1.5; m.plateType = 2; m.plateSize = 12; m.plateDampingHz = 4200
                m.hallSpace = 2.4; m.hallType = 1; m.hallSize = 16; m.hallDampingHz = 4400
                m.preDelayMs = 26; m.smoothPct = 86; m.dryWetPct = 30
            },

            makePreset(id: "warm_studio_room", nameZh: "温润录音室 Room", nameEn: "Warm Studio Room", category: "Room") { m in
                m.blendX = 0.35; m.blendY = 0.72
                m.reflectionsSpace = 28; m.reflectionsTimeMs = 26; m.reflectionsSize = 7; m.reflectionsDiffusion = 88; m.reflectionsLowpassHz = 4800
                m.plateSpace = 0.75; m.plateType = 1; m.plateSize = 6; m.plateDiffusion = 55; m.plateDampingHz = 4600
                m.hallSpace = 1.1; m.hallSize = 8
                m.preDelayMs = 10; m.smoothPct = 74; m.dryWetPct = 22
            },

            makePreset(id: "golden_concert_hall", nameZh: "金色音乐厅 Hall", nameEn: "Golden Concert Hall", category: "Hall") { m in
                m.blendX = 0.78; m.blendY = 0.30
                m.reflectionsSpace = 44; m.reflectionsTimeMs = 46; m.reflectionsSize = 14; m.reflectionsLowpassHz = 5200
                m.plateSpace = 1.6; m.plateType = 2
                m.hallSpace = 3.2; m.hallType = 0; m.hallSize = 26; m.hallDiffusion = 48; m.hallAttackPct = 52; m.hallDampingHz = 5400
                m.preDelayMs = 36; m.smoothPct = 90; m.dryWetPct = 32
            },

            makePreset(id: "fontaine_palace_dome", nameZh: "枫丹水殿穹顶", nameEn: "Fontaine Palace Dome", category: "Signature") { m in
                m.blendX = 0.74; m.blendY = 0.24
                m.reflectionsSpace = 48; m.reflectionsTimeMs = 52; m.reflectionsSize = 18; m.reflectionsDiffusion = 92; m.reflectionsLowpassHz = 7400
                m.plateSpace = 2.1; m.plateType = 0; m.plateSize = 15; m.plateDampingHz = 7600
                m.hallSpace = 4.4; m.hallType = 0; m.hallSize = 34; m.hallDiffusion = 65; m.hallDampingHz = 7200; m.hallHiLoBalance = 0.58
                m.modMode = 0; m.modRateHz = 0.42; m.modDepthPct = 34
                m.preDelayMs = 42; m.smoothPct = 92; m.dryWetPct = 36
                m.reverbEqBands = [
                    ParametricEqBandModel(filterType: 1, freqHz: 160, gainDb: -2.0, q: 0.8),
                    ParametricEqBandModel(filterType: 0, freqHz: 2400, gainDb: 1.2, q: 0.9),
                    ParametricEqBandModel(filterType: 2, freqHz: 8500, gainDb: 2.5, q: 0.8)
                ]
            },

            makePreset(id: "nearfield_desktop", nameZh: "近场桌面自然声场", nameEn: "Nearfield Desktop", category: "Room") { m in
                m.blendX = 0.40; m.blendY = 0.78
                m.reflectionsSpace = 18; m.reflectionsTimeMs = 16; m.reflectionsSize = 4; m.reflectionsAngle = 32; m.reflectionsLowpassHz = 5800
                m.plateSpace = 0.55; m.plateType = 1; m.plateSize = 4; m.plateDampingHz = 5600
                m.hallSpace = 0.85; m.hallSize = 6
                m.preDelayMs = 6; m.smoothPct = 70; m.dryWetPct = 18
            },

            makePreset(id: "vintage_wood_chamber", nameZh: "复古木质室内乐 Chamber", nameEn: "Vintage Wood Chamber", category: "Chamber") { m in
                m.blendX = 0.54; m.blendY = 0.48
                m.reflectionsLowpassHz = 3800
                m.plateSpace = 1.15; m.plateType = 2; m.plateSize = 8; m.plateDampingHz = 3600; m.plateHiLoBalance = 0.35
                m.hallSpace = 1.85; m.hallType = 1; m.hallSize = 13; m.hallDampingHz = 3800; m.hallHiLoBalance = 0.35
                m.preDelayMs = 18; m.smoothPct = 84; m.dryWetPct = 26
            },

            makePreset(id: "orchestral_score_stage", nameZh: "Orchestral Score Stage", category: "Hall") { m in
                m.blendX = 0.82; m.blendY = 0.28
                m.reflectionsSpace = 42; m.reflectionsTimeMs = 40; m.reflectionsSize = 16; m.reflectionsLowpassHz = 6000
                m.hallSpace = 3.5; m.hallType = 0; m.hallSize = 30; m.hallDiffusion = 52; m.hallAttackPct = 55; m.hallDampingHz = 5600
                m.preDelayMs = 30; m.smoothPct = 90; m.dryWetPct = 34
            },

            makePreset(id: "acoustic_fingerpick_air", nameZh: "Acoustic Fingerpick Air", category: "Acoustic") { m in
                m.blendX = 0.44; m.blendY = 0.52
                m.reflectionsSpace = 28; m.reflectionsLowpassHz = 7800
                m.plateSpace = 1.2; m.plateType = 1; m.plateSize = 8; m.plateDampingHz = 7200
                m.hallSpace = 1.7; m.hallDampingHz = 7400
                m.preDelayMs = 18; m.smoothPct = 78; m.dryWetPct = 22
            },

            makePreset(id: "shimmer_clean_amp", nameZh: "Shimmer Clean Amp", category: "Guitar") { m in
                m.blendX = 0.62; m.blendY = 0.26
                m.plateSpace = 2.4; m.plateType = 0; m.plateSize = 14; m.plateDampingHz = 8800; m.plateHiLoBalance = 0.65
                m.hallSpace = 4.2; m.hallSize = 24; m.hallDampingHz = 8600
                m.modMode = 0; m.modRateHz = 0.72; m.modDepthPct = 48
                m.preDelayMs = 28; m.smoothPct = 86; m.dryWetPct = 36
            },

            makePreset(id: "tight_studio_kit", nameZh: "Tight Studio Kit", category: "Drums") { m in
                m.blendX = 0.32; m.blendY = 0.80
                m.reflectionsSpace = 22; m.reflectionsTimeMs = 18; m.reflectionsSize = 5; m.reflectionsDiffusion = 95
                m.plateSpace = 0.65; m.plateType = 1; m.plateSize = 5; m.plateDampingHz = 5200
                m.hallSpace = 0.9; m.hallSize = 6
                m.preDelayMs = 8; m.smoothPct = 60; m.dryWetPct = 20
            },

            makePreset(id: "80s_gated_snare_plate", nameZh: "80s Gated Snare Plate", category: "Drums") { m in
                m.blendX = 0.16; m.blendY = 0.42
                m.plateSpace = 1.05; m.plateType = 0; m.plateSize = 12; m.plateDiffusion = 82; m.plateAttackPct = 5; m.plateDampingHz = 8200
                m.modRateHz = 0.9; m.modDepthPct = 20
                m.preDelayMs = 14; m.smoothPct = 45; m.dryWetPct = 32
            },

            makePreset(id: "ambient_pad_cloud", nameZh: "氛围云海 Ambient Pad", nameEn: "Ambient Pad Cloud", category: "Ambient") { m in
                m.blendX = 0.70; m.blendY = 0.16
                m.reflectionsSpace = 55; m.reflectionsTimeMs = 60; m.reflectionsSize = 20
                m.plateSpace = 3.4; m.plateSize = 18; m.plateDiffusion = 88; m.plateDampingHz = 6400
                m.hallSpace = 6.8; m.hallSize = 42; m.hallDiffusion = 80; m.hallAttackPct = 65; m.hallDampingHz = 6200
                m.modMode = 0; m.modRateHz = 0.38; m.modDepthPct = 46
                m.preDelayMs = 45; m.smoothPct = 95; m.dryWetPct = 48
            },

            makePreset(id: "ethereal_space", nameZh: "Ethereal Space", category: "Ambient") { m in
                m.blendX = 0.78; m.blendY = 0.14
                m.reflectionsSpace = 60; m.reflectionsTimeMs = 64; m.reflectionsSize = 22; m.reflectionsLowpassHz = 8800
                m.plateSpace = 3.8; m.plateType = 0; m.plateSize = 20; m.plateDiffusion = 90; m.plateDampingHz = 8400
                m.hallSpace = 7.5; m.hallType = 0; m.hallSize = 48; m.hallDiffusion = 84; m.hallDampingHz = 8200; m.hallHiLoBalance = 0.62
                m.modMode = 1; m.modRateHz = 0.52; m.modDepthPct = 52
                m.preDelayMs = 52; m.smoothPct = 96; m.dryWetPct = 52
            }
        ]
    }

    static func applyAssistantWizard(
        style: String,
        size: String,
        dryWetPct: Float,
        base: FurinaNeoverbModel = FurinaNeoverbModel()
    ) -> FurinaNeoverbModel {
        var m = base
        m.enabled = true
        m.dryWetPct = min(max(dryWetPct, 0), 100)

        let sizeScale: Float
        switch size.lowercased() {
        case "xs", "tiny", "极小": sizeScale = 0.55
        case "s", "small", "小": sizeScale = 0.78
        case "l", "large", "大": sizeScale = 1.35
        case "xl", "massive", "超大", "宏大": sizeScale = 1.75
        default: sizeScale = 1.0 // M / Medium
        }

        let normStyle = style.lowercased()
        if normStyle.contains("dark") || normStyle.contains("暗") || normStyle.contains("warm") || normStyle.contains("温") {
            m.blendX = 0.58; m.blendY = 0.35
            m.reflectionsLowpassHz = 3400
            m.plateDampingHz = 3200; m.hallDampingHz = 3500
            m.plateHiLoBalance = 0.32; m.hallHiLoBalance = 0.34
            m.presetName = Loc.t("Assistant · 温润暗色调", "Assistant · Warm & Dark")
        } else if normStyle.contains("bright") || normStyle.contains("air") || normStyle.contains("明") || normStyle.contains("通透") {
            m.blendX = 0.42; m.blendY = 0.48
            m.reflectionsLowpassHz = 9200
            m.plateDampingHz = 8200; m.hallDampingHz = 8600
            m.plateHiLoBalance = 0.64; m.hallHiLoBalance = 0.62
            m.presetName = Loc.t("Assistant · 通透明亮", "Assistant · Bright & Airy")
        } else if normStyle.contains("ambient") || normStyle.contains("氛围") || normStyle.contains("云") {
            m.blendX = 0.72; m.blendY = 0.18
            m.modDepthPct = 44; m.smoothPct = 92
            m.plateDiffusion = 82; m.hallDiffusion = 78
            m.presetName = Loc.t("Assistant · 氛围空间", "Assistant · Ambient Space")
        } else if normStyle.contains("plate") || normStyle.contains("人声") {
            m.blendX = 0.25; m.blendY = 0.42
            m.plateType = 0; m.plateDiffusion = 58
            m.presetName = Loc.t("Assistant · 清澈 Plate", "Assistant · Clear Plate")
        } else if normStyle.contains("room") || normStyle.contains("近场") {
            m.blendX = 0.36; m.blendY = 0.74
            m.plateType = 1; m.reflectionsDiffusion = 92
            m.presetName = Loc.t("Assistant · 自然 Room", "Assistant · Natural Room")
        } else {
            m.blendX = 0.50; m.blendY = 0.45
            m.plateDampingHz = 5200; m.hallDampingHz = 5600
            m.presetName = Loc.t("Assistant · 均衡标准", "Assistant · Balanced")
        }

        m.reflectionsSpace = min(max(30.0 * sizeScale, 10), 90)
        m.reflectionsTimeMs = min(max(28.0 * sizeScale, 8), 85)
        m.reflectionsSize = min(max(6.0 * sizeScale, 2), 25)
        m.plateSpace = min(max(1.25 * sizeScale, 0.35), 5.5)
        m.plateSize = min(max(8.0 * sizeScale, 2), 24)
        m.hallSpace = min(max(2.35 * sizeScale, 0.6), 9.0)
        m.hallSize = min(max(13.0 * sizeScale, 4), 50)
        m.preDelayMs = min(max(18.0 * sizeScale, 0), 80)

        return m
    }

    static func runAutoCut(spectrum64: [Float], current: FurinaNeoverbModel) -> FurinaNeoverbModel {
        var m = current
        m.preEqEnabled = true
        m.autoCutEnabled = true

        var lowEnergy: Float = 0
        var highEnergy: Float = 0
        if spectrum64.count >= 48 {
            lowEnergy = spectrum64[0..<12].reduce(0, +) / 12.0
            highEnergy = spectrum64[36..<min(64, spectrum64.count)].reduce(0, +) / Float(min(64, spectrum64.count) - 36)
        }

        let lowCutDb: Float = lowEnergy > 0.35 ? -6.5 : -3.5
        let midCutDb: Float = lowEnergy > 0.4 ? -2.0 : -0.8
        let highCutDb: Float = highEnergy > 0.30 ? -3.8 : -1.5

        m.preEqBands = [
            ParametricEqBandModel(filterType: 1, freqHz: 145, gainDb: lowCutDb, q: 0.75),
            ParametricEqBandModel(filterType: 0, freqHz: 340, gainDb: midCutDb, q: 1.1),
            ParametricEqBandModel(filterType: 2, freqHz: 6800, gainDb: highCutDb, q: 0.75)
        ]
        return m
    }

    static func runUnmask(spectrum64: [Float], current: FurinaNeoverbModel) -> FurinaNeoverbModel {
        var m = current
        m.reverbEqEnabled = true
        m.unmaskEnabled = true

        let strength = min(max(m.unmaskAmountPct, 0), 100) / 100.0
        var mudEnergy: Float = 0.25
        var vocalEnergy: Float = 0.25
        if spectrum64.count >= 48 {
            mudEnergy = spectrum64[10..<20].reduce(0, +) / 10.0
            vocalEnergy = spectrum64[24..<40].reduce(0, +) / 16.0
        }

        let lowCarve = -min(7.5, (2.2 + mudEnergy * 5.0) * (0.5 + 0.7 * strength))
        let midCarve = -min(6.0, (1.4 + vocalEnergy * 4.5) * (0.5 + 0.7 * strength))
        let highTrim = -min(3.5, 1.5 * (0.4 + 0.6 * strength))

        m.reverbEqBands = [
            ParametricEqBandModel(filterType: 1, freqHz: 220, gainDb: (lowCarve * 10).rounded() / 10, q: 0.8),
            ParametricEqBandModel(filterType: 0, freqHz: 2100, gainDb: (midCarve * 10).rounded() / 10, q: 1.1),
            ParametricEqBandModel(filterType: 2, freqHz: 8000, gainDb: (highTrim * 10).rounded() / 10, q: 0.8)
        ]
        return m
    }

    static func tryParseIzotopePresetJson(data: Data) -> FurinaNeoverbModel? {
        guard let rootObj = try? JSONSerialization.jsonObject(with: data, options: []),
              let rootDict = rootObj as? [String: Any] else {
            return nil
        }

        // Flatten top-level + common nested containers ("parameters", "state", "preset", "neoverb")
        var flat: [String: Any] = [:]
        func collect(_ dict: [String: Any]) {
            for (k, v) in dict {
                let normKey = k.lowercased().replacingOccurrences(of: " ", with: "_")
                if let sub = v as? [String: Any] {
                    collect(sub)
                } else {
                    flat[normKey] = v
                }
            }
        }
        collect(rootDict)

        guard !flat.isEmpty else { return nil }

        // Require at least one recognizable Neoverb key
        let knownMarkers = [
            "blendx", "blend_x", "blendy", "blend_y",
            "predelay", "pre_delay", "drywet", "dry_wet",
            "platespace", "plate_space", "hallspace", "hall_space",
            "reflections_space", "reflectionsspace", "smooth", "smooth_pct"
        ]
        let hasKnownMarker = knownMarkers.contains { flat[$0] != nil }
        guard hasKnownMarker else { return nil }

        func floatVal(_ keys: [String], default def: Float) -> Float {
            for key in keys {
                if let num = flat[key] as? NSNumber {
                    return num.floatValue
                }
                if let str = flat[key] as? String, let v = Float(str) {
                    return v
                }
            }
            return def
        }

        func boolVal(_ keys: [String], default def: Bool) -> Bool {
            for key in keys {
                if let b = flat[key] as? Bool { return b }
                if let num = flat[key] as? NSNumber { return num.intValue != 0 }
                if let str = flat[key] as? String {
                    let l = str.lowercased()
                    if l == "true" || l == "1" { return true }
                    if l == "false" || l == "0" { return false }
                }
            }
            return def
        }

        func int32Val(_ keys: [String], default def: Int32) -> Int32 {
            for key in keys {
                if let num = flat[key] as? NSNumber { return num.int32Value }
                if let str = flat[key] as? String, let v = Int32(str) { return v }
            }
            return def
        }

        var model = FurinaNeoverbModel()
        model.enabled = true
        if let name = (flat["presetname"] ?? flat["preset_name"] ?? flat["name"]) as? String, !name.isEmpty {
            model.presetName = name
        } else {
            model.presetName = "Imported Neoverb Preset"
        }

        model.blendX = min(max(floatVal(["blendx", "blend_x", "x_blend"], default: model.blendX), 0), 1)
        model.blendY = min(max(floatVal(["blendy", "blend_y", "y_blend"], default: model.blendY), 0), 1)

        model.reflectionsSpace = floatVal(["reflectionsspace", "reflections_space", "er_space"], default: model.reflectionsSpace)
        model.reflectionsTimeMs = floatVal(["reflectionstime", "reflections_time", "reflections_time_ms"], default: model.reflectionsTimeMs)
        model.reflectionsSize = floatVal(["reflectionssize", "reflections_size"], default: model.reflectionsSize)
        model.reflectionsDiffusion = floatVal(["reflectionsdiffusion", "reflections_diffusion"], default: model.reflectionsDiffusion)
        model.reflectionsAngle = floatVal(["reflectionsangle", "reflections_angle"], default: model.reflectionsAngle)
        model.reflectionsLowpassHz = floatVal(["reflectionslowpass", "reflections_lowpass", "reflections_lowpass_hz"], default: model.reflectionsLowpassHz)

        model.plateSpace = floatVal(["platespace", "plate_space", "plate_decay"], default: model.plateSpace)
        model.plateType = int32Val(["platetype", "plate_type"], default: model.plateType)
        model.plateSize = floatVal(["platesize", "plate_size"], default: model.plateSize)
        model.plateDiffusion = floatVal(["platediffusion", "plate_diffusion"], default: model.plateDiffusion)
        model.plateAttackPct = floatVal(["plateattack", "plate_attack", "plate_attack_pct"], default: model.plateAttackPct)
        model.plateCrossoverHz = floatVal(["platecrossover", "plate_crossover_hz"], default: model.plateCrossoverHz)
        model.plateHiLoBalance = floatVal(["platehilobalance", "plate_hilo_balance"], default: model.plateHiLoBalance)
        model.plateDampingHz = floatVal(["platedamping", "plate_damping_hz"], default: model.plateDampingHz)
        model.plateSyncEnabled = boolVal(["platesync", "plate_sync_enabled"], default: model.plateSyncEnabled)

        model.hallSpace = floatVal(["hallspace", "hall_space", "hall_decay"], default: model.hallSpace)
        model.hallType = int32Val(["halltype", "hall_type"], default: model.hallType)
        model.hallSize = floatVal(["hallsize", "hall_size"], default: model.hallSize)
        model.hallDiffusion = floatVal(["halldiffusion", "hall_diffusion"], default: model.hallDiffusion)
        model.hallAttackPct = floatVal(["hallattack", "hall_attack", "hall_attack_pct"], default: model.hallAttackPct)
        model.hallCrossoverHz = floatVal(["hallcrossover", "hall_crossover_hz"], default: model.hallCrossoverHz)
        model.hallHiLoBalance = floatVal(["hallhilobalance", "hall_hilo_balance"], default: model.hallHiLoBalance)
        model.hallDampingHz = floatVal(["halldamping", "hall_damping_hz"], default: model.hallDampingHz)
        model.hallSyncEnabled = boolVal(["hallsync", "hall_sync_enabled"], default: model.hallSyncEnabled)

        model.modMode = int32Val(["modmode", "mod_mode"], default: model.modMode)
        model.modRateHz = floatVal(["modrate", "mod_rate_hz"], default: model.modRateHz)
        model.modDepthPct = floatVal(["moddepth", "mod_depth_pct"], default: model.modDepthPct)

        model.preDelayMs = floatVal(["predelay", "pre_delay", "pre_delay_ms"], default: model.preDelayMs)
        model.smoothPct = floatVal(["smooth", "smooth_pct"], default: model.smoothPct)
        model.dryWetPct = floatVal(["drywet", "dry_wet", "dry_wet_pct", "mix"], default: model.dryWetPct)
        model.levelDb = floatVal(["level", "level_db", "output_gain"], default: model.levelDb)

        model.preEqEnabled = boolVal(["preeqenabled", "pre_eq_enabled"], default: model.preEqEnabled)
        model.reverbEqEnabled = boolVal(["reverbeqenabled", "reverb_eq_enabled"], default: model.reverbEqEnabled)
        model.autoCutEnabled = boolVal(["autocutenabled", "auto_cut_enabled"], default: model.autoCutEnabled)
        model.unmaskEnabled = boolVal(["unmaskenabled", "unmask_enabled"], default: model.unmaskEnabled)
        model.unmaskAmountPct = floatVal(["unmaskamount", "unmask_amount_pct"], default: model.unmaskAmountPct)

        return model
    }
}
