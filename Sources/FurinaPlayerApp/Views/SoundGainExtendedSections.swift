import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension SoundGainProcessingView {

    // MARK: - 1. Sound Effects (22 ECHO Presets)

    static let soundEffectNames: [(Int32, String, String)] = [
        (0, "关闭 (直通)", "Flat / Bypass"),
        (1, "清晰人声", "Vocal Clarity"),
        (2, "深沉低音", "Deep Bass"),
        (3, "温暖柔和", "Warm & Smooth"),
        (4, "宽阔声场", "Wide Stage"),
        (5, "LiveHouse 现场", "LiveHouse"),
        (6, "音乐厅", "Concert Hall"),
        (7, "磁带质感", "Tape Saturation"),
        (8, "夜间舒适", "Late Night"),
        (9, "耳机自然声场", "Natural Headphone"),
        (10, "短回声", "Short Echo"),
        (11, "电子管质感", "Tube Warmth"),
        (12, "黑胶质感", "Vinyl Texture"),
        (13, "左右流动", "Stereo Flow"),
        (14, "齿音柔化", "De-Ess Smooth"),
        (15, "颤音律动", "Tremolo Groove"),
        (16, "相位扫频", "Phaser Sweep"),
        (17, "鼓点塑形", "Drum Punch"),
        (18, "镶边扫频", "Flanger Sweep"),
        (19, "电话音色", "Telephone"),
        (20, "复古数字", "Retro Digital"),
        (21, "自动哇音", "Auto-Wah"),
        (22, "金属调制", "Metallic Mod")
    ]

    var soundEffectsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                Toggle(Loc.t("启用音效渲染", "Enable Sound Effects"), isOn: Binding(
                    get: { vm.settings.dsp.soundEffectEnabled },
                    set: { vm.settings.dsp.soundEffectEnabled = $0; vm.saveAndSyncDsp() }
                ))
                .toggleStyle(.switch)
                .fixedSize(horizontal: true, vertical: false)

                Spacer()

                Text(Loc.t("混合强度", "Mix"))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                Slider(value: Binding(
                    get: { Double(vm.settings.dsp.soundEffectMix) },
                    set: { vm.settings.dsp.soundEffectMix = Float($0); vm.saveAndSyncDsp() }
                ), in: 0.0...1.5)
                .frame(width: 140)
                Text(String(format: "%.0f%%", vm.settings.dsp.soundEffectMix * 100))
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 44, alignment: .trailing)
            }
            .padding(14)
            .background(Color.white.opacity(0.05))
            .cornerRadius(12)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                ForEach(Self.soundEffectNames, id: \.0) { preset in
                    let isSelected = vm.settings.dsp.soundEffectPreset == preset.0
                    Button {
                        vm.settings.dsp.soundEffectPreset = preset.0
                        vm.settings.dsp.soundEffectEnabled = preset.0 != 0
                        vm.saveAndSyncDsp()
                    } label: {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(isSelected && vm.settings.dsp.soundEffectEnabled ? Color(red: 0.30, green: 0.80, blue: 1.0) : Color.white.opacity(0.18))
                                .frame(width: 7, height: 7)
                            Text(Loc.t(preset.1, preset.2))
                                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(isSelected ? Color(red: 0.22, green: 0.62, blue: 0.96).opacity(0.26) : Color.white.opacity(0.04))
                        .cornerRadius(9)
                        .overlay(
                            RoundedRectangle(cornerRadius: 9)
                                .stroke(isSelected ? Color(red: 0.35, green: 0.78, blue: 1.0).opacity(0.65) : Color.white.opacity(0.07), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 2. SRC Polyphase Oversampling (重点适配)

    var srcSection: some View {
        let inHz = Int(max(8000, vm.audioBridge.currentSampleRate))
        let outHz = Int(max(8000, vm.targetOutputSampleRate > 0 ? vm.targetOutputSampleRate : vm.audioBridge.currentSampleRate))
        let ratio = Double(outHz) / Double(inHz)
        let activeProf = vm.srcProfiles.first(where: { $0.id == (inHz < 50000 ? vm.settings.dsp.srcFilter1xIndex : vm.settings.dsp.srcFilterNxIndex) }) ?? vm.srcProfiles.first

        return VStack(alignment: .leading, spacing: 16) {
            // Top hero bar matching ECHO EchoSrcControlSurface
            HStack(spacing: 14) {
                Toggle(Loc.t("启用实时多相升频 (SRC)", "Enable Polyphase SRC Oversampling"), isOn: Binding(
                    get: { vm.settings.dsp.srcEnabled },
                    set: { vm.settings.dsp.srcEnabled = $0; vm.saveAndSyncDsp() }
                ))
                .toggleStyle(.switch)
                .fixedSize(horizontal: true, vertical: false)

                Spacer()

                Button(vm.settings.dsp.srcAbCompareBypass ? Loc.t("A/B: 线性基准对比中", "A/B: Linear Baseline") : Loc.t("A/B 盲听对比", "A/B Compare")) {
                    vm.settings.dsp.srcAbCompareBypass.toggle()
                    vm.saveAndSyncDsp()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(vm.settings.dsp.srcAbCompareBypass ? .orange : .blue)
            }
            .padding(14)
            .background(Color.white.opacity(0.05))
            .cornerRadius(12)

            // Rate readout + Multiplier ladder
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Loc.t("采样率链路", "SIGNAL RATE PATH"))
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.secondary)
                    HStack(spacing: 8) {
                        Text(String(format: "%.1f kHz", Double(inHz) / 1000.0))
                            .font(.system(size: 17, weight: .bold, design: .monospaced))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                        Text(String(format: "%.1f kHz", Double(outHz) / 1000.0))
                            .font(.system(size: 17, weight: .bold, design: .monospaced))
                            .foregroundColor(vm.srcActive ? (vm.isLightAppearance ? .accentColor : Color(red: 0.35, green: 0.85, blue: 1.0)) : .primary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Text(String(format: "×%.2g", ratio))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.blue.opacity(0.28))
                            .cornerRadius(4)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    Text(vm.srcActive ? Loc.t("Accelerate vDSP 多相级联运行中", "Active Cascade vDSP") : Loc.t("原生采样率直通 (Standby)", "Native Standby"))
                        .font(.system(size: 11))
                        .foregroundColor(vm.srcActive ? .green : .secondary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 6) {
                    Text(Loc.t("目标倍率 / 锁定采样率", "TARGET MULTIPLIER / RATE"))
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.secondary)
                    Picker("", selection: Binding(
                        get: { vm.settings.dsp.srcTargetSampleRate > 0 ? -vm.settings.dsp.srcTargetSampleRate : vm.settings.dsp.srcMultiplier },
                        set: { val in
                            if val < 0 {
                                vm.settings.dsp.srcTargetSampleRate = -val
                            } else {
                                vm.settings.dsp.srcTargetSampleRate = 0
                                vm.settings.dsp.srcMultiplier = val
                            }
                            vm.saveAndSyncDsp()
                        }
                    )) {
                        Text("1x").tag(Int32(1))
                        Text("2x").tag(Int32(2))
                        Text("4x").tag(Int32(4))
                        Text("8x").tag(Int32(8))
                        Text("96k").tag(Int32(-96000))
                        Text("192k").tag(Int32(-192000))
                        Text("384k").tag(Int32(-384000))
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 340)
                }
            }
            .padding(14)
            .background(Color.white.opacity(0.05))
            .cornerRadius(12)

            // Filter Response & Impulse Charts
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(Loc.t("FIR 滤波器幅频响应 (0 .. Nyquist)", "FIR Magnitude Response (0 .. Nyquist)"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.secondary)
                        Spacer()
                        Text(vm.srcIsMinPhase ? Loc.t("最小相位", "Minimum Phase") : Loc.t("线性相位", "Linear Phase"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(Color(red: 0.4, green: 0.85, blue: 1.0))
                    }
                    SrcFilterResponseCanvas(magDb: vm.srcCurveDb)
                        .frame(height: 125)
                }
                .padding(12)
                .background(Color.black.opacity(0.24))
                .cornerRadius(10)
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 6) {
                    Text(Loc.t("时域脉冲形态 (振铃分布)", "Time-Domain Impulse Shape"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)
                    SrcImpulseCanvas(impulse: vm.srcImpulse)
                        .frame(height: 125)
                }
                .padding(12)
                .background(Color.black.opacity(0.24))
                .cornerRadius(10)
                .frame(width: 240)
            }

            // Telemetry stats row
            HStack(spacing: 10) {
                metricBox(title: Loc.t("阻带抑制", "Stopband Atten"), value: String(format: "%.1f dB", vm.srcStopAttenDb))
                metricBox(title: Loc.t("通带纹波", "Passband Ripple"), value: String(format: "%.4f dB", vm.srcPassRippleDb))
                metricBox(title: Loc.t("群延迟", "Group Delay"), value: String(format: "%.2f ms", vm.srcGroupDelayMs))
                metricBox(title: Loc.t("级联抽头", "Stage Taps"), value: Loc.t("\(vm.srcAnalyzedTaps) 抽头", "\(vm.srcAnalyzedTaps) taps"))
            }

            // Filter Profile selectors & Quality/Dither
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Loc.t("1x 基频级滤波器 (<50kHz)", "1x Base Filter (<50kHz)")).font(.system(size: 11)).foregroundColor(.secondary)
                        Picker("", selection: Binding(
                            get: { vm.settings.dsp.srcFilter1xIndex },
                            set: { vm.settings.dsp.srcFilter1xIndex = $0; vm.saveAndSyncDsp() }
                        )) {
                            ForEach(vm.srcProfiles) { prof in
                                Text("\(prof.name) (\(prof.family))").tag(prof.id)
                            }
                        }
                        .labelsHidden()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Loc.t("Nx 倍频级滤波器 (>=50kHz)", "Nx Cascade Filter (>=50kHz)")).font(.system(size: 11)).foregroundColor(.secondary)
                        Picker("", selection: Binding(
                            get: { vm.settings.dsp.srcFilterNxIndex },
                            set: { vm.settings.dsp.srcFilterNxIndex = $0; vm.saveAndSyncDsp() }
                        )) {
                            ForEach(vm.srcProfiles) { prof in
                                Text("\(prof.name) (\(prof.family))").tag(prof.id)
                            }
                        }
                        .labelsHidden()
                    }
                }

                if let prof = activeProf {
                    Text(Self.localizedSrcDescription(for: prof))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }

                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Loc.t("质量档位", "Quality Tier")).font(.system(size: 11)).foregroundColor(.secondary)
                        Picker("", selection: Binding(
                            get: { vm.settings.dsp.srcQuality },
                            set: { vm.settings.dsp.srcQuality = $0; vm.saveAndSyncDsp() }
                        )) {
                            Text(Loc.t("透明", "Transparent")).tag(Int32(0))
                            Text(Loc.t("均衡", "Balanced")).tag(Int32(1))
                            Text(Loc.t("低延迟", "Low Latency")).tag(Int32(2))
                        }
                        .pickerStyle(.segmented)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Loc.t("抖动与噪声整形 (NS-5 / NS-9)", "Dither & Noise Shaping")).font(.system(size: 11)).foregroundColor(.secondary)
                        Picker("", selection: Binding(
                            get: { vm.settings.dsp.srcDitherMode },
                            set: { vm.settings.dsp.srcDitherMode = $0; vm.saveAndSyncDsp() }
                        )) {
                            Text(Loc.t("关闭", "Off")).tag(Int32(0))
                            Text("TPDF").tag(Int32(1))
                            Text("HP").tag(Int32(2))
                            Text("NS-5").tag(Int32(3))
                            Text("NS-9").tag(Int32(4))
                        }
                        .pickerStyle(.segmented)
                    }
                }
            }
            .padding(14)
            .background(Color.white.opacity(0.05))
            .cornerRadius(12)
        }
    }

    // MARK: - 3. DSP Conversion (SDM 1-bit / DoP, 重点适配)

    var sdmSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Toggle(Loc.t("启用 SDM 1-bit 调制器", "Enable SDM 1-bit Modulator"), isOn: Binding(
                    get: { vm.settings.dsp.sdmEnabled },
                    set: { vm.settings.dsp.sdmEnabled = $0; vm.saveAndSyncDsp() }
                ))
                .toggleStyle(.switch)
                .fixedSize(horizontal: true, vertical: false)

                Spacer()

                Toggle(Loc.t("DAC 实时试听 (PCM 模拟重放)", "Live PCM DAC Audition"), isOn: Binding(
                    get: { vm.settings.dsp.sdmLiveAudition },
                    set: { vm.settings.dsp.sdmLiveAudition = $0; if $0 { vm.settings.dsp.sdmEnabled = true }; vm.saveAndSyncDsp() }
                ))
                .toggleStyle(.switch)
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(14)
            .background(Color.white.opacity(0.05))
            .cornerRadius(12)

            // NTF Response Graph + Guard Telemetry
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(Loc.t("噪声整形传递函数 (20 Hz .. fs/2)", "NOISE TRANSFER FUNCTION (20 Hz .. fs/2)"))
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(vm.sdmProfileName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Color(red: 0.35, green: 0.85, blue: 1.0))
                }

                SdmNtfCanvas(ntfDb: vm.sdmNtfCurveDb, nativeRateHz: vm.sdmNativeRateHz, is512Band: vm.sdmIs512FsBand)
                    .frame(height: 150)

                HStack(spacing: 10) {
                    metricBox(title: Loc.t("原生比特率", "Native DSD Rate"), value: String(format: "%.2f MHz", vm.sdmNativeRateHz / 1_000_000.0))
                    metricBox(title: Loc.t("建议余量", "Headroom"), value: String(format: "-%.1f dB", vm.sdmRecommendedHeadroomDb))
                    metricBox(title: Loc.t("极点半径", "Pole Radius"), value: String(format: "%.4f", vm.sdmPoleRadius))
                    metricBox(title: Loc.t("稳定恢复", "Guard Recoveries"), value: "\(vm.sdmStabilityRecoveries)")
                }

                // Realtime CPU budget gauge (vs 0.80 admission line)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(Loc.t("实时调制预算占比 (0.80 准入线)", "Realtime Modulator Budget"))
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                        Spacer()
                        Text(String(format: "%.0f%%", vm.sdmRealtimeBudgetRatio * 100))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(vm.sdmRealtimeBudgetRatio > 0.8 ? .orange : .green)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.08))
                            Capsule()
                                .fill(vm.sdmRealtimeBudgetRatio > 0.8 ? Color.orange : Color(red: 0.25, green: 0.78, blue: 0.96))
                                .frame(width: geo.size.width * CGFloat(min(1.0, max(0.04, vm.sdmRealtimeBudgetRatio))))
                            Rectangle()
                                .fill(Color.red.opacity(0.8))
                                .frame(width: 2)
                                .offset(x: geo.size.width * 0.80)
                        }
                    }
                    .frame(height: 7)
                }
                .padding(.top, 4)
            }
            .padding(14)
            .background(Color.black.opacity(0.24))
            .cornerRadius(12)

            // SDM Config controls
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Loc.t("目标 DSD 倍率", "Target DSD Rate")).font(.system(size: 11)).foregroundColor(.secondary)
                        Picker("", selection: Binding(
                            get: { vm.settings.dsp.sdmTargetDsdRate },
                            set: { vm.settings.dsp.sdmTargetDsdRate = $0; vm.saveAndSyncDsp() }
                        )) {
                            Text("DSD64").tag(Int32(64))
                            Text("DSD128").tag(Int32(128))
                            Text("DSD256").tag(Int32(256))
                            Text("DSD512").tag(Int32(512))
                        }
                        .pickerStyle(.segmented)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Loc.t("量化前瞻算法 (ExtraLoop)", "Quantizer ExtraLoop")).font(.system(size: 11)).foregroundColor(.secondary)
                        Picker("", selection: Binding(
                            get: { vm.settings.dsp.sdmExtraLoopMode },
                            set: { vm.settings.dsp.sdmExtraLoopMode = $0; vm.saveAndSyncDsp() }
                        )) {
                            Text("Dither").tag(Int32(0))
                            Text("Extra (1-step)").tag(Int32(1))
                            Text("Horizon (2-step)").tag(Int32(2))
                        }
                        .pickerStyle(.segmented)
                    }
                }

                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Loc.t("SDM NTF 质量档案", "NTF Quality Profile")).font(.system(size: 11)).foregroundColor(.secondary)
                        Picker("", selection: Binding(
                            get: { vm.settings.dsp.sdmQualityProfile },
                            set: {
                                vm.settings.dsp.sdmQualityProfile = $0
                                vm.settings.dsp.sdmOrder = $0 == 0 ? 3 : ($0 == 1 ? 6 : ($0 == 3 ? 8 : 7))
                                vm.saveAndSyncDsp()
                            }
                        )) {
                            Text(Loc.t("NTF3 Safe (3阶)", "NTF3 Safe (3rd Order)")).tag(Int32(0))
                            Text(Loc.t("NTF6 HiFi (6阶)", "NTF6 HiFi (6th Order)")).tag(Int32(1))
                            Text(Loc.t("NTF7 Reference (7阶)", "NTF7 Reference (7th Order)")).tag(Int32(2))
                            Text(Loc.t("NTF8 Insane (8阶)", "NTF8 Insane (8th Order)")).tag(Int32(3))
                            Text(Loc.t("Adaptive (包络自适应)", "Adaptive (Envelope)")).tag(Int32(4))
                            Text("Adaptive Light").tag(Int32(5))
                            Text("Adaptive Super").tag(Int32(6))
                            Text(Loc.t("Reference EC (扩展补偿)", "Reference EC (Extended)")).tag(Int32(7))
                        }
                        .labelsHidden()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Loc.t("声底调音档案", "SDM Sound Profile")).font(.system(size: 11)).foregroundColor(.secondary)
                        Picker("", selection: Binding(
                            get: { vm.settings.dsp.sdmSoundProfile },
                            set: { vm.settings.dsp.sdmSoundProfile = $0; vm.saveAndSyncDsp() }
                        )) {
                            Text(Loc.t("Linear (线性相位)", "Linear (Linear Phase)")).tag(Int32(0))
                            Text(Loc.t("Transient (最小相位)", "Transient (Minimum Phase)")).tag(Int32(1))
                            Text("Smooth (Apodizing)").tag(Int32(2))
                            Text(Loc.t("Warm Vintage (模拟谐波)", "Warm Vintage (Harmonic)")).tag(Int32(3))
                            Text(Loc.t("Analog Direct (低延迟)", "Analog Direct (Low Latency)")).tag(Int32(4))
                        }
                        .labelsHidden()
                    }
                }

                HStack(spacing: 20) {
                    Toggle(Loc.t("DoP (0x05/0xFA) 标准封装", "DoP (0x05/0xFA) Framing"), isOn: Binding(
                        get: { vm.settings.dsp.sdmDopPassthrough },
                        set: { vm.settings.dsp.sdmDopPassthrough = $0; vm.saveAndSyncDsp() }
                    ))
                    Toggle(Loc.t("512+fs 100kHz 零点扩展", "512+fs 100kHz Zero Spread"), isOn: Binding(
                        get: { vm.settings.dsp.sdmDsd512PreMod },
                        set: { vm.settings.dsp.sdmDsd512PreMod = $0; vm.saveAndSyncDsp() }
                    ))
                }
                .font(.system(size: 12))
            }
            .padding(14)
            .background(Color.white.opacity(0.05))
            .cornerRadius(12)
        }
    }

    // MARK: - 4. Room Correction (Modes + Tilt + vDSP IR Convolution)

    var roomCorrectionSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Toggle(Loc.t("启用房间声学校正", "Enable Room Correction"), isOn: Binding(
                    get: { vm.settings.dsp.roomCorrectionEnabled },
                    set: { vm.settings.dsp.roomCorrectionEnabled = $0; vm.saveAndSyncDsp() }
                ))
                .toggleStyle(.switch)
                .fixedSize(horizontal: true, vertical: false)

                Spacer()

                Button(Loc.t("导入脉冲响应 (WAV / AIFF)", "Load Room IR (WAV / AIFF)")) {
                    let panel = NSOpenPanel()
                    panel.title = Loc.t("选择房间脉冲响应文件", "Select Room Impulse Response")
                    panel.prompt = Loc.t("导入", "Import")
                    panel.allowedContentTypes = [.wav, .aiff, .audio]
                    if panel.runModal() == .OK, let url = panel.url {
                        vm.loadRoomIR(from: url)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                if vm.roomIrLoaded || !vm.settings.dsp.roomIrName.isEmpty {
                    Button(Loc.t("卸载 IR", "Clear IR")) {
                        vm.clearRoomIR()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(14)
            .background(Color.white.opacity(0.05))
            .cornerRadius(12)

            if vm.roomIrLoaded || !vm.settings.dsp.roomIrName.isEmpty {
                HStack {
                    Image(systemName: "waveform.path.ecg")
                        .foregroundColor(.green)
                    Text(Loc.t("\(vm.settings.dsp.roomIrName) • \(vm.roomIrTaps) 抽头 (vDSP FIR 卷积)", "\(vm.settings.dsp.roomIrName) • \(vm.roomIrTaps) taps (vDSP FIR Convolution)"))
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    Toggle(Loc.t("启用卷积", "Enable IR"), isOn: Binding(
                        get: { vm.settings.dsp.roomIrEnabled },
                        set: { vm.settings.dsp.roomIrEnabled = $0; vm.saveAndSyncDsp() }
                    ))
                    .toggleStyle(.switch)
                }
                .padding(12)
                .background(Color.green.opacity(0.12))
                .cornerRadius(10)
            }

            EqCurveCanvas(curveDb: vm.roomCurveDb)
                .frame(height: 130)
                .padding(12)
                .background(Color.black.opacity(0.24))
                .cornerRadius(12)

            VStack(alignment: .leading, spacing: 10) {
                sliderRow(title: Loc.t("总电平微调 (Room Trim)", "Room Trim"), valueText: String(format: "%+.1f dB", vm.settings.dsp.roomTrimDb), value: Binding(get: { Double(vm.settings.dsp.roomTrimDb) }, set: { vm.settings.dsp.roomTrimDb = Float($0); vm.saveAndSyncDsp() }), range: -12...6)
                sliderRow(title: Loc.t("低频房间目标倾斜 (<120Hz)", "Low Tilt (<120Hz)"), valueText: String(format: "%+.1f dB", vm.settings.dsp.roomLowTiltDb), value: Binding(get: { Double(vm.settings.dsp.roomLowTiltDb) }, set: { vm.settings.dsp.roomLowTiltDb = Float($0); vm.saveAndSyncDsp() }), range: -12...12)
                sliderRow(title: Loc.t("高频空气衰减斜率 (>6kHz)", "High Tilt (>6kHz)"), valueText: String(format: "%+.1f dB", vm.settings.dsp.roomHighTiltDb), value: Binding(get: { Double(vm.settings.dsp.roomHighTiltDb) }, set: { vm.settings.dsp.roomHighTiltDb = Float($0); vm.saveAndSyncDsp() }), range: -12...12)
            }
            .padding(14)
            .background(Color.white.opacity(0.05))
            .cornerRadius(12)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(Loc.t("6 段驻波模态削峰滤波器 (30–800 Hz)", "6-Band Standing Wave Room Modes"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)
                    Spacer()
                    Button(Loc.t("归零驻波", "Reset Modes")) {
                        vm.settings.dsp.roomModeGainsDb = [Float](repeating: 0.0, count: 6)
                        vm.saveAndSyncDsp()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                ForEach(0..<6, id: \.self) { i in
                    HStack(spacing: 10) {
                        Text(String(format: "%.0f Hz", vm.settings.dsp.roomModeFreqs[i]))
                            .font(.system(size: 11, design: .monospaced))
                            .frame(width: 56, alignment: .leading)
                        Slider(value: Binding(
                            get: { Double(vm.settings.dsp.roomModeFreqs[i]) },
                            set: { vm.settings.dsp.roomModeFreqs[i] = Float($0); vm.saveAndSyncDsp() }
                        ), in: 30...800)
                        .frame(width: 110)

                        Text(String(format: "%+.1f dB", vm.settings.dsp.roomModeGainsDb[i]))
                            .font(.system(size: 11, design: .monospaced))
                            .frame(width: 58, alignment: .trailing)
                        Slider(value: Binding(
                            get: { Double(vm.settings.dsp.roomModeGainsDb[i]) },
                            set: { vm.settings.dsp.roomModeGainsDb[i] = Float($0); vm.saveAndSyncDsp() }
                        ), in: -18...12)

                        Text(String(format: "Q %.1f", vm.settings.dsp.roomModeQs[i]))
                            .font(.system(size: 10, design: .monospaced))
                            .frame(width: 42, alignment: .trailing)
                        Slider(value: Binding(
                            get: { Double(vm.settings.dsp.roomModeQs[i]) },
                            set: { vm.settings.dsp.roomModeQs[i] = Float($0); vm.saveAndSyncDsp() }
                        ), in: 0.5...12.0)
                        .frame(width: 70)
                    }
                }
            }
            .padding(14)
            .background(Color.white.opacity(0.05))
            .cornerRadius(12)
        }
    }

    // MARK: - 5. Virtual Soundstage

    var virtualStageSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Toggle(Loc.t("启用虚拟音箱声场 (Virtual Soundstage)", "Enable Virtual Soundstage"), isOn: Binding(
                        get: { vm.settings.dsp.virtualStageEnabled },
                        set: {
                            vm.settings.dsp.virtualStageEnabled = $0
                            if $0 { vm.settings.dsp.crossfeedEnabled = false }
                            vm.saveAndSyncDsp()
                        }
                    ))
                    .toggleStyle(.switch)
                    Spacer()
                    Text(Loc.t("与 Crossfeed 互斥自动接管", "Takes priority over Crossfeed"))
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                }

                sliderRow(title: Loc.t("声场推远度 (Strength)", "Stage Strength"), valueText: String(format: "%.0f%%", vm.settings.dsp.virtualStageStrength * 100), value: Binding(get: { Double(vm.settings.dsp.virtualStageStrength) }, set: { vm.settings.dsp.virtualStageStrength = Float($0); vm.saveAndSyncDsp() }), range: 0...1.0)
                sliderRow(title: Loc.t("虚拟音箱摆位角度 (Azimuth)", "Speaker Azimuth"), valueText: String(format: "%.0f°", vm.settings.dsp.virtualStageAzimuth), value: Binding(get: { Double(vm.settings.dsp.virtualStageAzimuth) }, set: { vm.settings.dsp.virtualStageAzimuth = Float($0); vm.saveAndSyncDsp() }), range: 15...75)
                sliderRow(title: Loc.t("早期空间反射 (Reflections)", "Early Reflections"), valueText: String(format: "%.0f%%", vm.settings.dsp.virtualStageReflection * 100), value: Binding(get: { Double(vm.settings.dsp.virtualStageReflection) }, set: { vm.settings.dsp.virtualStageReflection = Float($0); vm.saveAndSyncDsp() }), range: 0...1.0)

                Toggle(Loc.t("启用耳廓 HRTF 空间补偿 (SADIE II 频响塑形)", "Enable Pinna HRTF Shaping (SADIE II)"), isOn: Binding(
                    get: { vm.settings.dsp.virtualStageHrtf },
                    set: { vm.settings.dsp.virtualStageHrtf = $0; vm.saveAndSyncDsp() }
                ))
            }
            .padding(16)
            .background(Color.white.opacity(0.05))
            .cornerRadius(12)

            // Quick speaker layout presets
            HStack(spacing: 10) {
                Button(Loc.t("近场桌面 ±30°", "Nearfield ±30°")) {
                    vm.settings.dsp.virtualStageEnabled = true
                    vm.settings.dsp.crossfeedEnabled = false
                    vm.settings.dsp.virtualStageAzimuth = 30
                    vm.settings.dsp.virtualStageStrength = 0.45
                    vm.settings.dsp.virtualStageReflection = 0.65
                    vm.saveAndSyncDsp()
                }
                .buttonStyle(.bordered)
                Button(Loc.t("宽幕影院 ±55°", "Wide Cinema ±55°")) {
                    vm.settings.dsp.virtualStageEnabled = true
                    vm.settings.dsp.crossfeedEnabled = false
                    vm.settings.dsp.virtualStageAzimuth = 55
                    vm.settings.dsp.virtualStageStrength = 0.68
                    vm.settings.dsp.virtualStageReflection = 0.90
                    vm.saveAndSyncDsp()
                }
                .buttonStyle(.bordered)
                Button(Loc.t("Studio 监听 ±22°", "Studio Monitor ±22°")) {
                    vm.settings.dsp.virtualStageEnabled = true
                    vm.settings.dsp.crossfeedEnabled = false
                    vm.settings.dsp.virtualStageAzimuth = 22
                    vm.settings.dsp.virtualStageStrength = 0.30
                    vm.settings.dsp.virtualStageReflection = 0.35
                    vm.saveAndSyncDsp()
                }
                .buttonStyle(.bordered)
            }
        }
    }

    // MARK: - 6. Stereo Field & 2x2 Channel Matrix (Upgraded Spatial Section)

    var upgradedSpatialSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Stereo Field M/S Card
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Toggle(Loc.t("高级立体声场 (Mid/Side + Mono-Bass)", "Stereo Field (Mid/Side + Mono-Bass)"), isOn: Binding(
                        get: { vm.settings.dsp.stereoFieldEnabled },
                        set: { vm.settings.dsp.stereoFieldEnabled = $0; vm.saveAndSyncDsp() }
                    ))
                    .toggleStyle(.switch)
                    Spacer()
                    HStack(spacing: 6) {
                        stereoPresetBtn(Loc.t("单声道", "Mono"), width: 0.0, sideDb: -18.0)
                        stereoPresetBtn(Loc.t("收窄", "Narrow"), width: 0.65, sideDb: -2.0)
                        stereoPresetBtn(Loc.t("标准", "Neutral"), width: 1.0, sideDb: 0.0)
                        stereoPresetBtn(Loc.t("加宽", "Wide"), width: 1.4, sideDb: 2.0)
                        stereoPresetBtn(Loc.t("超宽", "Super"), width: 1.85, sideDb: 4.0)
                    }
                }

                sliderRow(title: Loc.t("声场宽度 (Stereo Width)", "Stereo Width"), valueText: String(format: "%.2fx", vm.settings.dsp.stereoWidth), value: Binding(get: { Double(vm.settings.dsp.stereoWidth) }, set: { vm.settings.dsp.stereoWidth = Float($0); vm.saveAndSyncDsp() }), range: 0...2.0)
                sliderRow(title: Loc.t("中央信号增益 (Mid Gain)", "Center / Mid Gain"), valueText: String(format: "%+.1f dB", vm.settings.dsp.stereoCenterGainDb), value: Binding(get: { Double(vm.settings.dsp.stereoCenterGainDb) }, set: { vm.settings.dsp.stereoCenterGainDb = Float($0); vm.saveAndSyncDsp() }), range: -18...12)
                sliderRow(title: Loc.t("两侧空间增益 (Side Gain)", "Side Gain"), valueText: String(format: "%+.1f dB", vm.settings.dsp.stereoSideGainDb), value: Binding(get: { Double(vm.settings.dsp.stereoSideGainDb) }, set: { vm.settings.dsp.stereoSideGainDb = Float($0); vm.saveAndSyncDsp() }), range: -18...12)
                sliderRow(title: Loc.t("低频单声道收束 (Mono Bass)", "Mono Bass Cutoff"), valueText: vm.settings.dsp.stereoMonoBassHz < 20 ? Loc.t("关闭", "Off") : String(format: "%.0f Hz", vm.settings.dsp.stereoMonoBassHz), value: Binding(get: { Double(vm.settings.dsp.stereoMonoBassHz) }, set: { vm.settings.dsp.stereoMonoBassHz = Float($0); vm.saveAndSyncDsp() }), range: 0...250)
            }
            .padding(16)
            .background(Color.white.opacity(0.05))
            .cornerRadius(12)

            // Crossfeed Card
            VStack(alignment: .leading, spacing: 12) {
                Toggle(Loc.t("Bauer 耳机交叉馈送 (Crossfeed)", "Bauer Headphone Crossfeed"), isOn: Binding(
                    get: { vm.settings.dsp.crossfeedEnabled },
                    set: {
                        vm.settings.dsp.crossfeedEnabled = $0
                        if $0 { vm.settings.dsp.virtualStageEnabled = false }
                        vm.saveAndSyncDsp()
                    }
                ))
                .toggleStyle(.switch)
                sliderRow(title: Loc.t("馈送量 (Feed Level)", "Feed Level"), valueText: String(format: "%.0f%%", vm.settings.dsp.crossfeedLevel * 100), value: Binding(get: { Double(vm.settings.dsp.crossfeedLevel) }, set: { vm.settings.dsp.crossfeedLevel = Float($0); vm.saveAndSyncDsp() }), range: 0...0.6)
                sliderRow(title: Loc.t("低通截止 (Cutoff)", "Cutoff"), valueText: String(format: "%.0f Hz", vm.settings.dsp.crossfeedCutoffHz), value: Binding(get: { Double(vm.settings.dsp.crossfeedCutoffHz) }, set: { vm.settings.dsp.crossfeedCutoffHz = Float($0); vm.saveAndSyncDsp() }), range: 300...1500)
            }
            .padding(16)
            .background(Color.white.opacity(0.05))
            .cornerRadius(12)

            // 2x2 Channel Matrix + Phase / Balance
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Toggle(Loc.t("2x2 声道路由矩阵 (Channel Matrix)", "2x2 Channel Matrix"), isOn: Binding(
                        get: { vm.settings.dsp.channelMatrixEnabled },
                        set: { vm.settings.dsp.channelMatrixEnabled = $0; vm.saveAndSyncDsp() }
                    ))
                    .toggleStyle(.switch)
                    Spacer()
                    Button(Loc.t("直通", "Identity")) {
                        vm.settings.dsp.matrixLL = 1; vm.settings.dsp.matrixRL = 0
                        vm.settings.dsp.matrixLR = 0; vm.settings.dsp.matrixRR = 1
                        vm.saveAndSyncDsp()
                    }.buttonStyle(.bordered).controlSize(.mini)
                    Button(Loc.t("单声道合并", "Mono Sum")) {
                        vm.settings.dsp.channelMatrixEnabled = true
                        vm.settings.dsp.matrixLL = 0.5; vm.settings.dsp.matrixRL = 0.5
                        vm.settings.dsp.matrixLR = 0.5; vm.settings.dsp.matrixRR = 0.5
                        vm.saveAndSyncDsp()
                    }.buttonStyle(.bordered).controlSize(.mini)
                    Button(Loc.t("左右互换", "Swap L/R")) {
                        vm.settings.dsp.channelMatrixEnabled = true
                        vm.settings.dsp.matrixLL = 0; vm.settings.dsp.matrixRL = 1
                        vm.settings.dsp.matrixLR = 1; vm.settings.dsp.matrixRR = 0
                        vm.saveAndSyncDsp()
                    }.buttonStyle(.bordered).controlSize(.mini)
                }

                HStack(spacing: 14) {
                    sliderRow(title: "L → L", valueText: String(format: "%+.2f", vm.settings.dsp.matrixLL), value: Binding(get: { Double(vm.settings.dsp.matrixLL) }, set: { vm.settings.dsp.matrixLL = Float($0); vm.saveAndSyncDsp() }), range: -1...1)
                    sliderRow(title: "R → L", valueText: String(format: "%+.2f", vm.settings.dsp.matrixRL), value: Binding(get: { Double(vm.settings.dsp.matrixRL) }, set: { vm.settings.dsp.matrixRL = Float($0); vm.saveAndSyncDsp() }), range: -1...1)
                }
                HStack(spacing: 14) {
                    sliderRow(title: "L → R", valueText: String(format: "%+.2f", vm.settings.dsp.matrixLR), value: Binding(get: { Double(vm.settings.dsp.matrixLR) }, set: { vm.settings.dsp.matrixLR = Float($0); vm.saveAndSyncDsp() }), range: -1...1)
                    sliderRow(title: "R → R", valueText: String(format: "%+.2f", vm.settings.dsp.matrixRR), value: Binding(get: { Double(vm.settings.dsp.matrixRR) }, set: { vm.settings.dsp.matrixRR = Float($0); vm.saveAndSyncDsp() }), range: -1...1)
                }

                Divider().background(Color.white.opacity(0.08))

                sliderRow(title: Loc.t("左右声道平衡 (Balance)", "Channel Balance"), valueText: String(format: "%+.2f", vm.settings.dsp.channelBalance), value: Binding(get: { Double(vm.settings.dsp.channelBalance) }, set: { vm.settings.dsp.channelBalance = Float($0); vm.saveAndSyncDsp() }), range: -1.0...1.0)
                HStack(spacing: 20) {
                    Toggle(Loc.t("左声道反相", "Invert Left Phase"), isOn: Binding(get: { vm.settings.dsp.invertPhaseLeft }, set: { vm.settings.dsp.invertPhaseLeft = $0; vm.saveAndSyncDsp() }))
                    Toggle(Loc.t("右声道反相", "Invert Right Phase"), isOn: Binding(get: { vm.settings.dsp.invertPhaseRight }, set: { vm.settings.dsp.invertPhaseRight = $0; vm.saveAndSyncDsp() }))
                    Toggle(Loc.t("快速声道互换", "Swap L/R"), isOn: Binding(get: { vm.settings.dsp.swapLeftRight }, set: { vm.settings.dsp.swapLeftRight = $0; vm.saveAndSyncDsp() }))
                }
                .font(.system(size: 12))
            }
            .padding(16)
            .background(Color.white.opacity(0.05))
            .cornerRadius(12)
        }
    }

    private func stereoPresetBtn(_ title: String, width: Float, sideDb: Float) -> some View {
        Button(title) {
            vm.settings.dsp.stereoFieldEnabled = true
            vm.settings.dsp.stereoWidth = width
            vm.settings.dsp.stereoSideGainDb = sideDb
            vm.saveAndSyncDsp()
        }
        .buttonStyle(.bordered)
        .controlSize(.mini)
    }

    private func metricBox(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 10)).foregroundColor(.secondary).lineLimit(1)
            Text(value).font(.system(size: 12.5, weight: .bold, design: .monospaced)).lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.05))
        .cornerRadius(8)
    }

    func sliderRow(title: String, valueText: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.system(size: 11)).foregroundColor(.secondary)
                Spacer()
                Text(valueText).font(.system(size: 11, design: .monospaced))
            }
            Slider(value: value, in: range).controlSize(.small)
        }
    }

    static func localizedSrcDescription(for profile: SrcProfileItem) -> String {
        let en: String
        switch profile.code {
        case "furinaplayer-gauss-long":
            en = "High-order Gaussian linear-phase filter with deep stopband attenuation and zero pre-ringing coloration (recommended)."
        case "furinaplayer-gauss-short":
            en = "Lightweight Gaussian linear-phase filter with low group delay and smooth, warm presentation."
        case "furinaplayer-gauss-xla":
            en = "Ultra-long high-order Gaussian linear-phase filter for smooth high-frequency extension."
        case "furinaplayer-hb":
            en = "Efficient polyphase half-band linear-phase filter ideal for 2x/4x/8x cascades."
        case "furinaplayer-sinc-m":
            en = "Medium-length Kaiser-window polyphase Sinc filter with low IMD and flat passband."
        case "furinaplayer-sinc-long":
            en = "Long Kaiser-window polyphase Sinc filter with strictly constant group delay."
        case "furinaplayer-sinc-xla":
            en = "Mastering-grade ultra-long Kaiser Sinc filter preserving full-bandwidth spatial air."
        case "furinaplayer-steep-short":
            en = "Short Blackman-Harris steep brickwall filter for low CPU overhead."
        case "furinaplayer-steep-long":
            en = "150 dB steep brickwall filter for deep suppression of ultrasonic imaging."
        case "furinaplayer-steep-xla":
            en = "Flagship ultra-long steep brickwall filter with an ultra-narrow transition band."
        case "furinaplayer-minring-lp":
            en = "Lightweight minimum-phase anti-ringing filter for crisp percussive and plucked attacks."
        case "furinaplayer-minring-mp":
            en = "Classic minimum-phase anti-ringing filter with zero pre-ringing and focused transients."
        case "furinaplayer-minring-extreme":
            en = "Extreme minimum-phase anti-ringing filter (beta=17) combining deep stopband with zero pre-ringing."
        case "furinaplayer-apod-fast":
            en = "Lightweight apodizing filter that softens harsh digital edges on early recordings."
        case "furinaplayer-apod-gauss":
            en = "Gaussian apodizing linear-phase filter eliminating brickwall harmonic glare."
        case "furinaplayer-apod-extreme":
            en = "Extreme minimum-phase apodizing filter that eliminates pre-ringing artifacts."
        default:
            return profile.description
        }
        return Loc.t(profile.description, en)
    }
}

