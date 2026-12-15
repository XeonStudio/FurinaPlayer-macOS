import SwiftUI

enum SoundGainSection: String, CaseIterable, Identifiable {
    case soundEffects = "音效预设"
    case src = "升频 (SRC)"
    case sdm = "DSP 转换 (SDM)"
    case opra = "耳机校正 (OPRA)"
    case eq = "10 段参数 EQ"
    case deEsser = "去齿音 (De-Esser)"
    case multiband = "三段多段压缩"
    case compressor = "动态压缩器"
    case reverb = "Neoverb 空间混响"
    case room = "房间校正 (IR)"
    case virtualStage = "虚拟声场"
    case spatial = "立体声场与矩阵"
    case safety = "安全输出保护段"
    case plugins = "AUv3 / VST3 机架"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .soundEffects: return Loc.t("音效预设", "Sound Effects")
        case .src: return Loc.t("升频 (SRC)", "Upsampling (SRC)")
        case .sdm: return Loc.t("DSP 转换 (SDM)", "DSP Conversion (SDM)")
        case .opra: return Loc.t("耳机校正 (OPRA)", "Headphone EQ (OPRA)")
        case .eq: return Loc.t("10 段参数 EQ", "10-Band Parametric EQ")
        case .deEsser: return Loc.t("去齿音 (De-Esser)", "De-Esser")
        case .multiband: return Loc.t("三段多段压缩", "3-Band Multiband Comp")
        case .compressor: return Loc.t("动态压缩器", "Dynamic Compressor")
        case .reverb: return Loc.t("Neoverb 空间混响", "Neoverb Reverb")
        case .room: return Loc.t("房间校正 (IR)", "Room Correction (IR)")
        case .virtualStage: return Loc.t("虚拟声场", "Virtual Soundstage")
        case .spatial: return Loc.t("立体声场与矩阵", "Stereo Field & Matrix")
        case .safety: return Loc.t("安全输出保护段", "Safety Output Limiter")
        case .plugins: return Loc.t("AUv3 / VST3 机架", "AUv3 / VST3 Rack")
        }
    }
}

struct SoundGainProcessingView: View {
    @ObservedObject var vm: PlayerViewModel
    @ObservedObject var pluginHost: PluginHostManager
    @ObservedObject var telemetry: AudioMeterTelemetry
    @State private var opraSearch: String = ""
    @State private var opraFilterTab: Int = 0 // 0=All, 1=Favorites, 2=Recent
    @State private var neoverbEqAmount: Double = 100.0

    private var selectedSectionBinding: Binding<SoundGainSection> {
        Binding(
            get: { SoundGainSection(rawValue: vm.selectedDspSection) ?? .eq },
            set: { vm.selectedDspSection = $0.rawValue }
        )
    }

    private var selectedSection: SoundGainSection {
        get { SoundGainSection(rawValue: vm.selectedDspSection) ?? .eq }
    }

