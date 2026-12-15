import SwiftUI
import AVFoundation
import os.lock

/// Lock-free / unfair-lock protected pure-tone generator with 15 ms smooth fade-in/fade-out (zero click)
/// and strict per-channel L/R routing below the -6 dBFS safety ceiling.
@MainActor
final class PureToneGenerator: ObservableObject {
    @Published private(set) var isPlaying: Bool = false

    private final class RenderState {
        var lock = os_unfair_lock_s()
        var sampleRate: Double = 48000.0
        var phase: Double = 0.0
        var frequencyHz: Double = 1000.0
        var targetLeftGain: Float = 0.0
        var targetRightGain: Float = 0.0
        var currentLeftGain: Float = 0.0
        var currentRightGain: Float = 0.0
        var envelope: Float = 0.0
        var isStopping: Bool = false
    }

    private var engine: AVAudioEngine?
    private let renderState = RenderState()
    private var stopWorkItem: DispatchWorkItem?

    func start(frequencyHz: Double, dbHl: Double, channel: Int) {
        stopWorkItem?.cancel()
        stopWorkItem = nil

        let gain = HearingTestAnalyzer.dbHlToSafeLinearGain(dbHl, frequencyHz: frequencyHz)
        let leftGain: Float = (channel == 0 || channel == 2) ? gain : 0.0
        let rightGain: Float = (channel == 1 || channel == 2) ? gain : 0.0

        if engine != nil, isPlaying {
            update(frequencyHz: frequencyHz, dbHl: dbHl, channel: channel)
            return
        }

        stopEngineSync()

        let sr = 48000.0
        os_unfair_lock_lock(&renderState.lock)
        renderState.sampleRate = sr
        renderState.phase = 0.0
        renderState.frequencyHz = frequencyHz
        renderState.targetLeftGain = leftGain
        renderState.targetRightGain = rightGain
        renderState.currentLeftGain = leftGain
        renderState.currentRightGain = rightGain
        renderState.envelope = 0.0
        renderState.isStopping = false
        os_unfair_lock_unlock(&renderState.lock)

        let audioEngine = AVAudioEngine()
        let state = renderState
        let srcNode = AVAudioSourceNode { _, _, frameCount, audioBufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard abl.count >= 2 else { return noErr }

            os_unfair_lock_lock(&state.lock)
            let sampleRate = max(8000.0, state.sampleRate)
            let freq = max(20.0, min(state.frequencyHz, sampleRate * 0.45))
            let targetL = state.targetLeftGain
            let targetR = state.targetRightGain
            var curL = state.currentLeftGain
            var curR = state.currentRightGain
            var env = state.envelope
            var phase = state.phase
            let stopping = state.isStopping
            os_unfair_lock_unlock(&state.lock)

            let phaseStep = 2.0 * Double.pi * freq / sampleRate
            // 15 ms smooth linear ramp to prevent clicks
            let envStep = Float(1.0 / (0.015 * sampleRate))
            let gainAlpha: Float = 1.0 - expf(-1.0 / Float(0.012 * sampleRate))

            let leftPtr = abl[0].mData?.assumingMemoryBound(to: Float.self)
            let rightPtr = abl[1].mData?.assumingMemoryBound(to: Float.self)

            for frame in 0..<Int(frameCount) {
                if stopping {
                    env = max(0.0, env - envStep)
                } else {
                    env = min(1.0, env + envStep)
                }

                curL += (targetL - curL) * gainAlpha
                curR += (targetR - curR) * gainAlpha

                let sine = Float(sin(phase)) * env
                phase += phaseStep
                if phase >= 2.0 * Double.pi {
                    phase -= 2.0 * Double.pi
                }

                // Hard safety ceiling below -6 dBFS (0.501 linear)
                let sampleL = max(-0.48, min(0.48, sine * curL))
                let sampleR = max(-0.48, min(0.48, sine * curR))
                leftPtr?[frame] = sampleL
                rightPtr?[frame] = sampleR
            }

            os_unfair_lock_lock(&state.lock)
            state.phase = phase
            state.currentLeftGain = curL
            state.currentRightGain = curR
            state.envelope = env
            os_unfair_lock_unlock(&state.lock)

            return noErr
        }

        guard let format = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2) else { return }
        audioEngine.attach(srcNode)
        audioEngine.connect(srcNode, to: audioEngine.mainMixerNode, format: format)

