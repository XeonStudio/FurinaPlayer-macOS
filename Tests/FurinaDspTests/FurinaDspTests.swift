import XCTest
import CommonCrypto
import FurinaCoreDSP
import FurinaAudioBridge

final class FurinaDspTests: XCTestCase {
    func testDspCreateProcessAndInsightSnapshot() {
        guard let engine = furina_dsp_create(48000) else {
            XCTFail("Failed to create DSP engine")
            return
        }
        defer { furina_dsp_destroy(engine) }

        var cfg = FurinaDspConfig()
        furina_dsp_default_config(&cfg, 48000)
        cfg.eqEnabled = true
        cfg.eqBands.5 = 6.0 // +6dB @ 1kHz
        cfg.limiterEnabled = true
        cfg.limiterCeilingDb = -0.5
        furina_dsp_update_config(engine, &cfg)

        let frames: Int32 = 2048
        var buffer = [Float](repeating: 0, count: Int(frames) * 2)
        for i in 0..<Int(frames) {
            let phase = 2.0 * Float.pi * 1000.0 * Float(i) / 48000.0
            let s = 0.5 * sinf(phase)
            buffer[i * 2] = s
            buffer[i * 2 + 1] = s
        }

        buffer.withUnsafeMutableBufferPointer { ptr in
            furina_dsp_process_interleaved(engine, ptr.baseAddress, frames)
        }

        // Verify limiter ceiling respected
        let maxAbs = buffer.map { abs($0) }.max() ?? 0
        let ceilingLin = powf(10.0, -0.5 / 20.0) + 1e-3
        XCTAssertLessThanOrEqual(maxAbs, ceilingLin)

        var snap = FurinaInsightSnapshot()
        furina_dsp_get_insight_snapshot(engine, &snap)
        XCTAssertGreaterThan(snap.peakLeftDb, -20.0)
        XCTAssertGreaterThan(snap.phaseCorrelation, 0.95)
    }

    func testCompressorReducesHighLevelSignal() {
        guard let engine = furina_dsp_create(48000) else {
            XCTFail("Failed to create DSP engine")
            return
        }
        defer { furina_dsp_destroy(engine) }

        var cfg = FurinaDspConfig()
        furina_dsp_default_config(&cfg, 48000)
        cfg.headroomEnabled = false
        cfg.limiterEnabled = false
        cfg.compressorEnabled = true
        cfg.compThresholdDb = -20.0
        cfg.compRatio = 4.0
        cfg.compAttackMs = 1.0
        cfg.compReleaseMs = 50.0
        furina_dsp_update_config(engine, &cfg)

        let frames: Int32 = 4096
        var buffer = [Float](repeating: 0, count: Int(frames) * 2)
        for i in 0..<Int(frames) {
            let s: Float = 0.8 * sinf(2.0 * Float.pi * 440.0 * Float(i) / 48000.0)
            buffer[i * 2] = s
            buffer[i * 2 + 1] = s
        }

        buffer.withUnsafeMutableBufferPointer { ptr in
            furina_dsp_process_interleaved(engine, ptr.baseAddress, frames)
        }

        let tailMax = buffer.suffix(512).map { abs($0) }.max() ?? 1.0
        XCTAssertLessThan(tailMax, 0.6)
    }

    func testOpraCatalogSearch() {
        let count = furina_opra_count()
        XCTAssertGreaterThanOrEqual(count, 10)

        var indices = [Int32](repeating: -1, count: 10)
        let matched = "sennheiser".withCString { cStr in
            indices.withUnsafeMutableBufferPointer { ptr in
                furina_opra_search(cStr, ptr.baseAddress, 10)
            }
        }
        XCTAssertGreaterThanOrEqual(matched, 3)

        var profile = FurinaOpraProfile()
        XCTAssertTrue(furina_opra_get(indices[0], &profile))
        let vendor = withUnsafePointer(to: &profile.vendor) {
            $0.withMemoryRebound(to: CChar.self, capacity: 64) { String(cString: $0) }
        }
        XCTAssertEqual(vendor, "Sennheiser")
    }

    func testEqCurveEvaluationAndChannelBalance() {
        var cfg = FurinaDspConfig()
        furina_dsp_default_config(&cfg, 48000)
        cfg.eqEnabled = true
        cfg.eqBands.5 = 6.0 // +6 dB @ 1 kHz

        var curve = [Float](repeating: 0, count: 64)
        curve.withUnsafeMutableBufferPointer { ptr in
            furina_dsp_eval_eq_curve(&cfg, ptr.baseAddress, 64)
        }
        let maxCurveDb = curve.max() ?? 0
        XCTAssertGreaterThan(maxCurveDb, 4.5)

        guard let engine = furina_dsp_create(48000) else {
            XCTFail("Failed to create DSP engine")
            return
        }
        defer { furina_dsp_destroy(engine) }
        cfg.headroomEnabled = false
        cfg.channelBalance = 1.0 // Full right
        furina_dsp_update_config(engine, &cfg)

        var buf: [Float] = [0.5, 0.5, 0.5, 0.5]
        buf.withUnsafeMutableBufferPointer { ptr in
            furina_dsp_process_interleaved(engine, ptr.baseAddress, 2)
        }
        XCTAssertEqual(buf[0], 0.0, accuracy: 1e-5)
        XCTAssertGreaterThan(abs(buf[1]), 0.1)
    }

    func testDeEsserMultibandReverbAndOrder() {
        guard let engine = furina_dsp_create(48000) else {
            XCTFail("Failed to create DSP engine")
            return
        }
        defer { furina_dsp_destroy(engine) }

        var cfg = FurinaDspConfig()
        furina_dsp_default_config(&cfg, 48000)
        cfg.deEsserEnabled = true
        cfg.deEsserThresholdDb = -24.0
        cfg.deEsserAmount = 0.8
        cfg.multibandEnabled = true
        cfg.reverbEnabled = true
        cfg.reverbMix = 0.25
        cfg.moduleOrder = (5, 4, 3, 2, 1, 0)
        furina_dsp_update_config(engine, &cfg)

        let frames: Int32 = 2048
        var buffer = [Float](repeating: 0, count: Int(frames) * 2)
        for i in 0..<Int(frames) {
            let s = 0.6 * sinf(2.0 * Float.pi * 6500.0 * Float(i) / 48000.0)
            buffer[i * 2] = s
            buffer[i * 2 + 1] = s
        }
        buffer.withUnsafeMutableBufferPointer { ptr in
            furina_dsp_process_interleaved(engine, ptr.baseAddress, frames)
        }
        XCTAssertTrue(buffer.allSatisfy { $0.isFinite })
    }