// MARK: - SRC & SDM Visualization Canvases

struct SrcFilterResponseCanvas: View {
    let magDb: [Float]

    var body: some View {
        Canvas { context, size in
            guard magDb.count > 1 else { return }
            let minDb: CGFloat = -160.0
            let maxDb: CGFloat = 6.0
            let span = maxDb - minDb

            // Reference lines (0 dB, -40 dB, -80 dB, -120 dB)
            for refDb in [CGFloat(0), -40, -80, -120] {
                let y = (1.0 - (refDb - minDb) / span) * size.height
                var g = Path()
                g.move(to: CGPoint(x: 0, y: y))
                g.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(g, with: .color(.white.opacity(refDb == 0 ? 0.16 : 0.06)), lineWidth: 1)
            }

            // 0.5 Nyquist cutoff marker
            let halfX = size.width * 0.5
            var vLine = Path()
            vLine.move(to: CGPoint(x: halfX, y: 0))
            vLine.addLine(to: CGPoint(x: halfX, y: size.height))
            context.stroke(vLine, with: .color(.cyan.opacity(0.25)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))

            var line = Path()
            for i in 0..<magDb.count {
                let x = CGFloat(i) / CGFloat(magDb.count - 1) * size.width
                let clamped = CGFloat(min(max(magDb[i], Float(minDb)), Float(maxDb)))
                let y = (1.0 - (clamped - minDb) / span) * size.height
                if i == 0 { line.move(to: CGPoint(x: x, y: y)) }
                else { line.addLine(to: CGPoint(x: x, y: y)) }
            }
            context.stroke(line, with: .color(Color(red: 0.30, green: 0.85, blue: 1.0)), lineWidth: 2.0)
        }
    }
}