        do {
            try audioEngine.start()
            engine = audioEngine
            isPlaying = true
        } catch {
            audioEngine.stop()
            engine = nil
            isPlaying = false
        }
    }

    func update(frequencyHz: Double, dbHl: Double, channel: Int) {
        let gain = HearingTestAnalyzer.dbHlToSafeLinearGain(dbHl, frequencyHz: frequencyHz)
        let leftGain: Float = (channel == 0 || channel == 2) ? gain : 0.0
        let rightGain: Float = (channel == 1 || channel == 2) ? gain : 0.0

        os_unfair_lock_lock(&renderState.lock)
        renderState.frequencyHz = frequencyHz
        renderState.targetLeftGain = leftGain
        renderState.targetRightGain = rightGain
        renderState.isStopping = false
        os_unfair_lock_unlock(&renderState.lock)
    }

    func stopSmoothly() {
        guard isPlaying else { return }
        isPlaying = false

        os_unfair_lock_lock(&renderState.lock)
        renderState.isStopping = true
        os_unfair_lock_unlock(&renderState.lock)

        let work = DispatchWorkItem { [weak self] in
            self?.stopEngineSync()
        }
        stopWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03, execute: work)
    }

    func stopImmediately() {
        stopWorkItem?.cancel()
        stopWorkItem = nil
        isPlaying = false
        stopEngineSync()
    }

    private func stopEngineSync() {
        engine?.stop()
        engine = nil
    }
}

struct PureToneAudiometryView: View {
    @ObservedObject var vm: PlayerViewModel
    @StateObject private var toneGenerator = PureToneGenerator()
    @State private var currentThresholdDb: Double = 15.0
    @State private var recordedFlashMessage: String = ""