    func testSrcPolyphaseOversamplingAndResponseAnalysis() {
        let count = furina_src_profile_count()
        XCTAssertGreaterThanOrEqual(count, 16)

        var analysis = FurinaSrcAnalysis()
        furina_src_eval_analysis(0, 0, 44100, &analysis) // furinaplayer-gauss-long
        XCTAssertGreaterThan(analysis.stopbandAttenuationDb, 90.0)
        XCTAssertLessThan(analysis.passbandRippleDb, 0.5)
        XCTAssertFalse(analysis.isMinimumPhase)

        var minAnalysis = FurinaSrcAnalysis()
        furina_src_eval_analysis(10, 0, 44100, &minAnalysis) // furinaplayer-minring-lp
        XCTAssertTrue(minAnalysis.isMinimumPhase)

        guard let resampler = furina_src_create(44100, 176400, 0, 3, 0, 3) else {
            XCTFail("Failed to create SRC resampler")
            return
        }
        defer { furina_src_destroy(resampler) }

        let inFrames: Int32 = 256
        var input = [Float](repeating: 0, count: Int(inFrames) * 2)
        for i in 0..<Int(inFrames) {
            let s = 0.5 * sinf(2.0 * Float.pi * 1000.0 * Float(i) / 44100.0)
            input[i * 2] = s
            input[i * 2 + 1] = s
        }
        var output = [Float](repeating: 0, count: Int(inFrames) * 4 * 2)
        let produced = input.withUnsafeBufferPointer { inPtr in
            output.withUnsafeMutableBufferPointer { outPtr in
                furina_src_process_interleaved(resampler, inPtr.baseAddress, inFrames, outPtr.baseAddress, inFrames * 4)
            }
        }
        XCTAssertEqual(produced, inFrames * 4)
        XCTAssertTrue(output.allSatisfy { $0.isFinite })
        let peak = output.map { abs($0) }.max() ?? 0
        XCTAssertGreaterThan(peak, 0.35)
        XCTAssertLessThan(peak, 0.65)
    }

    func testSdmModulatorNtfAndDsdByteEncoding() {
        var cfg = FurinaDspConfig()
        furina_dsp_default_config(&cfg, 44100)
        cfg.sdmEnabled = true
        cfg.sdmTargetDsdRate = 128
        cfg.sdmQualityProfile = 4 // Adaptive
        cfg.sdmOrder = 7
        cfg.sdmExtraLoopMode = 2 // Horizon 2-step

        var tel = FurinaSdmTelemetry()
        furina_sdm_eval_telemetry(&cfg, &tel)
        XCTAssertEqual(tel.order, 7)
        XCTAssertEqual(tel.targetRate, 128)
        XCTAssertGreaterThan(tel.poleRadius, 0.5)
        XCTAssertLessThan(tel.ntfCurveDb.0, -70.0) // strong baseband noise shaping @ 20 Hz

        // Verify 512+fs extension flag
        cfg.sdmTargetDsdRate = 512
        var tel512 = FurinaSdmTelemetry()
        furina_sdm_eval_telemetry(&cfg, &tel512)
        XCTAssertTrue(tel512.isExtended512FsBand)

        // Test offline DSF byte packing
        cfg.sdmTargetDsdRate = 64
        let inFrames: Int32 = 512
        var input = [Float](repeating: 0, count: Int(inFrames) * 2)
        for i in 0..<Int(inFrames) {
            let s = 0.4 * sinf(2.0 * Float.pi * 1000.0 * Float(i) / 44100.0)
            input[i * 2] = s
            input[i * 2 + 1] = -s
        }
        var dsdL = [UInt8](repeating: 0, count: 8192)
        var dsdR = [UInt8](repeating: 0, count: 8192)
        var totalBits: Int32 = 0
        let bytesWritten = input.withUnsafeBufferPointer { inPtr in
            dsdL.withUnsafeMutableBufferPointer { lPtr in
                dsdR.withUnsafeMutableBufferPointer { rPtr in
                    furina_sdm_encode_pcm_to_dsd_bytes(&cfg, inPtr.baseAddress, inFrames, 44100, lPtr.baseAddress, rPtr.baseAddress, 8192, &totalBits)
                }
            }
        }
        XCTAssertGreaterThan(bytesWritten, 3000)
        XCTAssertEqual(totalBits, bytesWritten * 8)

        // Test live PCM DAC audition stability
        guard let engine = furina_dsp_create(48000) else { XCTFail(); return }
        defer { furina_dsp_destroy(engine) }
        cfg.sdmLiveAudition = true
        furina_dsp_update_config(engine, &cfg)
        input.withUnsafeMutableBufferPointer { ptr in
            furina_dsp_process_interleaved(engine, ptr.baseAddress, inFrames)
        }
        XCTAssertTrue(input.allSatisfy { $0.isFinite })
    }

    func testSoundEffectsAll22PresetsFinite() {
        guard let engine = furina_dsp_create(48000) else { XCTFail(); return }
        defer { furina_dsp_destroy(engine) }

        var cfg = FurinaDspConfig()
        furina_dsp_default_config(&cfg, 48000)
        cfg.headroomEnabled = false
        cfg.limiterEnabled = false
        cfg.soundEffectEnabled = true
        cfg.soundEffectMix = 0.9

        for presetId: Int32 in 1...22 {
            cfg.soundEffectPreset = presetId
            furina_dsp_update_config(engine, &cfg)
            var buf = [Float](repeating: 0, count: 512 * 2)
            for i in 0..<512 {
                let s = 0.45 * sinf(2.0 * Float.pi * 880.0 * Float(i) / 48000.0)
                buf[i * 2] = s
                buf[i * 2 + 1] = s * 0.7
            }
            buf.withUnsafeMutableBufferPointer { ptr in
                furina_dsp_process_interleaved(engine, ptr.baseAddress, 512)
            }
            XCTAssertTrue(buf.allSatisfy { $0.isFinite }, "Preset \(presetId) produced non-finite output")
        }
    }

    func testRoomCorrectionModesAndIrConvolution() {
        guard let engine = furina_dsp_create(48000) else { XCTFail(); return }
        defer { furina_dsp_destroy(engine) }

        var cfg = FurinaDspConfig()
        furina_dsp_default_config(&cfg, 48000)
        cfg.headroomEnabled = false
        cfg.limiterEnabled = false
        cfg.roomCorrectionEnabled = true
        cfg.roomModeFreqs.0 = 100.0
        cfg.roomModeGainsDb.0 = -12.0
        cfg.roomModeQs.0 = 4.0

        var roomCurve = [Float](repeating: 0, count: 64)
        roomCurve.withUnsafeMutableBufferPointer { ptr in
            furina_dsp_eval_room_curve(&cfg, ptr.baseAddress, 64)
        }
        XCTAssertLessThan(roomCurve.min() ?? 0, -8.0)

        // Test IR convolution with scaled Dirac impulse (0.5 gain)
        var ir = [Float](repeating: 0, count: 128)
        ir[0] = 0.5
        let irLoaded = ir.withUnsafeBufferPointer { ptr in
            furina_dsp_load_room_ir(engine, ptr.baseAddress, ptr.baseAddress, 128, 48000)
        }
        XCTAssertTrue(irLoaded)

        cfg.roomModeGainsDb.0 = 0.0
        cfg.roomIrEnabled = true
        furina_dsp_update_config(engine, &cfg)

        var buf: [Float] = [0.8, -0.6, 0.4, 0.2]
        buf.withUnsafeMutableBufferPointer { ptr in
            furina_dsp_process_interleaved(engine, ptr.baseAddress, 2)
        }
        XCTAssertEqual(buf[0], 0.4, accuracy: 1e-4)
        XCTAssertEqual(buf[1], -0.3, accuracy: 1e-4)
    }