    private let bandLabels = ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]

    init(vm: PlayerViewModel) {
        self.vm = vm
        self.pluginHost = vm.pluginHost
        self.telemetry = vm.telemetry
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top ECHO-style telemetry & status header
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Loc.t("声音增益与处理", "Sound Gain & Processing"))
                        .font(.system(size: 20, weight: .bold))
                    Text(Loc.t("实时无锁浮点信号链 • Accelerate vDSP", "Lock-Free DSP Chain • Accelerate vDSP"))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                statusPill(
                    title: Loc.t("处理激活", "Active"),
                    isActive: vm.dspActive,
                    activeColor: Color(red: 0.22, green: 0.72, blue: 1.0)
                )
                statusPill(
                    title: Loc.t("削波预警", "Clipping Risk"),
                    isActive: vm.clippingRisk,
                    activeColor: .orange
                )
                statusPill(
                    title: Loc.t("限幅保护", "Limiter Protecting"),
                    isActive: vm.limiterProtecting,
                    activeColor: .green
                )

                Text(String(format: "%.1f LUFS | %+.2f", vm.momentaryLufs, vm.phaseCorrelation))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.06))
                    .cornerRadius(6)
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 14)

            Divider().background(Color.white.opacity(0.08))

            // Dual-pane ECHO workbench: Left Reorderable Signal Chain + Right Focused Editor
            HStack(spacing: 0) {
                signalChainSidebar
                    .frame(width: 248)

                Divider().background(Color.white.opacity(0.08))

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        switch selectedSection {
                        case .soundEffects: soundEffectsSection
                        case .src: srcSection
                        case .sdm: sdmSection
                        case .eq: ParametricEqWorkbench(vm: vm)
                        case .opra: OpraHeadphoneWorkbench(vm: vm, catalog: vm.opraCatalog)
                        case .deEsser: deEsserSection
                        case .multiband: multibandSection
                        case .compressor: compressorSection
                        case .reverb: reverbSection
                        case .room: roomCorrectionSection
                        case .virtualStage: virtualStageSection
                        case .spatial: upgradedSpatialSection
                        case .safety: safetySection
                        case .plugins: pluginRackSection
                        }
                    }
                    .padding(24)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func statusPill(title: String, isActive: Bool, activeColor: Color) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(isActive ? activeColor : Color.gray.opacity(0.4))
                .frame(width: 6, height: 6)
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(isActive ? .white : .secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(isActive ? activeColor.opacity(0.22) : Color.white.opacity(0.05))
        .cornerRadius(6)
    }

    private var signalChainSidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(Loc.t("重采样、转换与音效", "CONVERSION & EFFECTS"))
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.top, 2)

                staticChainNode(section: .soundEffects, icon: "wand.and.stars", title: SoundGainSection.soundEffects.localizedTitle, enabled: vm.settings.dsp.soundEffectEnabled && vm.settings.dsp.soundEffectPreset != 0)
                staticChainNode(section: .src, icon: "waveform.path.ecg", title: SoundGainSection.src.localizedTitle, enabled: vm.settings.dsp.srcEnabled)
                staticChainNode(section: .sdm, icon: "cpu", title: SoundGainSection.sdm.localizedTitle, enabled: vm.settings.dsp.sdmEnabled)

                Divider().background(Color.white.opacity(0.08)).padding(.vertical, 4)

                HStack {
                    Text(Loc.t("信号链编排", "SIGNAL CHAIN"))
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.secondary)
                    Spacer()
                    Button(Loc.t("默认", "Reset")) {
                        vm.resetDspModuleOrder()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10))
                    .foregroundColor(Color(red: 0.4, green: 0.78, blue: 1.0))
                    .help(Loc.t("恢复默认信号链顺序", "Reset signal chain to default order"))
                }
                .padding(.horizontal, 6)
                .padding(.top, 2)

                ForEach(Array(vm.settings.dsp.moduleOrder.enumerated()), id: \.offset) { idx, moduleId in
                    let info = moduleInfo(for: moduleId)
                    reorderableChainNode(
                        index: idx,
                        total: vm.settings.dsp.moduleOrder.count,
                        section: info.section,
                        icon: info.icon,
                        title: info.title,
                        enabled: info.enabled
                    )
                }

                Divider().background(Color.white.opacity(0.08)).padding(.vertical, 4)

                Text(Loc.t("声场、房间与输出段", "ROOM, SPATIAL & OUTPUT"))
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 6)

                staticChainNode(section: .room, icon: "house.and.flag", title: SoundGainSection.room.localizedTitle, enabled: vm.settings.dsp.roomCorrectionEnabled)
                staticChainNode(section: .virtualStage, icon: "hifispeaker.2", title: SoundGainSection.virtualStage.localizedTitle, enabled: vm.settings.dsp.virtualStageEnabled)
                staticChainNode(section: .spatial, icon: "dot.radiowaves.left.and.right", title: SoundGainSection.spatial.localizedTitle, enabled: vm.settings.dsp.crossfeedEnabled || vm.settings.dsp.stereoWidthEnabled || vm.settings.dsp.stereoFieldEnabled || vm.settings.dsp.channelMatrixEnabled || vm.settings.dsp.channelBalance != 0)
                staticChainNode(section: .safety, icon: "shield.checkered", title: SoundGainSection.safety.localizedTitle, enabled: vm.settings.dsp.headroomEnabled || vm.settings.dsp.limiterEnabled)
                staticChainNode(section: .plugins, icon: "puzzlepiece.extension", title: SoundGainSection.plugins.localizedTitle, enabled: !pluginHost.rackPlugins.isEmpty)
            }
            .padding(12)
        }
        .background(Color.white.opacity(0.02))
    }

    private func moduleInfo(for id: Int32) -> (section: SoundGainSection, icon: String, title: String, enabled: Bool) {
        switch id {
        case 0: return (.opra, "headphones", SoundGainSection.opra.localizedTitle, vm.settings.dsp.opraEnabled)
        case 1: return (.eq, "slider.vertical.3", SoundGainSection.eq.localizedTitle, vm.settings.dsp.eqEnabled)
        case 2: return (.deEsser, "waveform.badge.minus", SoundGainSection.deEsser.localizedTitle, vm.settings.dsp.deEsserEnabled)
        case 3: return (.multiband, "rectangle.split.3x1", SoundGainSection.multiband.localizedTitle, vm.settings.dsp.multibandEnabled)
        case 4: return (.compressor, "gauge.medium", SoundGainSection.compressor.localizedTitle, vm.settings.dsp.compressorEnabled)
        default: return (.reverb, "sparkles", SoundGainSection.reverb.localizedTitle, vm.settings.dsp.reverbEnabled)
        }
    }

    private func reorderableChainNode(index: Int, total: Int, section: SoundGainSection, icon: String, title: String, enabled: Bool) -> some View {
        let selected = selectedSection == section
        let neutralTint: Color = vm.isLightAppearance ? .black : .white
        let nodeBg = neutralTint.opacity(selected ? 0.085 : 0.03)
        let nodeStroke = selected ? Color(red: 0.35, green: 0.72, blue: 1.0).opacity(0.45) : neutralTint.opacity(0.06)
        return HStack(spacing: 4) {
            Button {
                vm.selectedDspSection = section.rawValue
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: icon)
                        .font(.system(size: 12))
                        .foregroundColor(enabled ? Color(red: 0.35, green: 0.82, blue: 1.0) : .secondary)
                        .frame(width: 16)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title)
                            .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                        Text(enabled ? Loc.t("已启用", "Active") : Loc.t("旁路", "Bypassed"))
                            .font(.system(size: 9.5))
                            .foregroundColor(enabled ? Color.green.opacity(0.85) : .secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 10)
                .padding(.trailing, 4)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            VStack(spacing: 2) {
                Button {
                    vm.moveDspModule(fromIndex: index, direction: -1)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 8.5, weight: .semibold))
                        .frame(width: 20, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(index == 0)
                .opacity(index == 0 ? 0.25 : 0.75)
                .help(Loc.t("上移模块", "Move Module Up"))

                Button {
                    vm.moveDspModule(fromIndex: index, direction: 1)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .frame(width: 20, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(index == total - 1)
                .opacity(index == total - 1 ? 0.25 : 0.75)
                .help(Loc.t("下移模块", "Move Module Down"))
            }
            .padding(.trailing, 6)
        }
        .background(nodeBg)
        .cornerRadius(9)
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(nodeStroke, lineWidth: 1)
        )
    }

    private func staticChainNode(section: SoundGainSection, icon: String, title: String, enabled: Bool) -> some View {
        let selected = selectedSection == section
        let neutralTint: Color = vm.isLightAppearance ? .black : .white
        let nodeBg = neutralTint.opacity(selected ? 0.085 : 0.03)
        let nodeStroke = selected ? Color(red: 0.35, green: 0.72, blue: 1.0).opacity(0.45) : neutralTint.opacity(0.06)
        return Button {
            vm.selectedDspSection = section.rawValue
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundColor(enabled ? Color(red: 0.35, green: 0.82, blue: 1.0) : .secondary)
                    .frame(width: 16)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text(enabled ? Loc.t("已启用", "Active") : Loc.t("旁路", "Bypassed"))
                        .font(.system(size: 9.5))
                        .foregroundColor(enabled ? Color.green.opacity(0.85) : .secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(nodeBg)
            .cornerRadius(9)
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(nodeStroke, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var deEsserSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(Loc.t("启用齿音消除器 (De-Esser)", "Enable De-Esser"), isOn: Binding(
                get: { vm.settings.dsp.deEsserEnabled },
                set: { vm.settings.dsp.deEsserEnabled = $0; vm.saveAndSyncDsp() }
            ))
            .toggleStyle(.switch)

            sliderRow(title: Loc.t("中心频点", "Center Frequency"), valueText: String(format: "%.0f Hz", vm.settings.dsp.deEsserFreqHz), value: Binding(get: { Double(vm.settings.dsp.deEsserFreqHz) }, set: { vm.settings.dsp.deEsserFreqHz = Float($0); vm.saveAndSyncDsp() }), range: 3500...10000)
            sliderRow(title: Loc.t("触发阈值", "Threshold"), valueText: String(format: "%.1f dB", vm.settings.dsp.deEsserThresholdDb), value: Binding(get: { Double(vm.settings.dsp.deEsserThresholdDb) }, set: { vm.settings.dsp.deEsserThresholdDb = Float($0); vm.saveAndSyncDsp() }), range: -42...0)
            sliderRow(title: Loc.t("衰减强度", "Reduction Amount"), valueText: String(format: "%.0f%%", vm.settings.dsp.deEsserAmount * 100), value: Binding(get: { Double(vm.settings.dsp.deEsserAmount) }, set: { vm.settings.dsp.deEsserAmount = Float($0); vm.saveAndSyncDsp() }), range: 0...1.0)
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .cornerRadius(12)
    }

    private var multibandSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(Loc.t("启用三段多段动态压缩 (250Hz / 3.5kHz)", "Enable 3-Band Multiband Compressor"), isOn: Binding(
                get: { vm.settings.dsp.multibandEnabled },
                set: { vm.settings.dsp.multibandEnabled = $0; vm.saveAndSyncDsp() }
            ))
            .toggleStyle(.switch)

            sliderRow(title: Loc.t("触发阈值", "Threshold"), valueText: String(format: "%.1f dB", vm.settings.dsp.multibandThresholdDb), value: Binding(get: { Double(vm.settings.dsp.multibandThresholdDb) }, set: { vm.settings.dsp.multibandThresholdDb = Float($0); vm.saveAndSyncDsp() }), range: -42...0)
            sliderRow(title: Loc.t("压缩比", "Ratio"), valueText: String(format: "%.1f:1", vm.settings.dsp.multibandRatio), value: Binding(get: { Double(vm.settings.dsp.multibandRatio) }, set: { vm.settings.dsp.multibandRatio = Float($0); vm.saveAndSyncDsp() }), range: 1...10)
            sliderRow(title: Loc.t("低频段增益 (<250Hz)", "Low Band Gain"), valueText: String(format: "%+.1f dB", vm.settings.dsp.multibandLowGainDb), value: Binding(get: { Double(vm.settings.dsp.multibandLowGainDb) }, set: { vm.settings.dsp.multibandLowGainDb = Float($0); vm.saveAndSyncDsp() }), range: -12...12)
            sliderRow(title: Loc.t("中频段增益 (250Hz-3.5kHz)", "Mid Band Gain"), valueText: String(format: "%+.1f dB", vm.settings.dsp.multibandMidGainDb), value: Binding(get: { Double(vm.settings.dsp.multibandMidGainDb) }, set: { vm.settings.dsp.multibandMidGainDb = Float($0); vm.saveAndSyncDsp() }), range: -12...12)
            sliderRow(title: Loc.t("高频段增益 (>3.5kHz)", "High Band Gain"), valueText: String(format: "%+.1f dB", vm.settings.dsp.multibandHighGainDb), value: Binding(get: { Double(vm.settings.dsp.multibandHighGainDb) }, set: { vm.settings.dsp.multibandHighGainDb = Float($0); vm.saveAndSyncDsp() }), range: -12...12)
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .cornerRadius(12)
    }

    private var compressorSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(Loc.t("动态压缩器 (Compressor)", "Dynamics Compressor"), isOn: Binding(
                get: { vm.settings.dsp.compressorEnabled },
                set: { vm.settings.dsp.compressorEnabled = $0; vm.saveAndSyncDsp() }
            ))
            .toggleStyle(.switch)

            sliderRow(title: Loc.t("触发阈值", "Threshold"), valueText: String(format: "%.1f dB", vm.settings.dsp.compThresholdDb), value: Binding(get: { Double(vm.settings.dsp.compThresholdDb) }, set: { vm.settings.dsp.compThresholdDb = Float($0); vm.saveAndSyncDsp() }), range: -48...0)
            sliderRow(title: Loc.t("压缩比", "Ratio"), valueText: String(format: "%.1f:1", vm.settings.dsp.compRatio), value: Binding(get: { Double(vm.settings.dsp.compRatio) }, set: { vm.settings.dsp.compRatio = Float($0); vm.saveAndSyncDsp() }), range: 1...12)
            sliderRow(title: Loc.t("释放时间", "Release"), valueText: String(format: "%.0f ms", vm.settings.dsp.compReleaseMs), value: Binding(get: { Double(vm.settings.dsp.compReleaseMs) }, set: { vm.settings.dsp.compReleaseMs = Float($0); vm.saveAndSyncDsp() }), range: 20...500)
            sliderRow(title: Loc.t("补偿增益", "Makeup Gain"), valueText: String(format: "%+.1f dB", vm.settings.dsp.compMakeupDb), value: Binding(get: { Double(vm.settings.dsp.compMakeupDb) }, set: { vm.settings.dsp.compMakeupDb = Float($0); vm.saveAndSyncDsp() }), range: -6...12)
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .cornerRadius(12)
    }

    private var neoverbBinding: Binding<NeoverbUiParams> {
        Binding(
            get: { Self.toNeoverbUiParams(vm.settings.dsp.neoverb, eqAmount: neoverbEqAmount) },
            set: { newVal in
                var updated = vm.settings.dsp.neoverb
                Self.applyNeoverbUiParams(newVal, to: &updated)
                vm.settings.dsp.neoverb = updated
                vm.settings.dsp.reverbEnabled = newVal.enabled
                neoverbEqAmount = newVal.eqAmount
                vm.saveAndSyncDsp()
            }
        )
    }

    private var reverbSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Menu {
                    ForEach(NeoverbPresetCatalog.presets) { preset in
                        Button {
                            let keepEnabled = vm.settings.dsp.neoverb.enabled
                            var model = preset.model
                            model.enabled = keepEnabled
                            vm.settings.dsp.neoverb = model
                            vm.settings.dsp.reverbEnabled = keepEnabled
                            vm.saveAndSyncDsp()
                        } label: {
                            HStack {
                                Text("\(FurinaNeoverbModel.localizedPresetName(for: preset.name)) [\(preset.category)]")
                                if vm.settings.dsp.neoverb.presetName == preset.name {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Label(Loc.t("Neoverb 预设目录 (\(NeoverbPresetCatalog.presets.count))", "Catalog (\(NeoverbPresetCatalog.presets.count))"), systemImage: "sparkles")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.07))
                        .cornerRadius(7)
                }
                .menuStyle(.borderlessButton)
                .help(Loc.t("选择 Neoverb 空间混响预设", "Select a Neoverb preset"))

                Button {
                    vm.settings.dsp.neoverb = NeoverbPresetCatalog.runAutoCut(
                        spectrum64: vm.spectrumBins,
                        current: vm.settings.dsp.neoverb
                    )
                    vm.saveAndSyncDsp()
                } label: {
                    Label(Loc.t("Auto Cut (频谱削减)", "Auto Cut (Spectrum)"), systemImage: "scissors")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(Loc.t("根据当前频谱自动修剪混响共鸣频段", "Automatically trim muddy reverb frequencies from live spectrum"))

                Button {
                    vm.settings.dsp.neoverb = NeoverbPresetCatalog.runUnmask(
                        spectrum64: vm.spectrumBins,
                        current: vm.settings.dsp.neoverb
                    )
                    vm.saveAndSyncDsp()
                } label: {
                    Label(Loc.t("Unmask (动态避让)", "Unmask (Spectrum)"), systemImage: "waveform.path.ecg")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(Loc.t("根据当前频谱动态避让干声主频段", "Dynamically unmask dry signal frequencies"))

                Spacer()

                Text(vm.settings.dsp.neoverb.enabled ? Loc.t("Neoverb 引擎运行中", "Neoverb Active") : Loc.t("Neoverb 已旁路", "Neoverb Bypassed"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(vm.settings.dsp.neoverb.enabled ? Color(red: 0.42, green: 0.80, blue: 0.98) : .secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.04))
            .cornerRadius(10)

            NeoverbWorkbenchView(
                params: neoverbBinding,
                onReset: {
                    var fresh = FurinaNeoverbModel()
                    fresh.enabled = true
                    vm.settings.dsp.neoverb = fresh
                    vm.settings.dsp.reverbEnabled = true
                    neoverbEqAmount = 100.0
                    vm.saveAndSyncDsp()
                },
                onPresetApplied: { preset in
                    if let catalogMatch = NeoverbPresetCatalog.presets.first(where: { $0.name == preset.name || $0.id == preset.id }) {
                        vm.settings.dsp.neoverb.plateHiLoBalance = catalogMatch.model.plateHiLoBalance
                        vm.settings.dsp.neoverb.hallHiLoBalance = catalogMatch.model.hallHiLoBalance
                        vm.saveAndSyncDsp()
                    }
                }
            )
        }
    }

    private static func eqShape(from filterType: Int32) -> NeoverbEqShape {
        switch filterType {
        case 1: return .lowShelf
        case 2: return .highShelf
        case 3: return .lowPass
        case 4: return .highPass
        default: return .bell
        }
    }

    private static func filterType(from shape: NeoverbEqShape) -> Int32 {
        switch shape {
        case .bell: return 0
        case .lowShelf: return 1
        case .highShelf: return 2
        case .lowPass: return 3
        case .highPass: return 4
        }
    }

    private static func toNeoverbUiBands(_ bands: [ParametricEqBandModel], fallback: [NeoverbEqBandParams]) -> [NeoverbEqBandParams] {
        guard bands.count == 3 else { return fallback }
        return bands.enumerated().map { idx, b in
            NeoverbEqBandParams(
                id: idx,
                enabled: b.enabled,
                shape: eqShape(from: b.filterType),
                freqHz: Double(b.freqHz),
                gainDb: Double(b.gainDb),
                q: Double(b.q)
            )
        }
    }

    private static func toModelBands(_ bands: [NeoverbEqBandParams]) -> [ParametricEqBandModel] {
        bands.prefix(3).map { b in
            ParametricEqBandModel(
                enabled: b.enabled,
                filterType: filterType(from: b.shape),
                freqHz: Float(b.freqHz),
                gainDb: Float(b.gainDb),
                q: Float(b.q),
                scope: 0
            )
        }
    }

    private static func toNeoverbUiParams(_ nv: FurinaNeoverbModel, eqAmount: Double) -> NeoverbUiParams {
        let plateFlavor: NeoverbTail1Flavor = nv.plateType == 1 ? .room : (nv.plateType == 2 ? .mediumChamber : .plate)
        let hallFlavor: NeoverbTail2Flavor = nv.hallType == 1 ? .largeChamber : .hall
        return NeoverbUiParams(
            enabled: nv.enabled,
            presetName: nv.presetName,
            blendX: Double(nv.blendX),
            blendY: Double(nv.blendY),
            reflectionsSpace: Double(nv.reflectionsSpace),
            reflectionsTimeMs: Double(nv.reflectionsTimeMs),
            reflectionsSize: Double(nv.reflectionsSize),
            reflectionsDiffusion: Double(nv.reflectionsDiffusion),
            reflectionsAngle: Double(nv.reflectionsAngle),
            reflectionsLowpassHz: Double(nv.reflectionsLowpassHz),
            plateFlavor: plateFlavor,
            plateSpaceSec: Double(nv.plateSpace),
            plateTempoSync: nv.plateSyncEnabled,
            plateTimeSec: Double(nv.plateSpace),
            plateSize: Double(nv.plateSize),
            plateDiffusion: Double(nv.plateDiffusion),
            plateAttack: Double(nv.plateAttackPct),
            plateCrossoverHz: Double(nv.plateCrossoverHz),
            plateDampingHz: Double(nv.plateDampingHz),
            hallFlavor: hallFlavor,
            hallSpaceSec: Double(nv.hallSpace),
            hallTempoSync: nv.hallSyncEnabled,
            hallTimeSec: Double(nv.hallSpace),
            hallSize: Double(nv.hallSize),
            hallDiffusion: Double(nv.hallDiffusion),
            hallAttack: Double(nv.hallAttackPct),
            hallCrossoverHz: Double(nv.hallCrossoverHz),
            hallDampingHz: Double(nv.hallDampingHz),
            modMode: nv.modMode == 1 ? .random : .sine,
            modRateHz: Double(nv.modRateHz),
            modDepth: Double(nv.modDepthPct),
            preDelayMs: Double(nv.preDelayMs),
            smooth: Double(nv.smoothPct),
            dryWet: Double(nv.dryWetPct),
            outputLevelDb: Double(nv.levelDb),
            preEqEnabled: nv.preEqEnabled,
            reverbEqEnabled: nv.reverbEqEnabled,
            preEqBands: toNeoverbUiBands(nv.preEqBands, fallback: NeoverbEqBandParams.defaultPreEqBands),
            reverbEqBands: toNeoverbUiBands(nv.reverbEqBands, fallback: NeoverbEqBandParams.defaultReverbEqBands),
            eqAmount: eqAmount,
            unmaskEnabled: nv.unmaskEnabled
        )
    }

    private static func applyNeoverbUiParams(_ ui: NeoverbUiParams, to nv: inout FurinaNeoverbModel) {
        nv.enabled = ui.enabled
        nv.presetName = ui.presetName
        nv.blendX = Float(ui.blendX)
        nv.blendY = Float(ui.blendY)

        nv.reflectionsSpace = Float(ui.reflectionsSpace)
        nv.reflectionsTimeMs = Float(ui.reflectionsTimeMs)
        nv.reflectionsSize = Float(ui.reflectionsSize)
        nv.reflectionsDiffusion = Float(ui.reflectionsDiffusion)
        nv.reflectionsAngle = Float(ui.reflectionsAngle)
        nv.reflectionsLowpassHz = Float(ui.reflectionsLowpassHz)

        nv.plateType = ui.plateFlavor == .room ? 1 : (ui.plateFlavor == .mediumChamber ? 2 : 0)
        nv.plateSpace = abs(Float(ui.plateSpaceSec) - nv.plateSpace) > 0.0005 ? Float(ui.plateSpaceSec) : Float(ui.plateTimeSec)
        nv.plateSyncEnabled = ui.plateTempoSync
        nv.plateSize = Float(ui.plateSize)
        nv.plateDiffusion = Float(ui.plateDiffusion)
        nv.plateAttackPct = Float(ui.plateAttack)
        nv.plateCrossoverHz = Float(ui.plateCrossoverHz)
        nv.plateDampingHz = Float(ui.plateDampingHz)

        nv.hallType = ui.hallFlavor == .largeChamber ? 1 : 0
        nv.hallSpace = abs(Float(ui.hallSpaceSec) - nv.hallSpace) > 0.0005 ? Float(ui.hallSpaceSec) : Float(ui.hallTimeSec)
        nv.hallSyncEnabled = ui.hallTempoSync
        nv.hallSize = Float(ui.hallSize)
        nv.hallDiffusion = Float(ui.hallDiffusion)
        nv.hallAttackPct = Float(ui.hallAttack)
        nv.hallCrossoverHz = Float(ui.hallCrossoverHz)
        nv.hallDampingHz = Float(ui.hallDampingHz)

        nv.modMode = ui.modMode == .random ? 1 : 0
        nv.modRateHz = Float(ui.modRateHz)
        nv.modDepthPct = Float(ui.modDepth)

        nv.preDelayMs = Float(ui.preDelayMs)
        nv.smoothPct = Float(ui.smooth)
        nv.dryWetPct = Float(ui.dryWet)
        nv.levelDb = Float(ui.outputLevelDb)

        nv.preEqEnabled = ui.preEqEnabled
        nv.reverbEqEnabled = ui.reverbEqEnabled
        nv.preEqBands = toModelBands(ui.preEqBands)
        nv.reverbEqBands = toModelBands(ui.reverbEqBands)
        nv.unmaskEnabled = ui.unmaskEnabled
    }

    private var safetySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(Loc.t("Headroom 数字余量", "Digital Headroom"), isOn: Binding(
                get: { vm.settings.dsp.headroomEnabled },
                set: { vm.settings.dsp.headroomEnabled = $0; vm.saveAndSyncDsp() }
            ))
            .toggleStyle(.switch)
            sliderRow(title: Loc.t("数字余量", "Headroom"), valueText: String(format: "%.1f dB", vm.settings.dsp.headroomDb), value: Binding(get: { Double(vm.settings.dsp.headroomDb) }, set: { vm.settings.dsp.headroomDb = Float($0); vm.saveAndSyncDsp() }), range: -12...0)

            Divider().background(Color.white.opacity(0.08))

            Toggle(Loc.t("真峰值安全限幅器 (True Peak Limiter)", "True Peak Safety Limiter"), isOn: Binding(
                get: { vm.settings.dsp.limiterEnabled },
                set: { vm.settings.dsp.limiterEnabled = $0; vm.saveAndSyncDsp() }
            ))
            .toggleStyle(.switch)
            sliderRow(title: Loc.t("限幅上限", "Ceiling"), valueText: String(format: "%.1f dBTP", vm.settings.dsp.limiterCeilingDb), value: Binding(get: { Double(vm.settings.dsp.limiterCeilingDb) }, set: { vm.settings.dsp.limiterCeilingDb = Float($0); vm.saveAndSyncDsp() }), range: -3...0)
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .cornerRadius(12)
    }

    private var spatialSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(Loc.t("Bauer 耳机交叉馈送 (Crossfeed)", "Bauer Headphone Crossfeed"), isOn: Binding(
                    get: { vm.settings.dsp.crossfeedEnabled },
                    set: { vm.settings.dsp.crossfeedEnabled = $0; vm.saveAndSyncDsp() }
                ))
                .toggleStyle(.switch)
                sliderRow(title: Loc.t("馈送量", "Feed Level"), valueText: String(format: "%.0f%%", vm.settings.dsp.crossfeedLevel * 100), value: Binding(get: { Double(vm.settings.dsp.crossfeedLevel) }, set: { vm.settings.dsp.crossfeedLevel = Float($0); vm.saveAndSyncDsp() }), range: 0...0.6)
                sliderRow(title: Loc.t("截止频率", "Cutoff"), valueText: String(format: "%.0f Hz", vm.settings.dsp.crossfeedCutoffHz), value: Binding(get: { Double(vm.settings.dsp.crossfeedCutoffHz) }, set: { vm.settings.dsp.crossfeedCutoffHz = Float($0); vm.saveAndSyncDsp() }), range: 300...1500)
            }
            .padding(16)
            .background(Color.white.opacity(0.05))
            .cornerRadius(12)

            VStack(alignment: .leading, spacing: 12) {
                Toggle(Loc.t("立体声声场扩展 (Mid/Side)", "Stereo Width (Mid/Side)"), isOn: Binding(
                    get: { vm.settings.dsp.stereoWidthEnabled },
                    set: { vm.settings.dsp.stereoWidthEnabled = $0; vm.saveAndSyncDsp() }
                ))
                .toggleStyle(.switch)
                sliderRow(title: Loc.t("声场宽度", "Width"), valueText: String(format: "%.2fx", vm.settings.dsp.stereoWidth), value: Binding(get: { Double(vm.settings.dsp.stereoWidth) }, set: { vm.settings.dsp.stereoWidth = Float($0); vm.saveAndSyncDsp() }), range: 0...2.0)

                Divider().background(Color.white.opacity(0.08))

                sliderRow(title: Loc.t("左右声道平衡", "Channel Balance"), valueText: String(format: "%+.2f", vm.settings.dsp.channelBalance), value: Binding(get: { Double(vm.settings.dsp.channelBalance) }, set: { vm.settings.dsp.channelBalance = Float($0); vm.saveAndSyncDsp() }), range: -1.0...1.0)
                HStack(spacing: 20) {
                    Toggle(Loc.t("左声道反相", "Invert Left Phase"), isOn: Binding(get: { vm.settings.dsp.invertPhaseLeft }, set: { vm.settings.dsp.invertPhaseLeft = $0; vm.saveAndSyncDsp() }))
                    Toggle(Loc.t("右声道反相", "Invert Right Phase"), isOn: Binding(get: { vm.settings.dsp.invertPhaseRight }, set: { vm.settings.dsp.invertPhaseRight = $0; vm.saveAndSyncDsp() }))
                }
            }
            .padding(16)
            .background(Color.white.opacity(0.05))
            .cornerRadius(12)
        }
    }

    private var pluginRackSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Loc.t("原生插件串联机架 (AUv3 / VST3)", "Native Plugin Rack (AUv3 / VST3)"))
                        .font(.system(size: 15, weight: .bold))
                    Text(Loc.t("自动扫描 macOS AudioUnit 与 /Library/Audio/Plug-Ins/VST3 并支持弹出参数窗", "Scans macOS AudioUnits and VST3 Bundles with parameter inspector popup"))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button(pluginHost.isScanning ? Loc.t("扫描中...", "Scanning...") : Loc.t("扫描系统插件", "Scan Plugins")) {
                    pluginHost.scanAllPlugins()
                }
                .buttonStyle(.borderedProminent)
                .disabled(pluginHost.isScanning)
            }

            if !pluginHost.rackPlugins.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(Loc.t("当前机架串联链", "Active Rack Chain"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)
                    ForEach(Array(pluginHost.rackPlugins.enumerated()), id: \.element.id) { idx, plugin in
                        HStack {
                            Toggle("", isOn: Binding(get: { plugin.isEnabled }, set: { _ in pluginHost.toggleInRack(plugin) }))
                                .labelsHidden()
                            Text(plugin.name).font(.system(size: 13, weight: .medium))
                            Text(localizedPluginFormat(plugin.format))
                                .font(.system(size: 10, design: .monospaced))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.blue.opacity(0.25)).cornerRadius(4)
                            Text(plugin.architectureInfo)
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                            Spacer()
                            Button(Loc.t("参数面板", "Params")) {
                                pluginHost.openPluginEditor(plugin)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                            .help(Loc.t("打开插件参数界面", "Open plugin parameter editor"))
                            Button("↑") { pluginHost.moveInRack(fromIndex: idx, direction: -1) }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .help(Loc.t("上移插件", "Move Up"))
                            Button("↓") { pluginHost.moveInRack(fromIndex: idx, direction: 1) }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .help(Loc.t("下移插件", "Move Down"))
                            Button(Loc.t("移除", "Remove")) { pluginHost.removeFromRack(plugin) }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .help(Loc.t("从机架移除", "Remove from Rack"))
                        }
                        .padding(10)
                        .background(Color.white.opacity(0.06))
                        .cornerRadius(8)
                    }
                }
            }

            if pluginHost.discoveredPlugins.isEmpty {
                Text(Loc.t("点击右上角「扫描系统插件」以发现本机安装的 AUv3 与 VST3 效果器。", "Click 'Scan Plugins' to discover installed AUv3 and VST3 effects."))
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .padding(20)
                    .frame(maxWidth: .infinity)
                    .background(Color.white.opacity(0.04))
                    .cornerRadius(10)
            } else {
                Text(Loc.t("已发现 \(pluginHost.discoveredPlugins.count) 个插件", "Discovered \(pluginHost.discoveredPlugins.count) plugins"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
                    ForEach(pluginHost.discoveredPlugins) { plugin in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(plugin.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                                Text("\(localizedPluginFormat(plugin.format)) • \(plugin.architectureInfo)")
                                    .font(.system(size: 10)).foregroundColor(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Button(Loc.t("挂载", "Add")) {
                                pluginHost.addToRack(plugin)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(10)
                        .background(Color.white.opacity(0.05))
                        .cornerRadius(8)
                    }
                }
            }
        }
        .onAppear {
            if pluginHost.discoveredPlugins.isEmpty {
                pluginHost.scanAllPlugins()
            }
        }
    }

    private func localizedPluginFormat(_ format: PluginFormat) -> String {
        switch format {
        case .audioUnit: return Loc.t("AU / AUv3", "AU / AUv3")
        case .vst3: return Loc.t("VST3", "VST3")
        }
    }
}

struct EqCurveCanvas: View {
    let curveDb: [Float]

    var body: some View {
        Canvas { context, size in
            let midY = size.height * 0.5
            var zeroLine = Path()
            zeroLine.move(to: CGPoint(x: 0, y: midY))
            zeroLine.addLine(to: CGPoint(x: size.width, y: midY))
            context.stroke(zeroLine, with: .color(.white.opacity(0.14)), lineWidth: 1)

            guard curveDb.count > 1 else { return }
            var linePath = Path()
            for i in 0..<curveDb.count {
                let x = CGFloat(i) / CGFloat(curveDb.count - 1) * size.width
                let clamped = CGFloat(min(max(curveDb[i], -18.0), 18.0))
                let y = midY - (clamped / 18.0) * (size.height * 0.44)
                if i == 0 {
                    linePath.move(to: CGPoint(x: x, y: y))
                } else {
                    linePath.addLine(to: CGPoint(x: x, y: y))
                }
            }
            context.stroke(linePath, with: .color(Color(red: 0.30, green: 0.80, blue: 1.0)), lineWidth: 2.2)
        }
    }
}

struct VerticalEqFader: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var onEditingChanged: ((Bool) -> Void)? = nil

    @State private var isDragging: Bool = false

    var body: some View {
        GeometryReader { geo in
            let height = max(40, geo.size.height)
            let span = range.upperBound - range.lowerBound
            let norm = (value - range.lowerBound) / span
            let yPos = (1.0 - norm) * height
            let midY = height * 0.5

            ZStack {
                // Center 0dB tick
                Rectangle()
                    .fill(Color.white.opacity(0.18))
                    .frame(width: 16, height: 1)
                    .position(x: geo.size.width * 0.5, y: midY)

                // Track background
                Capsule()
                    .fill(Color.white.opacity(0.10))
                    .frame(width: 4, height: height)

                // Active fill from 0dB center
                let fillH = abs(yPos - midY)
                let fillY = (yPos + midY) * 0.5
                Capsule()
                    .fill(Color(red: 0.25, green: 0.75, blue: 1.0))
                    .frame(width: 4, height: max(2, fillH))
                    .position(x: geo.size.width * 0.5, y: fillY)

                // Thumb
                Circle()
                    .fill(Color.white)
                    .frame(width: 13, height: 13)
                    .shadow(color: .black.opacity(0.4), radius: 2)
                    .position(x: geo.size.width * 0.5, y: yPos)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !isDragging {
                            isDragging = true
                            onEditingChanged?(true)
                        }
                        let clampedY = min(max(drag.location.y, 0), height)
                        let newNorm = 1.0 - (clampedY / height)
                        value = range.lowerBound + newNorm * span
                    }
                    .onEnded { _ in
                        isDragging = false
                        onEditingChanged?(false)
                    }
            )
        }
    }
}
