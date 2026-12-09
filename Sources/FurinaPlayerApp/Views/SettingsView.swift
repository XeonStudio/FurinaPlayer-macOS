import SwiftUI
import AppKit

enum SettingsCategory: String, CaseIterable, Identifiable {
    case appearance = "窗口与视觉"
    case audio = "音频与输出"
    case language = "语言与引导"
    case storage = "曲库与数据"
    case about = "关于"

    var id: String { rawValue }
}

struct SettingsView: View {
    @ObservedObject var vm: PlayerViewModel
    @State private var selectedCategory: SettingsCategory = .appearance

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(Loc.t("系统设置", "Settings"))
                    .font(.system(size: 20, weight: .bold))
                Spacer()
                Text("Universal • macOS 12+")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 14)

            Divider().background(Color.white.opacity(0.08))

            HStack(spacing: 0) {
                // ECHO-style left category sub-navigation
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(SettingsCategory.allCases) { cat in
                        let selected = selectedCategory == cat
                        Button {
                            selectedCategory = cat
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: iconFor(cat))
                                    .font(.system(size: 12))
                                    .frame(width: 16)
                                Text(cat.rawValue)
                                    .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(selected ? Color.white.opacity(0.09) : Color.clear)
                            .cornerRadius(8)
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .padding(14)
                .frame(width: 186)
                .background(Color.white.opacity(0.02))

                Divider().background(Color.white.opacity(0.08))

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        switch selectedCategory {
                        case .appearance: appearanceCard
                        case .audio: audioOutputCard
                        case .language: languageCard
                        case .storage: storageCard
                        case .about: aboutCard
                        }
                    }
                    .padding(24)
                }
                .transparentScrollBackground()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func iconFor(_ cat: SettingsCategory) -> String {
        switch cat {
        case .appearance: return "sparkles"
        case .audio: return "hifispeaker.fill"
        case .language: return "globe"
        case .storage: return "internaldrive"
        case .about: return "info.circle"
        }
    }

    private var appearanceCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(Loc.t("窗口与液态玻璃材质", "Window & Liquid Glass"))
                .font(.system(size: 15, weight: .bold))

            Toggle(isOn: Binding(
                get: { vm.settings.preferLiquidGlass },
                set: { vm.settings.preferLiquidGlass = $0; SettingsStore.shared.save(vm.settings) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Loc.t("优先启用 NSVisualEffectView 液态玻璃效果", "Prioritize NSVisualEffectView Liquid Glass"))
                    Text(LiquidGlassSupport.isSupported
                         ? Loc.t("当前设备支持原生毛玻璃/液态玻璃 (\(LiquidGlassSupport.osVersionString))", "Supported on \(LiquidGlassSupport.osVersionString)")
                         : Loc.t("系统已开启减少透明度，当前使用纯色降级", "Reduced transparency active; using solid fallback"))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
            }
            .toggleStyle(.switch)

            Toggle(Loc.t("播放期间阻止系统自动休眠 (IOKit)", "Prevent System Sleep During Playback (IOKit)"), isOn: Binding(
                get: { vm.settings.keepAwakeDuringPlayback },
                set: {
                    vm.settings.keepAwakeDuringPlayback = $0
                    SettingsStore.shared.save(vm.settings)
                    if vm.isPlaying { vm.audioBridge.setKeepAwake($0) }
                }
            ))
            .toggleStyle(.switch)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.05))
        .cornerRadius(12)
    }

    private var audioOutputCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(Loc.t("CoreAudio 音频输出", "CoreAudio Output"))
                .font(.system(size: 15, weight: .bold))

            HStack {
                Text(Loc.t("输出模式", "Output Mode")).frame(width: 140, alignment: .leading)
                Picker("", selection: Binding(
                    get: { vm.settings.outputMode },
                    set: { vm.settings.outputMode = $0; SettingsStore.shared.save(vm.settings) }
                )) {
                    ForEach(MacOutputMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .frame(width: 260)
            }

            HStack {
                Text(Loc.t("输出设备", "Output Device")).frame(width: 140, alignment: .leading)
                Picker("", selection: Binding(
                    get: { vm.settings.selectedDeviceID },
                    set: { vm.settings.selectedDeviceID = $0; SettingsStore.shared.save(vm.settings) }
                )) {
                    Text(Loc.t("系统默认设备", "System Default")).tag(UInt32(0))
                    ForEach(vm.devices) { dev in
                        Text("\(dev.name) (\(Int(dev.sampleRate)) Hz)").tag(dev.id)
                    }
                }
                .frame(width: 280)
                Button(Loc.t("刷新", "Refresh")) { vm.refreshAudioDevices() }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.05))
        .cornerRadius(12)
    }

    private var languageCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(Loc.t("语言与区域", "Language & Region"))
                .font(.system(size: 15, weight: .bold))
            HStack {
                Text(Loc.t("界面语言", "Language")).frame(width: 140, alignment: .leading)
                Picker("", selection: Binding(
                    get: { vm.settings.language },
                    set: {
                        vm.settings.language = $0
                        Loc.language = $0
                        SettingsStore.shared.save(vm.settings)
                        vm.objectWillChange.send()
                    }
                )) {
                    Text("简体中文").tag("zh-CN")
                    Text("English").tag("en-US")
                }
                .frame(width: 180)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.05))
        .cornerRadius(12)
    }

    private var storageCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(Loc.t("曲库与配置目录", "Library & Data Storage"))
                .font(.system(size: 15, weight: .bold))
            Text(SettingsStore.shared.appSupportFolder.path)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.secondary)
            HStack(spacing: 12) {
                Button(Loc.t("在 Finder 中打开数据目录", "Open Data Folder")) {
                    NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: SettingsStore.shared.appSupportFolder.path)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.05))
        .cornerRadius(12)
    }

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(AppVersionInfo.displayString)
                .font(.system(size: 16, weight: .bold))
            Text(Loc.t("原生 Swift / AppKit / SwiftUI / Metal / CoreAudio / C++20 混合引擎 • macOS 12+ Intel & Apple Silicon", "Native Swift / AppKit / SwiftUI / Metal / CoreAudio / C++20 • macOS 12+ Universal"))
                .font(.system(size: 12))
                .foregroundColor(.secondary)
            Text("OS: \(LiquidGlassSupport.osVersionString)")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(Color(red: 0.35, green: 0.80, blue: 1.0))
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.05))
        .cornerRadius(12)
    }
}