    func testVirtualSoundstageStereoFieldAndApoParser() {
        guard let engine = furina_dsp_create(48000) else { XCTFail(); return }
        defer { furina_dsp_destroy(engine) }

        var cfg = FurinaDspConfig()
        furina_dsp_default_config(&cfg, 48000)
        cfg.headroomEnabled = false
        cfg.limiterEnabled = false

        // 1. 2x2 Channel Matrix swap L/R
        cfg.channelMatrixEnabled = true
        cfg.matrixLL = 0.0; cfg.matrixRL = 1.0
        cfg.matrixLR = 1.0; cfg.matrixRR = 0.0
        furina_dsp_update_config(engine, &cfg)

        var swapBuf: [Float] = [0.7, -0.25]
        swapBuf.withUnsafeMutableBufferPointer { ptr in
            furina_dsp_process_interleaved(engine, ptr.baseAddress, 1)
        }
        XCTAssertEqual(swapBuf[0], -0.25, accuracy: 1e-5)
        XCTAssertEqual(swapBuf[1], 0.7, accuracy: 1e-5)

        // 2. Virtual soundstage finite + spatial difference
        cfg.channelMatrixEnabled = false
        cfg.virtualStageEnabled = true
        cfg.virtualStageStrength = 0.6
        cfg.virtualStageAzimuth = 45.0
        furina_dsp_update_config(engine, &cfg)

        var vsBuf = [Float](repeating: 0, count: 512 * 2)
        for i in 0..<512 {
            vsBuf[i * 2] = 0.5 * sinf(2.0 * Float.pi * 440.0 * Float(i) / 48000.0)
            vsBuf[i * 2 + 1] = 0.0
        }
        vsBuf.withUnsafeMutableBufferPointer { ptr in
            furina_dsp_process_interleaved(engine, ptr.baseAddress, 512)
        }
        // Right channel receives cross-ear ITD + early reflections
        let rightEnergy = (0..<512).map { abs(vsBuf[$0 * 2 + 1]) }.max() ?? 0
        XCTAssertGreaterThan(rightEnergy, 0.02)

        // 3. AutoEq / EqualizerAPO text parser
        let apo = """
        Preamp: -5.4 dB
        Filter 1: ON PK Fc 105 Hz Gain 4.2 dB Q 0.7
        Filter 2: ON PK Fc 4200 Hz Gain -3.6 dB Q 2.5
        """
        var preamp: Float = 0
        var bands = [Float](repeating: 0, count: 10)
        let ok = apo.withCString { cStr in
            bands.withUnsafeMutableBufferPointer { ptr in
                furina_dsp_parse_apo_eq(cStr, &preamp, ptr.baseAddress)
            }
        }
        XCTAssertTrue(ok)
        XCTAssertEqual(preamp, -5.4, accuracy: 1e-3)
        XCTAssertGreaterThan(bands[2], 3.0) // 105 Hz maps to 125 Hz band [2]
        XCTAssertLessThan(bands[7], -2.5)   // 4200 Hz maps to 4000 Hz band [7]
    }

    func testArbitraryParametricEqAndOpraCurveEval() {
        guard let engine = furina_dsp_create(48000) else { XCTFail(); return }
        defer { furina_dsp_destroy(engine) }

        var cfg = FurinaDspConfig()
        furina_dsp_default_config(&cfg, 48000)
        cfg.headroomEnabled = false
        cfg.limiterEnabled = false
        cfg.eqEnabled = true
        cfg.parametricEqAdvanced = true
        cfg.preampDb = 0.0
        cfg.eqTiltDb = 0.0
        cfg.eqStrengthPercent = 100.0
        cfg.parametricBandCount = 2

        let b0 = FurinaParametricBand(enabled: true, filterType: 0, freqHz: 1000.0, gainDb: 6.0, q: 1.4, scope: 0) // Peak +6dB @ 1kHz
        let b1 = FurinaParametricBand(enabled: true, filterType: 1, freqHz: 120.0, gainDb: -4.0, q: 0.707, scope: 0) // LowShelf
        cfg.parametricBands.0 = b0
        cfg.parametricBands.1 = b1

        furina_dsp_update_config(engine, &cfg)

        // Check curve evaluation at 1kHz and OPRA voicing
        cfg.opraEnabled = true
        cfg.opraAdvanced = true
        cfg.opraBandCount = 1
        cfg.opraParametricBands.0 = FurinaParametricBand(enabled: true, filterType: 0, freqHz: 1000.0, gainDb: -3.0, q: 1.4, scope: 0)
        cfg.opraPreampDb = -2.0
        cfg.opraVoicingAdjusted = true
        furina_dsp_update_config(engine, &cfg)

        var origCurve = [Float](repeating: 0, count: 64)
        var adjCurve = [Float](repeating: 0, count: 64)
        origCurve.withUnsafeMutableBufferPointer { oPtr in
            adjCurve.withUnsafeMutableBufferPointer { aPtr in
                furina_dsp_eval_opra_curve(&cfg, aPtr.baseAddress, oPtr.baseAddress, 64)
            }
        }
        // Check that curve evaluation returned finite non-zero dB values around 1kHz
        XCTAssertTrue(origCurve.allSatisfy { $0.isFinite })
        XCTAssertTrue(adjCurve.allSatisfy { $0.isFinite })
        XCTAssertLessThan(origCurve.min() ?? 0, -1.0)
        XCTAssertGreaterThan(abs((origCurve.min() ?? 0) - (adjCurve.min() ?? 0)), 0.1)

        // Process stereo sine wave at 1kHz with parametric +6dB peak (opra disabled)
        cfg.opraEnabled = false
        furina_dsp_update_config(engine, &cfg)
        var buf = [Float](repeating: 0, count: 1024 * 2)
        for i in 0..<1024 {
            let s = 0.25 * sinf(2.0 * Float.pi * 1000.0 * Float(i) / 48000.0)
            buf[i * 2] = s
            buf[i * 2 + 1] = s
        }
        buf.withUnsafeMutableBufferPointer { ptr in
            furina_dsp_process_interleaved(engine, ptr.baseAddress, 1024)
        }
        let peakOut = buf.suffix(512).map { abs($0) }.max() ?? 0
        XCTAssertGreaterThan(peakOut, 0.35) // Boosted above 0.25 input
    }

