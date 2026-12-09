import XCTest
import FurinaCoreDSP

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
        furina_src_eval_analysis(0, 0, 44100, &analysis) // echo-gauss-long
        XCTAssertGreaterThan(analysis.stopbandAttenuationDb, 90.0)
        XCTAssertLessThan(analysis.passbandRippleDb, 0.5)
        XCTAssertFalse(analysis.isMinimumPhase)

        var minAnalysis = FurinaSrcAnalysis()
        furina_src_eval_analysis(10, 0, 44100, &minAnalysis) // echo-minring-lp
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
}