struct SrcImpulseCanvas: View {
    let impulse: [Float]

    var body: some View {
        Canvas { context, size in
            let midY = size.height * 0.65
            var axis = Path()
            axis.move(to: CGPoint(x: 0, y: midY))
            axis.addLine(to: CGPoint(x: size.width, y: midY))
            context.stroke(axis, with: .color(.white.opacity(0.14)), lineWidth: 1)

            guard impulse.count > 1 else { return }
            var path = Path()
            for i in 0..<impulse.count {
                let x = CGFloat(i) / CGFloat(impulse.count - 1) * size.width
                let y = midY - CGFloat(impulse[i]) * (size.height * 0.55)
                if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            context.stroke(path, with: .color(.green.opacity(0.9)), lineWidth: 1.6)
        }
    }
}

struct SdmNtfCanvas: View {
    let ntfDb: [Float]
    let nativeRateHz: Float
    let is512Band: Bool

    var body: some View {
        Canvas { context, size in
            let minDb: CGFloat = -160.0
            let maxDb: CGFloat = 10.0
            let span = maxDb - minDb
            let fMax = max(20000.0, Double(nativeRateHz) * 0.5)
            let basebandHz = is512Band ? 100000.0 : 20000.0
            let bbFrac = CGFloat(min(1.0, max(0.05, log10(basebandHz / 20.0) / log10(fMax / 20.0))))

            // Highlight PCM baseband shading (<= 20kHz or 100kHz)
            let bbRect = CGRect(x: 0, y: 0, width: size.width * bbFrac, height: size.height)
            context.fill(Path(bbRect), with: .color(Color(red: 0.22, green: 0.68, blue: 1.0).opacity(0.10)))

            for db in [CGFloat(0), -40, -80, -120, -150] {
                let y = (1.0 - (db - minDb) / span) * size.height
                var g = Path()
                g.move(to: CGPoint(x: 0, y: y))
                g.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(g, with: .color(.white.opacity(db == 0 ? 0.18 : 0.06)), lineWidth: 1)
            }

            guard ntfDb.count > 1 else { return }
            var line = Path()
            for i in 0..<ntfDb.count {
                let x = CGFloat(i) / CGFloat(ntfDb.count - 1) * size.width
                let clamped = CGFloat(min(max(ntfDb[i], Float(minDb)), Float(maxDb)))
                let y = (1.0 - (clamped - minDb) / span) * size.height
                if i == 0 { line.move(to: CGPoint(x: x, y: y)) }
                else { line.addLine(to: CGPoint(x: x, y: y)) }
            }
            context.stroke(line, with: .color(Color(red: 0.35, green: 0.88, blue: 0.68)), lineWidth: 2.2)
        }
    }
}