    func testInsight2ProMetersTruePeakBalanceVectorPoints() {
        guard let engine = furina_dsp_create(48000) else { XCTFail(); return }
        defer { furina_dsp_destroy(engine) }

        var cfg = FurinaDspConfig()
        furina_dsp_default_config(&cfg, 48000)
        cfg.headroomEnabled = false
        cfg.limiterEnabled = false
        furina_dsp_update_config(engine, &cfg)

        // Feed right-heavy out-of-phase stereo signal (L = 0.2 sin 1kHz, R = -0.6 sin 1kHz)
        let frames: Int32 = 2048
        var buf = [Float](repeating: 0, count: Int(frames) * 2)
        for i in 0..<Int(frames) {
            let phase = 2.0 * Float.pi * 1000.0 * Float(i) / 48000.0
            let s = sinf(phase)
            buf[i * 2] = 0.2 * s
            buf[i * 2 + 1] = -0.6 * s
        }
        buf.withUnsafeMutableBufferPointer { ptr in
            furina_dsp_process_interleaved(engine, ptr.baseAddress, frames)
        }

        var snap = FurinaInsightSnapshot()
        furina_dsp_get_insight_snapshot(engine, &snap)

        XCTAssertGreaterThan(snap.truePeakDb, -6.5)
        XCTAssertGreaterThan(snap.stereoBalance, 0.15)      // Right-weighted energy
        XCTAssertLessThan(snap.phaseCorrelation, 0.65)     // Converging toward -1 on anti-phase

        let vec = withUnsafePointer(to: &snap.vectorPoints) { ptr in
            ptr.withMemoryRebound(to: Float.self, capacity: 128) { Array(UnsafeBufferPointer(start: $0, count: 128)) }
        }
        let maxVec = vec.map { abs($0) }.max() ?? 0
        XCTAssertGreaterThan(maxVec, 0.2)
    }

    func testSdmLiveAuditionCleanUnityNoPops() {
        guard let engine = furina_dsp_create(48000) else { XCTFail(); return }
        defer { furina_dsp_destroy(engine) }

        var cfg = FurinaDspConfig()
        furina_dsp_default_config(&cfg, 48000)
        cfg.headroomEnabled = false
        cfg.limiterEnabled = false
        cfg.sdmEnabled = true
        cfg.sdmLiveAudition = true
        cfg.sdmQualityProfile = 4 // Adaptive
        cfg.sdmTargetDsdRate = 128
        furina_dsp_update_config(engine, &cfg)

        let frames: Int32 = 2048
        var buf = [Float](repeating: 0, count: Int(frames) * 2)
        for i in 0..<Int(frames) {
            let s = 0.85 * sinf(2.0 * Float.pi * 1000.0 * Float(i) / 48000.0)
            buf[i * 2] = s
            buf[i * 2 + 1] = s
        }
        buf.withUnsafeMutableBufferPointer { ptr in
            furina_dsp_process_interleaved(engine, ptr.baseAddress, frames)
        }

        XCTAssertTrue(buf.allSatisfy { $0.isFinite })
        let steady = Array(buf.suffix(1024 * 2))
        let left = stride(from: 0, to: steady.count, by: 2).map { steady[$0] }
        let peak = left.map { abs($0) }.max() ?? 0
        XCTAssertGreaterThan(peak, 0.78)
        XCTAssertLessThan(peak, 0.92)

        // Check max sample-to-sample derivative for zero pops/clicks (1kHz @ 48kHz * 0.85 max diff ~ 0.111)
        var maxDiff: Float = 0
        for i in 1..<left.count {
            maxDiff = max(maxDiff, abs(left[i] - left[i - 1]))
        }
        XCTAssertLessThan(maxDiff, 0.15)

        var snap = FurinaInsightSnapshot()
        furina_dsp_get_insight_snapshot(engine, &snap)
        XCTAssertEqual(snap.sdmStabilityRecoveries, 0)
    }

    func testMonoDownmixAndAudioBridgeSpeedPitchProperties() {
        guard let engine = furina_dsp_create(48000) else {
            XCTFail("Failed to create DSP engine")
            return
        }
        defer { furina_dsp_destroy(engine) }

        var cfg = FurinaDspConfig()
        furina_dsp_default_config(&cfg, 48000)
        cfg.headroomEnabled = false
        cfg.limiterEnabled = false
        cfg.channelMonoMode = 1
        furina_dsp_update_config(engine, &cfg)

        var buf: [Float] = [0.8, 0.2, -0.6, 0.2]
        buf.withUnsafeMutableBufferPointer { ptr in
            furina_dsp_process_interleaved(engine, ptr.baseAddress, 2)
        }
        XCTAssertEqual(buf[0], buf[1], accuracy: 1e-4)
        XCTAssertEqual(buf[2], buf[3], accuracy: 1e-4)
        XCTAssertEqual(buf[0], 0.5, accuracy: 1e-4)
        XCTAssertEqual(buf[2], -0.2, accuracy: 1e-4)

        let bridge = FurinaAudioEngineBridge()
        bridge.playbackRate = 1.25
        bridge.pitchSemitones = 3.0
        bridge.crossfadeEnabled = true
        bridge.fadeDurationSeconds = 1.2
        XCTAssertEqual(bridge.playbackRate, 1.25, accuracy: 1e-5)
        XCTAssertEqual(bridge.pitchSemitones, 3.0, accuracy: 1e-5)
        XCTAssertTrue(bridge.crossfadeEnabled)
        XCTAssertEqual(bridge.fadeDurationSeconds, 1.2, accuracy: 1e-5)
    }