    private let eqLabels = ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]

    private var frequenciesHz: [Double] {
        let freqs = vm.settings.audiometry.frequenciesHz
        return freqs.count == 9 ? freqs : HearingTestAnalyzer.testFrequenciesHz
    }

    private var selectedChannel: Int {
        min(max(vm.settings.audiometry.selectedChannel, 0), 2)
    }

    private var selectedFreqIndex: Int {
        min(max(vm.settings.audiometry.selectedFreqIndex, 0), 8)
    }

    private var analysisResult: HearingAnalysisResult {
        HearingTestAnalyzer.analyzeAudiogram(
            leftDbHl: vm.settings.audiometry.leftThresholdsDbHl,
            rightDbHl: vm.settings.audiometry.rightThresholdsDbHl
        )
    }

    private var cardBackground: Color {
        vm.isLightAppearance ? Color.black.opacity(0.04) : Color.white.opacity(0.05)
    }

    private var cardBorder: Color {
        vm.isLightAppearance ? Color.black.opacity(0.08) : Color.white.opacity(0.09)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerSection
                safetyBanner

                HStack(alignment: .top, spacing: 18) {
                    leftControlPanel
                        .frame(width: 390)

                    rightAudiogramPanel
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.bottom, 16)
        }
        .onAppear {
            syncCurrentThresholdFromProfile()
        }
        .onDisappear {
            toneGenerator.stopImmediately()
        }
    }

    // MARK: - Header & Safety Banner

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 10) {
                    Text(Loc.t("听力检测与黄金听感", "Hearing Test & Golden Ear"))
                        .font(.system(size: 19, weight: .bold))

                    Text(Loc.t("纯音测听 Audiogram · EQ 联动", "Pure-Tone Audiogram · EQ Link"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Color(red: 0.28, green: 0.80, blue: 1.0))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(Color(red: 0.22, green: 0.68, blue: 1.0).opacity(0.16))
                        .clipShape(Capsule())
                }

                Text(Loc.t(
                    "参照临床纯音测听流程，分耳播放校准正弦波，绘制听力图并生成安全非失真 EQ 补偿方案。",
                    "Follow clinical pure-tone audiometry with isolated L/R calibrated sine waves, live audiogram plotting, and safe EQ compensation."
                ))
                .font(.system(size: 12))
                .foregroundColor(.secondary)
            }

            Spacer()

            Button {
                toneGenerator.stopSmoothly()
                vm.applyAudiometryCompensation(result: analysisResult)
                recordedFlashMessage = Loc.t("已将黄金听感补偿曲线应用到 10 段 EQ", "Applied Golden Ear EQ compensation")
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "waveform.path.ecg")
                    Text(Loc.t("一键应用黄金听感 EQ 补偿", "Apply Golden Ear EQ Compensation"))
                }
                .font(.system(size: 12.5, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(red: 0.96, green: 0.62, blue: 0.16))
        }
    }

    private var safetyBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13))
                .foregroundColor(Color(red: 0.98, green: 0.72, blue: 0.18))

            Text(Loc.t(
                "安全提示：请摘戴好耳机并在安静环境中测试；本功能音量严格受限，始终不超过 -6 dBFS 输出保护上限，测试结果仅供参考，不替代临床医学诊断。",
                "Safety Notice: Wear headphones in a quiet room. Strict -6 dBFS output limit enforced; results are for reference only and do not replace clinical diagnosis."
            ))
            .font(.system(size: 11.5))
            .foregroundColor(vm.isLightAppearance ? Color.orange.opacity(0.95) : Color(red: 1.0, green: 0.85, blue: 0.50))

            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.orange.opacity(vm.isLightAppearance ? 0.12 : 0.14))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.orange.opacity(0.32), lineWidth: 1)
        )
        .cornerRadius(10)
    }

    // MARK: - Left Panel

    private var leftControlPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            // 1. Channel Selection
            VStack(alignment: .leading, spacing: 8) {
                Text(Loc.t("1. 选择测试声道", "1. Select Test Channel"))
                    .font(.system(size: 12.5, weight: .semibold))

                HStack(spacing: 8) {
                    channelPill(title: Loc.t("左耳 (L)", "Left (L)"), tag: 0, accent: Color(red: 0.22, green: 0.78, blue: 0.98))
                    channelPill(title: Loc.t("右耳 (R)", "Right (R)"), tag: 1, accent: Color(red: 1.0, green: 0.44, blue: 0.44))
                    channelPill(title: Loc.t("双耳 (L+R)", "Both (L+R)"), tag: 2, accent: Color(red: 0.40, green: 0.76, blue: 1.0))
                }
            }

            Divider().background(cardBorder)

            // 2. Frequency Selection Grid (9 bands)
            VStack(alignment: .leading, spacing: 8) {
                Text(Loc.t("2. 选择目标测试频点 (Hz)", "2. Select Target Frequency (Hz)"))
                    .font(.system(size: 12.5, weight: .semibold))

                let columns = [
                    GridItem(.flexible(), spacing: 8),
                    GridItem(.flexible(), spacing: 8),
                    GridItem(.flexible(), spacing: 8)
                ]
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(0..<9, id: \.self) { idx in
                        frequencyButton(index: idx)
                    }
                }
            }

            Divider().background(cardBorder)

            // 3. Threshold Slider
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(Loc.t("3. 调节测试音听阈 (dB HL)", "3. Adjust Hearing Threshold (dB HL)"))
                        .font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    Text("\(Int(currentThresholdDb.rounded())) dB HL")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundColor(Color(red: 0.30, green: 0.80, blue: 1.0))
                }

                Slider(value: $currentThresholdDb, in: 0...85, step: 1)
                    .onChange(of: currentThresholdDb) { newValue in
                        if toneGenerator.isPlaying {
                            toneGenerator.update(
                                frequencyHz: frequenciesHz[selectedFreqIndex],
                                dbHl: newValue,
                                channel: selectedChannel
                            )
                        }
                    }

                HStack {
                    Text("0 dB HL")
                    Spacer()
                    Text("25 dB HL")
                    Spacer()
                    Text("50 dB HL")
                    Spacer()
                    Text("85 dB HL")
                }
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.secondary)
            }

            // Tone Playback Button
            Button {
                if toneGenerator.isPlaying {
                    toneGenerator.stopSmoothly()
                } else {
                    toneGenerator.start(
                        frequencyHz: frequenciesHz[selectedFreqIndex],
                        dbHl: currentThresholdDb,
                        channel: selectedChannel
                    )
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: toneGenerator.isPlaying ? "stop.fill" : "play.fill")
                    Text(toneGenerator.isPlaying
                        ? Loc.t("停止测试纯音", "Stop Test Pure Tone")
                        : Loc.t("播放测试纯音", "Play Test Pure Tone"))
                        .font(.system(size: 13, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .foregroundColor(.white)
                .background(toneGenerator.isPlaying
                    ? Color(red: 0.88, green: 0.32, blue: 0.32)
                    : Color(red: 0.16, green: 0.72, blue: 0.44))
                .cornerRadius(8)
            }
            .buttonStyle(.plain)

            // Step -5 / +5 dB buttons
            HStack(spacing: 10) {
                Button {
                    currentThresholdDb = max(0.0, currentThresholdDb - 5.0)
                } label: {
                    Text(Loc.t("能听到 (-5 dB)", "Audible (-5 dB)"))
                        .font(.system(size: 12, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)

                Button {
                    currentThresholdDb = min(85.0, currentThresholdDb + 5.0)
                } label: {
                    Text(Loc.t("听不见 (+5 dB)", "Inaudible (+5 dB)"))
                        .font(.system(size: 12, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
            }

            // Record & Reset Buttons
            HStack(spacing: 10) {
                Button {
                    recordThresholdAndAdvance()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                        Text(Loc.t("记录当前频点听阈并下一频点", "Record & Next Frequency"))
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    resetBaseline()
                } label: {
                    Text(Loc.t("重置基线", "Reset Baseline"))
                        .font(.system(size: 12, weight: .medium))
                        .padding(.vertical, 7)
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.bordered)
            }

            if !recordedFlashMessage.isEmpty {
                Text(recordedFlashMessage)
                    .font(.system(size: 11))
                    .foregroundColor(Color(red: 0.36, green: 0.85, blue: 0.58))
            }
        }
        .padding(16)
        .background(cardBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(cardBorder, lineWidth: 1)
        )
        .cornerRadius(12)
    }

    private func channelPill(title: String, tag: Int, accent: Color) -> some View {
        let isSelected = selectedChannel == tag
        return Button {
            vm.settings.audiometry.selectedChannel = tag
            syncCurrentThresholdFromProfile()
            persistAudiometryProfile()
            if toneGenerator.isPlaying {
                toneGenerator.update(
                    frequencyHz: frequenciesHz[selectedFreqIndex],
                    dbHl: currentThresholdDb,
                    channel: tag
                )
            }
        } label: {
            Text(title)
                .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .foregroundColor(isSelected ? .white : .primary.opacity(0.85))
                .background(isSelected ? accent.opacity(0.85) : Color.white.opacity(vm.isLightAppearance ? 0.55 : 0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(isSelected ? accent : cardBorder, lineWidth: 1)
                )
                .cornerRadius(8)
        }
        .buttonStyle(.plain)
    }

    private func frequencyButton(index: Int) -> some View {
        let isSelected = selectedFreqIndex == index
        let freq = frequenciesHz[index]
        let label = formatFrequencyLabel(freq)
        let storedVal = storedThresholdForActiveChannel(at: index)

        return Button {
            vm.settings.audiometry.selectedFreqIndex = index
            syncCurrentThresholdFromProfile()
            persistAudiometryProfile()
            if toneGenerator.isPlaying {
                toneGenerator.update(
                    frequencyHz: freq,
                    dbHl: currentThresholdDb,
                    channel: selectedChannel
                )
            }
        } label: {
            VStack(spacing: 2) {
                Text(label)
                    .font(.system(size: 12, weight: isSelected ? .bold : .medium))
                Text("\(Int(storedVal.rounded())) dB")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(isSelected ? .white.opacity(0.9) : .secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .foregroundColor(isSelected ? .white : .primary)
            .background(
                isSelected
                    ? Color(red: 0.22, green: 0.56, blue: 0.98)
                    : Color.white.opacity(vm.isLightAppearance ? 0.55 : 0.06)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? Color(red: 0.38, green: 0.72, blue: 1.0) : cardBorder, lineWidth: 1)
            )
            .cornerRadius(8)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Right Panel (Audiogram + Golden Ear Score)

    private var rightAudiogramPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Audiogram Card
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(Loc.t("纯音听力图 (Audiogram)", "Pure-Tone Audiogram"))
                        .font(.system(size: 14, weight: .bold))

                    Spacer()

                    HStack(spacing: 16) {
                        HStack(spacing: 5) {
                            Circle()
                                .stroke(Color(red: 0.22, green: 0.78, blue: 0.98), lineWidth: 2)
                                .frame(width: 9, height: 9)
                            Text(Loc.t("左耳 (L)", "Left (L)"))
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        HStack(spacing: 5) {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(Color(red: 1.0, green: 0.42, blue: 0.42))
                            Text(Loc.t("右耳 (R)", "Right (R)"))
                                .font(.system(size: 11.5, weight: .medium))
                        }
                    }
                }

                audiogramCanvas
                    .frame(height: 270)
                    .background(Color.black.opacity(vm.isLightAppearance ? 0.05 : 0.28))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(cardBorder, lineWidth: 1)
                    )
                    .cornerRadius(10)
            }
            .padding(16)
            .background(cardBackground)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(cardBorder, lineWidth: 1)
            )
            .cornerRadius(12)

            // Golden Ear Score Card
            goldenEarScoreCard
        }
    }

    private var audiogramCanvas: some View {
        let leftVals = vm.settings.audiometry.leftThresholdsDbHl
        let rightVals = vm.settings.audiometry.rightThresholdsDbHl
        let activeIdx = selectedFreqIndex
        let freqs = frequenciesHz
        let isLight = vm.isLightAppearance

        return Canvas { context, size in
            let leftMargin: CGFloat = 44
            let rightMargin: CGFloat = 20
            let topMargin: CGFloat = 18
            let bottomMargin: CGFloat = 30
            let plotW = max(10, size.width - leftMargin - rightMargin)
            let plotH = max(10, size.height - topMargin - bottomMargin)

            func xPos(for index: Int) -> CGFloat {
                leftMargin + (CGFloat(index) / 8.0) * plotW
            }

            // Inverted vertical axis: 0 dB HL at top, 85 dB HL at bottom
            func yPos(for dbHl: Double) -> CGFloat {
                let clamped = min(max(dbHl, 0.0), 85.0)
                return topMargin + CGFloat(clamped / 85.0) * plotH
            }

            // 1. Normal Hearing shaded green zone (0..25 dB HL)
            let y0 = yPos(for: 0)
            let y25 = yPos(for: 25)
            let normalRect = CGRect(x: leftMargin, y: y0, width: plotW, height: y25 - y0)
            context.fill(Path(normalRect), with: .color(Color.green.opacity(isLight ? 0.12 : 0.14)))

            let normalLabel = Text(Loc.t("正常听域 (0–25 dB HL)", "Normal Hearing (0–25 dB HL)"))
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(Color.green.opacity(0.85))
            context.draw(normalLabel, at: CGPoint(x: leftMargin + 74, y: y0 + 11))

            // 2. Selected frequency column highlight
            let colW = plotW / 8.0
            let highlightX = max(leftMargin, xPos(for: activeIdx) - colW * 0.35)
            let highlightRight = min(leftMargin + plotW, xPos(for: activeIdx) + colW * 0.35)
            let colRect = CGRect(
                x: highlightX,
                y: topMargin,
                width: max(8, highlightRight - highlightX),
                height: plotH
            )
            context.fill(Path(colRect), with: .color(Color(red: 0.25, green: 0.65, blue: 1.0).opacity(0.12)))

            // 3. Horizontal grid lines & Y axis labels
            let yTicks: [Double] = [0, 15, 25, 40, 55, 70, 85]
            let gridColor = isLight ? Color.black.opacity(0.10) : Color.white.opacity(0.10)
            let labelColor = isLight ? Color.black.opacity(0.60) : Color.white.opacity(0.55)

            for db in yTicks {
                let y = yPos(for: db)
                var path = Path()
                path.move(to: CGPoint(x: leftMargin, y: y))
                path.addLine(to: CGPoint(x: leftMargin + plotW, y: y))
                context.stroke(path, with: .color(gridColor), lineWidth: db == 25 ? 1.2 : 0.8)

                let txt = Text("\(Int(db))")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(labelColor)
                context.draw(txt, at: CGPoint(x: leftMargin - 18, y: y))
            }

            // 4. Vertical grid lines & Frequency X axis labels
            for i in 0..<9 {
                let x = xPos(for: i)
                var path = Path()
                path.move(to: CGPoint(x: x, y: topMargin))
                path.addLine(to: CGPoint(x: x, y: topMargin + plotH))
                context.stroke(path, with: .color(i == activeIdx ? Color.cyan.opacity(0.45) : gridColor), lineWidth: i == activeIdx ? 1.2 : 0.8)

                let freqLabel = Text(formatCompactFrequency(freqs[i]))
                    .font(.system(size: 10, weight: i == activeIdx ? .bold : .regular, design: .monospaced))
                    .foregroundColor(i == activeIdx ? Color(red: 0.30, green: 0.82, blue: 1.0) : labelColor)
                context.draw(freqLabel, at: CGPoint(x: x, y: topMargin + plotH + 15))
            }

            // 5. Left Ear Curve (Cyan Circle O)
            let leftColor = Color(red: 0.22, green: 0.78, blue: 0.98)
            var leftLine = Path()
            for i in 0..<min(9, leftVals.count) {
                let pt = CGPoint(x: xPos(for: i), y: yPos(for: leftVals[i]))
                if i == 0 { leftLine.move(to: pt) } else { leftLine.addLine(to: pt) }
            }
            context.stroke(leftLine, with: .color(leftColor), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))

            // 6. Right Ear Curve (Coral-Red X)
            let rightColor = Color(red: 1.0, green: 0.42, blue: 0.42)
            var rightLine = Path()
            for i in 0..<min(9, rightVals.count) {
                let pt = CGPoint(x: xPos(for: i), y: yPos(for: rightVals[i]))
                if i == 0 { rightLine.move(to: pt) } else { rightLine.addLine(to: pt) }
            }
            context.stroke(rightLine, with: .color(rightColor), style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round, dash: [5, 3]))

            // 7. Markers: O for Left, X for Right
            for i in 0..<9 {
                if i < leftVals.count {
                    let pt = CGPoint(x: xPos(for: i), y: yPos(for: leftVals[i]))
                    let r: CGFloat = i == activeIdx ? 5.5 : 4.5
                    let circleRect = CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)
                    context.fill(Path(ellipseIn: circleRect), with: .color(Color.black.opacity(0.55)))
                    context.stroke(Path(ellipseIn: circleRect), with: .color(leftColor), lineWidth: 2.2)
                }
                if i < rightVals.count {
                    let pt = CGPoint(x: xPos(for: i), y: yPos(for: rightVals[i]))
                    let r: CGFloat = i == activeIdx ? 5.5 : 4.5
                    var xPath = Path()
                    xPath.move(to: CGPoint(x: pt.x - r, y: pt.y - r))
                    xPath.addLine(to: CGPoint(x: pt.x + r, y: pt.y + r))
                    xPath.move(to: CGPoint(x: pt.x + r, y: pt.y - r))
                    xPath.addLine(to: CGPoint(x: pt.x - r, y: pt.y + r))
                    context.stroke(xPath, with: .color(rightColor), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                }
            }
        }
    }

    private var goldenEarScoreCard: some View {
        let res = analysisResult
        let eqPreview = zip(eqLabels, res.recommendedBands10).map { label, db in
            String(format: "%@:%+.1f", label, db)
        }.joined(separator: "  ")

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(Loc.t("黄金听感评分", "Golden Ear Score"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.secondary)

                Spacer()

                Text(String(format: "(PTA L: %.1f / R: %.1f dB HL)", res.leftPtaDb, res.rightPtaDb))
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundColor(.secondary)
            }

            HStack(alignment: .lastTextBaseline, spacing: 12) {
                Text("\(res.goldenEarScore)")
                    .font(.system(size: 38, weight: .heavy, design: .rounded))
                    .foregroundColor(Color(red: 0.98, green: 0.66, blue: 0.16))

                Text("/ 100")
                    .font(.system(size: 14, weight: .semibold, design: .monospaced))
                    .foregroundColor(.secondary)

                Text(res.gradeLabel)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(Color(red: 1.0, green: 0.78, blue: 0.30))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(Color.orange.opacity(0.16))
                    .clipShape(Capsule())

                Spacer()
            }

            Text(res.summaryText)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider().background(cardBorder)

            VStack(alignment: .leading, spacing: 4) {
                Text(String(format: Loc.t("推荐均衡补偿预放: %+.1f dB (10段增益预览):", "Recommended Preamp: %+.1f dB (10-Band Preview):"), res.recommendedPreampDb))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Color(red: 0.36, green: 0.82, blue: 1.0))

                Text(eqPreview)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(.primary.opacity(0.86))
                    .textSelection(.enabled)
            }
        }
        .padding(16)
        .background(cardBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(cardBorder, lineWidth: 1)
        )
        .cornerRadius(12)
    }

    // MARK: - Helpers

    private func formatFrequencyLabel(_ hz: Double) -> String {
        if hz >= 1000 {
            let k = hz / 1000.0
            return k == floor(k) ? "\(Int(k)) kHz" : String(format: "%.1f kHz", k)
        }
        return "\(Int(hz)) Hz"
    }

    private func formatCompactFrequency(_ hz: Double) -> String {
        if hz >= 1000 {
            let k = hz / 1000.0
            return k == floor(k) ? "\(Int(k))k" : String(format: "%.1fk", k)
        }
        return "\(Int(hz))"
    }

    private func storedThresholdForActiveChannel(at idx: Int) -> Double {
        let left = vm.settings.audiometry.leftThresholdsDbHl
        let right = vm.settings.audiometry.rightThresholdsDbHl
        let safeIdx = min(max(idx, 0), 8)
        switch selectedChannel {
        case 0:
            return safeIdx < left.count ? left[safeIdx] : 15.0
        case 1:
            return safeIdx < right.count ? right[safeIdx] : 15.0
        default:
            let l = safeIdx < left.count ? left[safeIdx] : 15.0
            let r = safeIdx < right.count ? right[safeIdx] : 15.0
            return ((l + r) * 0.5).rounded()
        }
    }

    private func syncCurrentThresholdFromProfile() {
        currentThresholdDb = storedThresholdForActiveChannel(at: selectedFreqIndex)
    }

    private func recordThresholdAndAdvance() {
        let idx = selectedFreqIndex
        let val = min(max(currentThresholdDb.rounded(), 0.0), 85.0)
        if vm.settings.audiometry.leftThresholdsDbHl.count != 9 {
            vm.settings.audiometry.leftThresholdsDbHl = [Double](repeating: 15.0, count: 9)
        }
        if vm.settings.audiometry.rightThresholdsDbHl.count != 9 {
            vm.settings.audiometry.rightThresholdsDbHl = [Double](repeating: 15.0, count: 9)
        }

        if selectedChannel == 0 || selectedChannel == 2 {
            vm.settings.audiometry.leftThresholdsDbHl[idx] = val
        }
        if selectedChannel == 1 || selectedChannel == 2 {
            vm.settings.audiometry.rightThresholdsDbHl[idx] = val
        }

        let res = analysisResult
        vm.settings.audiometry.goldenEarScore = res.goldenEarScore
        vm.settings.audiometry.gradeLabel = res.gradeLabel
        vm.settings.audiometry.summaryText = res.summaryText
        vm.settings.audiometry.recommendedPreampDb = res.recommendedPreampDb
        vm.settings.audiometry.recommendedBands10 = res.recommendedBands10

        let nextIdx = (idx + 1) % 9
        vm.settings.audiometry.selectedFreqIndex = nextIdx
        syncCurrentThresholdFromProfile()
        persistAudiometryProfile()

        recordedFlashMessage = Loc.t(
            "已记录 \(formatFrequencyLabel(frequenciesHz[idx])) = \(Int(val)) dB HL，切换至 \(formatFrequencyLabel(frequenciesHz[nextIdx]))",
            "Recorded \(formatFrequencyLabel(frequenciesHz[idx])) = \(Int(val)) dB HL, switched to \(formatFrequencyLabel(frequenciesHz[nextIdx]))"
        )

        if toneGenerator.isPlaying {
            toneGenerator.update(
                frequencyHz: frequenciesHz[nextIdx],
                dbHl: currentThresholdDb,
                channel: selectedChannel
            )
        }
    }

    private func resetBaseline() {
        toneGenerator.stopSmoothly()
        vm.settings.audiometry.leftThresholdsDbHl = [Double](repeating: 15.0, count: 9)
        vm.settings.audiometry.rightThresholdsDbHl = [Double](repeating: 15.0, count: 9)
        vm.settings.audiometry.selectedFreqIndex = 3
        let res = analysisResult
        vm.settings.audiometry.goldenEarScore = res.goldenEarScore
        vm.settings.audiometry.gradeLabel = res.gradeLabel
        vm.settings.audiometry.summaryText = res.summaryText
        vm.settings.audiometry.recommendedPreampDb = res.recommendedPreampDb
        vm.settings.audiometry.recommendedBands10 = res.recommendedBands10
        syncCurrentThresholdFromProfile()
        persistAudiometryProfile()
        recordedFlashMessage = Loc.t("已重置为 15 dB HL 标准基线", "Reset to 15 dB HL baseline")
    }

    private func persistAudiometryProfile() {
        SettingsStore.shared.save(vm.settings)
    }
}