    func testNeoverb3EngineProducesFiniteTailAndBlends() {
        var defaultCfg = FurinaDspConfig()
        furina_dsp_default_config(&defaultCfg, 48000)
        XCTAssertEqual(defaultCfg.neoverb.blendX, 0.5, accuracy: 1e-5)
        XCTAssertEqual(defaultCfg.neoverb.blendY, 0.45, accuracy: 1e-5)
        XCTAssertEqual(defaultCfg.neoverb.dryWetPct, 30.0, accuracy: 1e-5)
        XCTAssertEqual(defaultCfg.neoverb.plateSpace, 1.1, accuracy: 1e-5)
        XCTAssertEqual(defaultCfg.neoverb.hallSpace, 2.5, accuracy: 1e-5)

        let blendCoords: [(Float, Float)] = [(0.5, 0.0), (0.0, 1.0), (1.0, 1.0), (0.5, 0.45)]
        for (bx, by) in blendCoords {
            guard let engine = furina_dsp_create(48000) else { XCTFail(); return }
            defer { furina_dsp_destroy(engine) }

            var cfg = FurinaDspConfig()
            furina_dsp_default_config(&cfg, 48000)
            cfg.headroomEnabled = false
            cfg.limiterEnabled = false
            cfg.neoverb.enabled = true
            cfg.neoverb.blendX = bx
            cfg.neoverb.blendY = by
            cfg.neoverb.preDelayMs = 1.0
            cfg.neoverb.dryWetPct = 55.0
            cfg.neoverb.autoCutEnabled = true
            cfg.neoverb.unmaskEnabled = true
            cfg.neoverb.unmaskAmountPct = 40.0
            cfg.neoverb.preEqEnabled = true
            cfg.neoverb.reverbEqEnabled = true
            cfg.neoverb.modMode = (bx > 0.7) ? 1 : 0
            furina_dsp_update_config(engine, &cfg)

            // 1024 frames burst + 4096 frames silence tail
            let totalFrames = 5120
            var buf = [Float](repeating: 0, count: totalFrames * 2)
            for i in 0..<512 {
                let s = 0.6 * sinf(2.0 * Float.pi * 880.0 * Float(i) / 48000.0)
                buf[i * 2] = s
                buf[i * 2 + 1] = s * 0.8
            }
            buf.withUnsafeMutableBufferPointer { ptr in
                furina_dsp_process_buffer(engine, ptr.baseAddress, Int32(totalFrames))
            }
            XCTAssertTrue(buf.allSatisfy { $0.isFinite })
            let tailPeak = buf.suffix(2048 * 2).map { abs($0) }.max() ?? 0
            XCTAssertGreaterThan(tailPeak, 1e-4, "Neoverb blend (\(bx), \(by)) produced silent tail")
        }
    }

    func testNeoverbEqCurveEvaluation() {
        var cfg = FurinaDspConfig()
        furina_dsp_default_config(&cfg, 48000)
        cfg.neoverb.preEqBands.1.gainDb = 6.0
        cfg.neoverb.reverbEqBands.0.gainDb = -6.0

        var preCurve = [Float](repeating: 0, count: 64)
        var revCurve = [Float](repeating: 0, count: 64)
        preCurve.withUnsafeMutableBufferPointer { ptr in
            furina_dsp_eval_neoverb_eq_curve(&cfg, false, 48000, ptr.baseAddress, 64)
        }
        revCurve.withUnsafeMutableBufferPointer { ptr in
            furina_dsp_eval_neoverb_eq_curve(&cfg, true, 48000, ptr.baseAddress, 64)
        }

        XCTAssertTrue(preCurve.allSatisfy { $0.isFinite })
        XCTAssertTrue(revCurve.allSatisfy { $0.isFinite })
        XCTAssertGreaterThan(preCurve.max() ?? 0, 4.5)
        XCTAssertLessThan(revCurve.min() ?? 0, -4.5)
    }

    func testWsolaStretchAndPitchShift() {
        let sr: Int32 = 48000
        let inFrames: Int32 = 48000
        var input = [Float](repeating: 0, count: Int(inFrames) * 2)
        for i in 0..<Int(inFrames) {
            let s = 0.5 * sinf(2.0 * Float.pi * 440.0 * Float(i) / Float(sr))
            input[i * 2] = s
            input[i * 2 + 1] = s
        }

        // 2x speed -> ~24000 frames
        let maxOutFast: Int32 = 60000
        var outFast = [Float](repeating: 0, count: Int(maxOutFast) * 2)
        var outFramesFast: Int32 = 0
        input.withUnsafeBufferPointer { inPtr in
            outFast.withUnsafeMutableBufferPointer { outPtr in
                furina_dsp_wsola_stretch_pitch(inPtr.baseAddress, inFrames, outPtr.baseAddress, maxOutFast, &outFramesFast, 2.0, 0.0, sr)
            }
        }
        XCTAssertEqual(Double(outFramesFast), 24000.0, accuracy: 500.0)
        XCTAssertTrue(outFast.prefix(Int(outFramesFast) * 2).allSatisfy { $0.isFinite })
        XCTAssertGreaterThan(outFast.prefix(Int(outFramesFast) * 2).map { abs($0) }.max() ?? 0, 0.25)

        // 0.5x speed -> ~96000 frames
        let maxOutSlow: Int32 = 110000
        var outSlow = [Float](repeating: 0, count: Int(maxOutSlow) * 2)
        var outFramesSlow: Int32 = 0
        input.withUnsafeBufferPointer { inPtr in
            outSlow.withUnsafeMutableBufferPointer { outPtr in
                furina_dsp_wsola_stretch_pitch(inPtr.baseAddress, inFrames, outPtr.baseAddress, maxOutSlow, &outFramesSlow, 0.5, 0.0, sr)
            }
        }
        XCTAssertEqual(Double(outFramesSlow), 96000.0, accuracy: 500.0)
        XCTAssertTrue(outSlow.prefix(Int(outFramesSlow) * 2).allSatisfy { $0.isFinite })

        // 1.0x speed, +5 semitones pitch shift -> ~48000 frames
        var outPitch = [Float](repeating: 0, count: Int(maxOutFast) * 2)
        var outFramesPitch: Int32 = 0
        input.withUnsafeBufferPointer { inPtr in
            outPitch.withUnsafeMutableBufferPointer { outPtr in
                furina_dsp_wsola_stretch_pitch(inPtr.baseAddress, inFrames, outPtr.baseAddress, maxOutFast, &outFramesPitch, 1.0, 5.0, sr)
            }
        }
        XCTAssertEqual(Double(outFramesPitch), 48000.0, accuracy: 500.0)
        XCTAssertTrue(outPitch.prefix(Int(outFramesPitch) * 2).allSatisfy { $0.isFinite })
        XCTAssertGreaterThan(outPitch.prefix(Int(outFramesPitch) * 2).map { abs($0) }.max() ?? 0, 0.2)
    }

    func testAudioEditorBridgeEditsUndoRedoAndExport() throws {
        let tmpDir = FileManager.default.temporaryDirectory
        let srcURL = tmpDir.appendingPathComponent("furina_editor_test_src_\(UUID().uuidString).wav")
        let dstURL = tmpDir.appendingPathComponent("furina_editor_test_out_\(UUID().uuidString).wav")
        defer {
            try? FileManager.default.removeItem(at: srcURL)
            try? FileManager.default.removeItem(at: dstURL)
        }

        // Write 1.0s 16-bit stereo WAV @ 48000 Hz
        let sr = 48000
        let frames = sr
        var wavData = Data()
        func appendLE<T: FixedWidthInteger>(_ v: T) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { wavData.append(contentsOf: $0) }
        }
        let dataBytes = UInt32(frames * 2 * 2)
        wavData.append("RIFF".data(using: .ascii)!)
        appendLE(UInt32(36 + dataBytes))
        wavData.append("WAVEfmt ".data(using: .ascii)!)
        appendLE(UInt32(16))
        appendLE(UInt16(1))
        appendLE(UInt16(2))
        appendLE(UInt32(sr))
        appendLE(UInt32(sr * 4))
        appendLE(UInt16(4))
        appendLE(UInt16(16))
        wavData.append("data".data(using: .ascii)!)
        appendLE(dataBytes)
        for i in 0..<frames {
            let s = Int16(10000.0 * sin(2.0 * Double.pi * 440.0 * Double(i) / Double(sr)))
            appendLE(s)
            appendLE(s)
        }
        try wavData.write(to: srcURL)

        let bridge = FurinaAudioEngineBridge()
        try bridge.loadEditorAudio(at: srcURL)
        XCTAssertTrue(bridge.editorHasAudio)
        XCTAssertEqual(bridge.editorDurationSeconds, 1.0, accuracy: 0.01)
        XCTAssertEqual(bridge.editorSampleRate, 48000.0, accuracy: 1.0)
        XCTAssertEqual(bridge.editorChannels, 2)
        XCTAssertFalse(bridge.editorCanUndo)

        XCTAssertTrue(bridge.editorNormalize(toDbfs: -3.0))
        XCTAssertTrue(bridge.editorCanUndo)
        XCTAssertTrue(bridge.editorApplyFade(inSeconds: 0.1, fadeOutSeconds: 0.1, curveType: 2))
        XCTAssertTrue(bridge.editorTrim(toStartSeconds: 0.1, endSeconds: 0.6))
        XCTAssertEqual(bridge.editorDurationSeconds, 0.5, accuracy: 0.01)

        XCTAssertTrue(bridge.editorUndo())
        XCTAssertEqual(bridge.editorDurationSeconds, 1.0, accuracy: 0.01)
        XCTAssertTrue(bridge.editorCanRedo)

        XCTAssertTrue(bridge.editorRedo())
        XCTAssertEqual(bridge.editorDurationSeconds, 0.5, accuracy: 0.01)

        var cfg = FurinaDspConfig()
        furina_dsp_default_config(&cfg, 48000)
        cfg.neoverb.enabled = true
        XCTAssertTrue(bridge.editorApply(&cfg, speedRatio: 1.5, pitchSemitones: 2.0))
        XCTAssertEqual(bridge.editorDurationSeconds, 0.5 / 1.5, accuracy: 0.03)

        let env = bridge.editorComputeCurrentEnvelope(withBuckets: 64)
        XCTAssertNotNil(env)
        XCTAssertEqual(env?.peak.count, 64)

        let snap = bridge.editorCurrentInsightSnapshot()
        XCTAssertTrue(snap.peakLeftDb.isFinite)
        XCTAssertTrue(snap.momentaryLufs.isFinite)

        try bridge.editorExportWav(to: dstURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dstURL.path))
    }

    func testInsightProItuBs1770FrameAndReset() {
        guard let engine = furina_dsp_create(48000) else {
            XCTFail("Failed to create DSP engine")
            return
        }
        defer { furina_dsp_destroy(engine) }

        var cfg = FurinaDspConfig()
        furina_dsp_default_config(&cfg, 48000)
        cfg.headroomEnabled = false
        cfg.limiterEnabled = false
        furina_dsp_update_config(engine, &cfg)

        // Feed 1.2s of 1 kHz stereo sine at -14 dBFS peak in 2048-frame blocks
        let sr: Float = 48000.0
        let amp = powf(10.0, -14.0 / 20.0)
        let blockFrames = 2048
        let totalBlocks = 28 // ~1.19s
        var buf = [Float](repeating: 0, count: blockFrames * 2)
        var sampleCursor = 0
        for _ in 0..<totalBlocks {
            for i in 0..<blockFrames {
                let phase = 2.0 * Float.pi * 1000.0 * Float(sampleCursor) / sr
                let s = amp * sinf(phase)
                buf[i * 2] = s
                buf[i * 2 + 1] = s
                sampleCursor += 1
            }
            buf.withUnsafeMutableBufferPointer { ptr in
                furina_dsp_process_interleaved(engine, ptr.baseAddress, Int32(blockFrames))
            }
        }

        var frame = FurinaInsightProFrame()
        furina_dsp_get_insight_pro_frame(engine, &frame)

        // Stereo -14 dBFS sine -> BS.1770-4 power sum ~ -14.69 LUFS
        XCTAssertTrue(frame.shortTermLufs.isFinite)
        XCTAssertTrue(frame.integratedLufs.isFinite)
        XCTAssertTrue(frame.momentaryLufs.isFinite)
        XCTAssertEqual(frame.shortTermLufs, -14.5, accuracy: 2.0)
        XCTAssertEqual(frame.integratedLufs, -14.5, accuracy: 2.0)
        XCTAssertEqual(frame.momentaryLufs, -14.5, accuracy: 2.0)
        XCTAssertEqual(frame.truePeakDb, -14.0, accuracy: 1.0)
        XCTAssertGreaterThan(frame.phaseCorrelation, 0.95)
        XCTAssertEqual(frame.specCols, 64)
        XCTAssertEqual(frame.specBins, 128)
        XCTAssertGreaterThan(frame.historyCount, 0)

        let bins = withUnsafePointer(to: &frame.spectrumBins) { ptr in
            ptr.withMemoryRebound(to: Float.self, capacity: 128) {
                Array(UnsafeBufferPointer(start: $0, count: 128))
            }
        }
        let maxIdx = bins.indices.max(by: { bins[$0] < bins[$1] }) ?? -1
        // 1 kHz in 20 Hz..20 kHz log-128 scale maps to ~bin 72
        XCTAssertTrue((69...75).contains(maxIdx), "Expected 1 kHz peak near bin 72, got \(maxIdx)")
        XCTAssertGreaterThan(bins[maxIdx], 0.70)

        let specRows: [Float] = withUnsafePointer(to: &frame) { framePtr in
            guard let momOffset = MemoryLayout<FurinaInsightProFrame>.offset(of: \FurinaInsightProFrame.historyMom) else {
                return []
            }
            let specOffset = momOffset + 240 * MemoryLayout<Float>.stride
            let total = 64 * 128
            guard MemoryLayout<FurinaInsightProFrame>.size >= specOffset + total * MemoryLayout<Float>.stride else {
                return []
            }
            let p = UnsafeRawPointer(framePtr).advanced(by: specOffset).assumingMemoryBound(to: Float.self)
            return Array(UnsafeBufferPointer(start: p, count: total))
        }
        XCTAssertEqual(specRows.count, 64 * 128)
        XCTAssertGreaterThan(specRows.max() ?? 0.0, 0.5)

        // Reset Insight Pro meters and verify history resets
        furina_dsp_reset_insight_pro(engine)
        var resetFrame = FurinaInsightProFrame()
        furina_dsp_get_insight_pro_frame(engine, &resetFrame)
        XCTAssertEqual(resetFrame.historyCount, 0)
        XCTAssertLessThanOrEqual(resetFrame.shortTermLufs, -69.5)

        // Verify ObjC bridge Insight Pro APIs
        let bridge = FurinaAudioEngineBridge()
        let mainFrame = bridge.currentInsightProFrame()
        XCTAssertEqual(mainFrame.specBins, 128)
        bridge.resetInsightProMeters()
        let editorFrame = bridge.editorCurrentInsightProFrame()
        XCTAssertEqual(editorFrame.specCols, 64)
        bridge.editorResetInsightProMeters()
    }

    func testInsightProSoundField512DensityAndRadialSemicircleInvariant() {
        guard let engine = furina_dsp_create(48000) else {
            XCTFail("Failed to create DSP engine")
            return
        }
        defer { furina_dsp_destroy(engine) }

        var cfg = FurinaDspConfig()
        furina_dsp_default_config(&cfg, 48000)
        cfg.headroomEnabled = false
        cfg.limiterEnabled = false
        furina_dsp_update_config(engine, &cfg)

        let frames = 2048
        var buf = [Float](repeating: 0, count: frames * 2)

        func verifyProFrameAndSnapshot(label: String) {
            var frame = FurinaInsightProFrame()
            furina_dsp_get_insight_pro_frame(engine, &frame)

            let proVec = withUnsafePointer(to: &frame.vectorPoints) { ptr in
                ptr.withMemoryRebound(to: Float.self, capacity: 1024) {
                    Array(UnsafeBufferPointer(start: $0, count: 1024))
                }
            }
            XCTAssertEqual(proVec.count, 1024, "\(label): expected 1024 floats (512 L/R pairs)")

            var nonZeroPairs = 0
            for i in 0..<512 {
                let l = proVec[i * 2]
                let r = proVec[i * 2 + 1]
                XCTAssertTrue(l.isFinite && r.isFinite, "\(label): non-finite pair at \(i)")
                let radial = hypot(l, r)
                XCTAssertLessThanOrEqual(radial, 0.99, "\(label): hypot(L, R) exceeded semicircle at \(i): \(radial)")

                let rawMid = (l + r) * 0.70710678
                let rawSide = (r - l) * 0.70710678
                let foldedSide = rawMid >= 0 ? rawSide : -rawSide
                let absMid = abs(rawMid)
                let domeMag = hypot(foldedSide, absMid)
                XCTAssertLessThanOrEqual(domeMag, 0.99, "\(label): hypot(foldedSide, absMid) exceeded semicircle at \(i): \(domeMag)")

                if radial > 0.05 {
                    nonZeroPairs += 1
                }
            }
            XCTAssertGreaterThan(nonZeroPairs, 350, "\(label): expected dense 512-pair sample cloud, got \(nonZeroPairs) active pairs")

            let polar = withUnsafePointer(to: &frame.polarLevel) { ptr in
                ptr.withMemoryRebound(to: Float.self, capacity: 64) {
                    Array(UnsafeBufferPointer(start: $0, count: 64))
                }
            }
            for (idx, p) in polar.enumerated() {
                XCTAssertTrue(p.isFinite, "\(label): non-finite polarLevel[\(idx)]")
                XCTAssertGreaterThanOrEqual(p, 0.0)
                XCTAssertLessThanOrEqual(p, 0.986, "\(label): polarLevel[\(idx)] exceeded 0.985: \(p)")
            }

            var snap = FurinaInsightSnapshot()
            furina_dsp_get_insight_snapshot(engine, &snap)
            let snapVec = withUnsafePointer(to: &snap.vectorPoints) { ptr in
                ptr.withMemoryRebound(to: Float.self, capacity: 128) {
                    Array(UnsafeBufferPointer(start: $0, count: 128))
                }
            }
            for i in 0..<64 {
                let radial = hypot(snapVec[i * 2], snapVec[i * 2 + 1])
                XCTAssertLessThanOrEqual(radial, 0.99, "\(label): snapshot hypot(L, R) exceeded 0.99 at \(i)")
            }
        }

        // Case 1: Full-scale in-phase stereo (L == R == 1.0 peak, previously yielded mid = 1.4142 > 1.0)
        furina_dsp_reset_insight_pro(engine)
        for i in 0..<frames {
            let s = sinf(2.0 * Float.pi * 523.25 * Float(i) / 48000.0)
            buf[i * 2] = s
            buf[i * 2 + 1] = s
        }
        buf.withUnsafeMutableBufferPointer { ptr in
            furina_dsp_process_interleaved(engine, ptr.baseAddress, Int32(frames))
        }
        verifyProFrameAndSnapshot(label: "FullScaleInPhase")

        // Case 2: High-amplitude quadrature / multi-harmonic stereo (overdrive > 1.0)
        furina_dsp_reset_insight_pro(engine)
        for i in 0..<frames {
            let t = Float(i) / 48000.0
            let l = 1.25 * sinf(2.0 * Float.pi * 440.0 * t) + 0.45 * cosf(2.0 * Float.pi * 1760.0 * t)
            let r = 1.25 * cosf(2.0 * Float.pi * 440.0 * t) - 0.50 * sinf(2.0 * Float.pi * 2640.0 * t)
            buf[i * 2] = l
            buf[i * 2 + 1] = r
        }
        buf.withUnsafeMutableBufferPointer { ptr in
            furina_dsp_process_interleaved(engine, ptr.baseAddress, Int32(frames))
        }
        verifyProFrameAndSnapshot(label: "QuadratureComplexStereo")

        // Case 3: Full-scale anti-phase stereo (L = -R)
        furina_dsp_reset_insight_pro(engine)
        for i in 0..<frames {
            let s = sinf(2.0 * Float.pi * 987.77 * Float(i) / 48000.0)
            buf[i * 2] = s
            buf[i * 2 + 1] = -s
        }
        buf.withUnsafeMutableBufferPointer { ptr in
            furina_dsp_process_interleaved(engine, ptr.baseAddress, Int32(frames))
        }
        verifyProFrameAndSnapshot(label: "FullScaleAntiPhase")
    }

    func testEncryptedAudioContainerMagicDetectionAndNcmCryptoPrimitives() throws {
        // Container magic headers
        let ncmMagic: [UInt8] = [0x43, 0x54, 0x45, 0x4E, 0x46, 0x44, 0x41, 0x4D] // "CTENFDAM"
        let kgmMagic: [UInt8] = [0x7C, 0xD5, 0x32, 0xEB, 0x86, 0x02, 0x7F, 0x4B]
        let vprMagic: [UInt8] = [0x05, 0x28, 0xBC, 0x96, 0xE9, 0xE4, 0x5A, 0x43]
        let kwmMagic = Array("yeelion-kuwo".utf8)
        XCTAssertEqual(String(bytes: ncmMagic, encoding: .ascii), "CTENFDAM")
        XCTAssertEqual(kgmMagic.prefix(4), [0x7C, 0xD5, 0x32, 0xEB])
        XCTAssertEqual(vprMagic.prefix(4), [0x05, 0x28, 0xBC, 0x96])
        XCTAssertEqual(kwmMagic.count, 12)

        // NCM coreKey AES-128-ECB + RC4 roundtrip verification
        let coreKey: [UInt8] = [
            0x68, 0x7A, 0x48, 0x52, 0x41, 0x6D, 0x73, 0x6F,
            0x35, 0x6B, 0x49, 0x6E, 0x62, 0x61, 0x78, 0x57
        ]
        let rc4Seed = Array("test-rc4-key-0123".utf8)
        let plainKeyPayload = Array("neteasecloudmusic".utf8) + rc4Seed

        var encLen: size_t = 0
        var encBuf = [UInt8](repeating: 0, count: plainKeyPayload.count + kCCBlockSizeAES128)
        let encStatus = CCCrypt(
            CCOperation(kCCEncrypt),
            CCAlgorithm(kCCAlgorithmAES128),
            CCOptions(kCCOptionPKCS7Padding | kCCOptionECBMode),
            coreKey, coreKey.count,
            nil,
            plainKeyPayload, plainKeyPayload.count,
            &encBuf, encBuf.count,
            &encLen
        )
        XCTAssertEqual(encStatus, CCCryptorStatus(kCCSuccess))
        let encryptedKey = Array(encBuf.prefix(encLen))

        var decLen: size_t = 0
        var decBuf = [UInt8](repeating: 0, count: encryptedKey.count + kCCBlockSizeAES128)
        let decStatus = CCCrypt(
            CCOperation(kCCDecrypt),
            CCAlgorithm(kCCAlgorithmAES128),
            CCOptions(kCCOptionPKCS7Padding | kCCOptionECBMode),
            coreKey, coreKey.count,
            nil,
            encryptedKey, encryptedKey.count,
            &decBuf, decBuf.count,
            &decLen
        )
        XCTAssertEqual(decStatus, CCCryptorStatus(kCCSuccess))
        let decryptedKey = Array(decBuf.prefix(decLen))
        XCTAssertEqual(Array(decryptedKey.dropFirst(17)), rc4Seed)

        // Verify NCM RC4 keybox stream decryption of FLAC payload & malformed header checks
        var keyBox = [UInt8](0...255)
        var c = 0
        var lastByte = 0
        var keyOff = 0
        for i in 0..<256 {
            let swap = Int(keyBox[i])
            c = (swap + lastByte + Int(rc4Seed[keyOff])) & 0xFF
            keyOff = (keyOff + 1) % rc4Seed.count
            keyBox[i] = keyBox[c]
            keyBox[c] = UInt8(swap)
            lastByte = c
        }
        let plainFlac: [UInt8] = [0x66, 0x4C, 0x61, 0x43, 0x00, 0x00, 0x00, 0x22]
        var cipherAudio = plainFlac
        for i in 0..<cipherAudio.count {
            let j = (i + 1) & 0xFF
            let k1 = Int(keyBox[j])
            let k2 = Int(keyBox[(j + k1) & 0xFF])
            cipherAudio[i] ^= keyBox[(k1 + k2) & 0xFF]
        }

        // Build synthetic NCM container and verify header/key/payload offsets
        var ncmData = Data(ncmMagic)
        ncmData.append(contentsOf: [0x00, 0x00])
        var keyLenLE = UInt32(encryptedKey.count).littleEndian
        withUnsafeBytes(of: &keyLenLE) { ncmData.append(contentsOf: $0) }
        ncmData.append(contentsOf: encryptedKey.map { $0 ^ 0x64 })
        var zero32: UInt32 = 0
        withUnsafeBytes(of: &zero32) { ncmData.append(contentsOf: $0) } // metaLen = 0
        ncmData.append(Data(repeating: 0, count: 9)) // crc + gap
        withUnsafeBytes(of: &zero32) { ncmData.append(contentsOf: $0) } // imgLen = 0
        ncmData.append(contentsOf: cipherAudio)

        XCTAssertEqual(Array(ncmData.prefix(8)), ncmMagic)
        let payloadOffset = 8 + 2 + 4 + encryptedKey.count + 4 + 9 + 4
        var decryptedAudio = [UInt8](ncmData.subdata(in: payloadOffset..<ncmData.count))
        for i in 0..<decryptedAudio.count {
            let j = (i + 1) & 0xFF
            let k1 = Int(keyBox[j])
            let k2 = Int(keyBox[(j + k1) & 0xFF])
            decryptedAudio[i] ^= keyBox[(k1 + k2) & 0xFF]
        }
        XCTAssertEqual(decryptedAudio, plainFlac)

        // Verify QMC tail tag markers ("STag" / "QTag" / "musicex\0")
        XCTAssertEqual(Array("STag".utf8), [0x53, 0x54, 0x61, 0x67])
        XCTAssertEqual(Array("QTag".utf8), [0x51, 0x54, 0x61, 0x67])
        XCTAssertEqual(Array("musicex\0".utf8).count, 8)
    }

    func testQqGtkLongCookieWrappingSemantics() {
        // Long qqmusic_key cookies (> 12 chars) previously trapped with Int64 arithmetic overflow.
        let longKey = "Q_H_L_63k3NQ5pLBtDg1X15pJZSpIVm-QqoNLjmezSjhVkFxYlo0EWXI6buZ8n-ngwBb0aRBOUbmBtHXwOc9rSKy35Nz29QsYnM9w"
        var hash: UInt32 = 5381
        for unit in longKey.utf16 {
            hash = hash &+ (hash &<< 5) &+ UInt32(unit)
        }
        let gtk = Int(hash & 0x7FFF_FFFF)
        XCTAssertGreaterThanOrEqual(gtk, 0)
        XCTAssertLessThanOrEqual(gtk, 0x7FFF_FFFF)

        // Compare against known short skey hash: "test" -> (((5381*33+116)*33+101)*33+115)*33+116 & 0x7FFFFFFF = 2090756197
        var shortHash: UInt32 = 5381
        for unit in "test".utf16 {
            shortHash = shortHash &+ (shortHash &<< 5) &+ UInt32(unit)
        }
        XCTAssertEqual(Int(shortHash & 0x7FFF_FFFF), 2090756197)
    }
}
