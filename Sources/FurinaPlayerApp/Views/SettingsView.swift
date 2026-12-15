import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum SettingsCategory: String, CaseIterable, Identifiable {
    case appearance = "窗口与视觉"
    case audio = "音频与输出"
    case desktopLyrics = "桌面歌词"
    case desktopPet = "桌面宠物"
    case language = "语言与引导"
    case storage = "曲库与数据"
    case about = "关于"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .appearance: return Loc.t("窗口与视觉", "Window & Visuals")
        case .audio: return Loc.t("音频与输出", "Audio & Output")
        case .desktopLyrics: return Loc.t("桌面歌词", "Desktop Lyrics")
        case .desktopPet: return Loc.t("桌面宠物", "Desktop Pet")
        case .language: return Loc.t("语言与引导", "Language & Guide")
        case .storage: return Loc.t("曲库与数据", "Library & Data")
        case .about: return Loc.t("关于", "About")
        }
    }
}

struct SettingsView: View {
    @ObservedObject var vm: PlayerViewModel
    @State private var selectedCategory: SettingsCategory = .appearance
    @State private var onlineLyricQuery: String = ""
    @State private var enrichIncludeMetadata: Bool = true
    @State private var enrichIncludeArtwork: Bool = true
    @State private var enrichIncludeLyrics: Bool = true
    @State private var showRebuildConfirm: Bool = false
    @State private var showClearCacheConfirm: Bool = false
    @State private var showResetAppConfirm: Bool = false

    private var cardBg: Color {
        vm.isLightAppearance ? Color.black.opacity(0.05) : Color.white.opacity(0.05)
    }

    private var rowBg: Color {
        vm.isLightAppearance ? Color.black.opacity(0.04) : Color.white.opacity(0.04)
    }

    private var borderStroke: Color {
        vm.isLightAppearance ? Color.black.opacity(0.08) : Color.white.opacity(0.08)
    }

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

            Divider().background(borderStroke)

            HStack(spacing: 0) {
                // Left category sub-navigation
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
                                Text(cat.localizedTitle)
                                    .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(selected ? (vm.isLightAppearance ? Color.black.opacity(0.09) : Color.white.opacity(0.09)) : Color.clear)
                            .cornerRadius(8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .padding(14)
                .frame(width: 200)
                .background(vm.isLightAppearance ? Color.black.opacity(0.025) : Color.white.opacity(0.02))

                Divider().background(borderStroke)

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        switch selectedCategory {
                        case .appearance: appearanceCard
                        case .audio: audioOutputCard
                        case .desktopLyrics: desktopLyricsSettingsCard
                        case .desktopPet: desktopPetSettingsCard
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
        .onAppear {
            applySnapshotCategory(vm.snapshotSettingsCategory)
            if onlineLyricQuery.isEmpty, let track = vm.currentTrack {
                onlineLyricQuery = "\(track.title) \(track.artist)"
            }
        }
        .onChange(of: vm.snapshotSettingsCategory) { snapCat in
            applySnapshotCategory(snapCat)
        }
    }

    private func applySnapshotCategory(_ snapCat: String?) {
        guard let snapCat else { return }
        switch snapCat {
        case "audio": selectedCategory = .audio
        case "desktopLyrics": selectedCategory = .desktopLyrics
        case "desktopPet": selectedCategory = .desktopPet
        case "storage": selectedCategory = .storage
        case "about": selectedCategory = .about
        default: selectedCategory = .appearance
        }
    }

    private func iconFor(_ cat: SettingsCategory) -> String {
        switch cat {
        case .appearance: return "sparkles"
        case .audio: return "hifispeaker.fill"
        case .desktopLyrics: return "captions.bubble.fill"
        case .desktopPet: return "pawprint.fill"
        case .language: return "globe"
        case .storage: return "internaldrive"
        case .about: return "info.circle"
        }
    }

    // MARK: - 1. 窗口与视觉 (外观明暗 / 界面缩放 / 记住窗口状态 / 液态玻璃)

    private var appearanceCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            // 1.1 明暗模式切换 (自动 / 手动深色 / 手动浅色)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(Loc.t("外观与明暗模式", "Appearance & Theme"), systemImage: "circle.lefthalf.filled")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    Text(vm.isLightAppearance ? Loc.t("当前效果：浅色", "Active: Light") : Loc.t("当前效果：深色", "Active: Dark"))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(rowBg)
                        .cornerRadius(6)
                }

                Picker("", selection: Binding(
                    get: { vm.settings.appearanceMode },
                    set: { vm.applyAppearanceMode($0) }
                )) {
                    ForEach(AppAppearanceMode.allCases) { mode in
                        Text(mode.localizedTitle).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 420)

                HStack(spacing: 10) {
                    ForEach(AppAppearanceMode.allCases) { mode in
                        let isSel = vm.settings.appearanceMode == mode
                        Button {
                            vm.applyAppearanceMode(mode)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: mode.sfSymbol)
                                    .font(.system(size: 12))
                                Text(mode.localizedTitle)
                                    .font(.system(size: 12, weight: isSel ? .semibold : .regular))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(isSel ? Color.accentColor.opacity(0.24) : rowBg)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(isSel ? Color.accentColor.opacity(0.8) : borderStroke, lineWidth: 1)
                            )
                            .cornerRadius(8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBg)
            .cornerRadius(12)

            // 1.2 界面缩放及其拖动条
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(Loc.t("界面缩放", "Interface Scaling"), systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    Text("\(Int((vm.settings.uiScale * 100).rounded()))%")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundColor(Color.accentColor)
                }

                HStack(spacing: 12) {
                    Text("80%")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                    Slider(
                        value: Binding(
                            get: { vm.settings.uiScale },
                            set: { vm.setUiScale($0) }
                        ),
                        in: 0.80...1.35,
                        step: 0.05
                    )
                    .frame(maxWidth: 340)
                    Text("135%")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)

                    Spacer()

                    Button(Loc.t("恢复默认 (100%)", "Reset (100%)")) {
                        vm.setUiScale(1.0)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                HStack(spacing: 8) {
                    Text(Loc.t("快捷比例：", "Presets:"))
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                    ForEach([0.85, 1.0, 1.15, 1.25], id: \.self) { preset in
                        let active = abs(vm.settings.uiScale - preset) < 0.015
                        Button("\(Int(preset * 100))%") {
                            vm.setUiScale(preset)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(active ? .accentColor : .secondary)
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBg)
            .cornerRadius(12)

            // 1.3 记住窗口状态 & 液态玻璃材质
            VStack(alignment: .leading, spacing: 14) {
                Label(Loc.t("窗口记忆与材质", "Window State & Material"), systemImage: "macwindow")
                    .font(.system(size: 15, weight: .bold))

                HStack(alignment: .center) {
                    Toggle(isOn: Binding(
                        get: { vm.settings.rememberWindowState },
                        set: {
                            vm.settings.rememberWindowState = $0
                            SettingsStore.shared.save(vm.settings)
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Loc.t("记住窗口位置与尺寸", "Remember Window Position & Size"))
                            if let rec = vm.settings.savedWindowFrame {
                                Text(Loc.t("已记忆：\(Int(rec.width)) × \(Int(rec.height)) @ (\(Int(rec.x)), \(Int(rec.y)))", "Saved: \(Int(rec.width)) × \(Int(rec.height)) @ (\(Int(rec.x)), \(Int(rec.y)))"))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(.secondary)
                            } else {
                                Text(Loc.t("启动时自动恢复上次关闭前的窗口状态", "Restore window geometry on launch"))
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .toggleStyle(.switch)

                    Spacer()

                    Button(Loc.t("重置窗口尺寸", "Reset Window")) {
                        NotificationCenter.default.post(name: NSNotification.Name("FurinaResetWindowFrame"), object: nil)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Divider().background(borderStroke)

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
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBg)
            .cornerRadius(12)

            // 1.4 软件界面外观字体个性化
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label(Loc.t("界面字体个性化", "Interface Font Personalization"), systemImage: "textformat")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    Button(Loc.t("恢复默认", "Reset Font")) {
                        vm.settings.uiFontFamily = ""
                        vm.settings.uiFontSizeOffset = 0
                        vm.settings.uiFontBold = false
                        vm.settings.uiCustomTextColorHex = ""
                        SettingsStore.shared.save(vm.settings)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                HStack(spacing: 14) {
                    Text(Loc.t("字体家族", "Font Family"))
                        .frame(width: 110, alignment: .leading)
                    Picker("", selection: Binding(
                        get: { vm.settings.uiFontFamily },
                        set: { vm.settings.uiFontFamily = $0; SettingsStore.shared.save(vm.settings) }
                    )) {
                        ForEach(AppFontHelper.curatedFamilies(), id: \.self) { fam in
                            Text(fam.isEmpty ? Loc.t("系统默认 (SF Pro)", "System Default (SF Pro)") : fam)
                                .tag(fam)
                        }
                    }
                    .frame(maxWidth: 260)

                    Toggle(isOn: Binding(
                        get: { vm.settings.uiFontBold },
                        set: { vm.settings.uiFontBold = $0; SettingsStore.shared.save(vm.settings) }
                    )) {
                        Text(Loc.t("全局文字加粗", "Bold Text"))
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }

                HStack(spacing: 12) {
                    Text(Loc.t("全局字号微调", "Font Size Offset"))
                        .frame(width: 110, alignment: .leading)
                    Slider(
                        value: Binding(
                            get: { vm.settings.uiFontSizeOffset },
                            set: { vm.settings.uiFontSizeOffset = $0; SettingsStore.shared.save(vm.settings) }
                        ),
                        in: -3...6,
                        step: 0.5
                    )
                    .frame(maxWidth: 260)
                    Text(String(format: "%+.1f pt", vm.settings.uiFontSizeOffset))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .frame(width: 64, alignment: .trailing)
                }

                HStack(spacing: 10) {
                    Text(Loc.t("界面文字主色", "Text Color"))
                        .frame(width: 110, alignment: .leading)

                    ColorPicker("", selection: Binding(
                        get: {
                            vm.settings.uiCustomTextColorHex.isEmpty
                                ? (vm.isLightAppearance ? Color.black : Color.white)
                                : Color(hex: vm.settings.uiCustomTextColorHex, fallback: .primary)
                        },
                        set: { newCol in
                            vm.settings.uiCustomTextColorHex = newCol.toHexString() ?? ""
                            SettingsStore.shared.save(vm.settings)
                        }
                    ))
                    .labelsHidden()

                    ForEach(["", "#FFFFFF", "#B8E1FF", "#FFD79E", "#1D222B"], id: \.self) { preset in
                        Button {
                            vm.settings.uiCustomTextColorHex = preset
                            SettingsStore.shared.save(vm.settings)
                        } label: {
                            if preset.isEmpty {
                                Text(Loc.t("自动适配", "Auto"))
                                    .font(.system(size: 10.5))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(vm.settings.uiCustomTextColorHex.isEmpty ? Color.accentColor.opacity(0.25) : rowBg)
                                    .cornerRadius(5)
                            } else {
                                Circle()
                                    .fill(Color(hex: preset, fallback: .white))
                                    .frame(width: 18, height: 18)
                                    .overlay(Circle().stroke(vm.settings.uiCustomTextColorHex == preset ? Color.accentColor : Color.gray.opacity(0.45), lineWidth: vm.settings.uiCustomTextColorHex == preset ? 2 : 1))
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBg)
            .cornerRadius(12)

            // 1.5 软件背景壁纸自定义 (图片 + 动态视频壁纸)
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label(Loc.t("软件背景壁纸自定义（支持图片与动态视频）", "Custom Window Wallpaper (Image & Looping Video)"), systemImage: "photo.on.rectangle.angled")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    if vm.settings.wallpaperKind != .none {
                        Button(Loc.t("清除壁纸", "Clear")) {
                            vm.settings.wallpaperKind = .none
                            vm.settings.wallpaperPath = ""
                            SettingsStore.shared.save(vm.settings)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                Picker("", selection: Binding(
                    get: { vm.settings.wallpaperKind },
                    set: {
                        vm.settings.wallpaperKind = $0
                        SettingsStore.shared.save(vm.settings)
                    }
                )) {
                    ForEach(WallpaperKind.allCases) { kind in
                        Text(kind.localizedTitle).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 440)

                HStack(spacing: 10) {
                    Button {
                        pickWallpaperFile(kind: .image)
                    } label: {
                        Label(Loc.t("选择静态图片...", "Choose Image..."), systemImage: "photo")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        pickWallpaperFile(kind: .video)
                    } label: {
                        Label(Loc.t("选择动态视频 (MP4/MOV)...", "Choose Looping Video (MP4/MOV)..."), systemImage: "film")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Spacer()

                    if !vm.settings.wallpaperPath.isEmpty {
                        Text(URL(fileURLWithPath: vm.settings.wallpaperPath).lastPathComponent)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(rowBg)
                            .cornerRadius(5)
                    }
                }

                if vm.settings.wallpaperKind != .none {
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(Loc.t("不透明度 \(Int(vm.settings.wallpaperOpacity * 100))%", "Opacity \(Int(vm.settings.wallpaperOpacity * 100))%"))
                                .font(.system(size: 11))
                            Slider(value: Binding(
                                get: { vm.settings.wallpaperOpacity },
                                set: { vm.settings.wallpaperOpacity = $0; SettingsStore.shared.save(vm.settings) }
                            ), in: 0.1...1.0)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(Loc.t("高斯模糊 \(Int(vm.settings.wallpaperBlur)) px", "Blur \(Int(vm.settings.wallpaperBlur)) px"))
                                .font(.system(size: 11))
                            Slider(value: Binding(
                                get: { vm.settings.wallpaperBlur },
                                set: { vm.settings.wallpaperBlur = $0; SettingsStore.shared.save(vm.settings) }
                            ), in: 0...24)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(Loc.t("暗色遮罩 \(Int(vm.settings.wallpaperDimming * 100))%", "Dimming \(Int(vm.settings.wallpaperDimming * 100))%"))
                                .font(.system(size: 11))
                            Slider(value: Binding(
                                get: { vm.settings.wallpaperDimming },
                                set: { vm.settings.wallpaperDimming = $0; SettingsStore.shared.save(vm.settings) }
                            ), in: 0...0.8)
                        }
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBg)
            .cornerRadius(12)
        }
    }

    private func pickWallpaperFile(kind: WallpaperKind) {
        let panel = NSOpenPanel()
        panel.title = kind == .image
            ? Loc.t("选择静态图片壁纸", "Select Wallpaper Image")
            : Loc.t("选择动态视频壁纸", "Select Looping Video Wallpaper")
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        if kind == .image {
            var types: [UTType] = [.png, .jpeg, .heic, .tiff]
            if let webp = UTType(filenameExtension: "webp") { types.append(webp) }
            panel.allowedContentTypes = types
        } else {
            panel.allowedContentTypes = [.mpeg4Movie, .quickTimeMovie, .movie]
        }
        if panel.runModal() == .OK, let url = panel.url {
            vm.settings.wallpaperKind = kind
            vm.settings.wallpaperPath = url.path
            SettingsStore.shared.save(vm.settings)
        }
    }

    // MARK: - 2. 音频与输出 (输出设备显示与快捷切换 / 音频硬件独占 / 播放进程保护)

    private var audioOutputCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            // 2.1 音频输出设备显示与快捷切换
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(Loc.t("音频输出设备与快捷切换", "Audio Output Device & Quick Switch"), systemImage: "hifispeaker.2.fill")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    Button {
                        vm.refreshAudioDevices()
                    } label: {
                        Label(Loc.t("刷新设备", "Refresh"), systemImage: "arrow.clockwise")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                // Active output summary banner
                HStack(spacing: 12) {
                    Image(systemName: "speaker.wave.3.fill")
                        .font(.system(size: 18))
                        .foregroundColor(Color(red: 0.30, green: 0.78, blue: 1.0))
                        .frame(width: 34, height: 34)
                        .background(Color(red: 0.30, green: 0.78, blue: 1.0).opacity(0.14))
                        .cornerRadius(8)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(vm.activeOutputDeviceName)
                            .font(.system(size: 13, weight: .semibold))
                        Text("\(Int(vm.activeSampleRate > 0 ? vm.activeSampleRate : (vm.currentOutputDevice?.sampleRate ?? 48000))) Hz · \(vm.settings.outputMode.localizedTitle)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Text(vm.settings.outputMode == .coreAudioExclusive ? Loc.t("独占直通", "Hog Active") : Loc.t("共享路由", "Shared"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(vm.settings.outputMode == .coreAudioExclusive ? Color.orange.opacity(0.22) : Color.green.opacity(0.20))
                        .foregroundColor(vm.settings.outputMode == .coreAudioExclusive ? .orange : .green)
                        .cornerRadius(6)
                }
                .padding(12)
                .background(rowBg)
                .cornerRadius(10)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(borderStroke, lineWidth: 1))

                // Quick-switch device cards
                VStack(alignment: .leading, spacing: 6) {
                    quickDeviceRow(
                        title: Loc.t("跟随系统默认输出设备", "System Default Output"),
                        subtitle: vm.devices.first(where: \.isDefault).map { "\($0.name) · \(Int($0.sampleRate)) Hz" } ?? "CoreAudio Default",
                        selected: vm.settings.selectedDeviceID == 0
                    ) {
                        vm.selectAudioDevice(0)
                    }

                    ForEach(vm.devices) { dev in
                        quickDeviceRow(
                            title: dev.name,
                            subtitle: "ID \(dev.id) · \(Int(dev.sampleRate)) Hz" + (dev.isDefault ? Loc.t(" · 系统默认", " · Default") : ""),
                            selected: vm.settings.selectedDeviceID == dev.id
                        ) {
                            vm.selectAudioDevice(dev.id)
                        }
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBg)
            .cornerRadius(12)

            // 2.2 音频硬件独占 (CoreAudio Hog Mode)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(Loc.t("音频硬件独占 (CoreAudio Hog Mode)", "Hardware Exclusive Mode (Hog)"), systemImage: "lock.shield.fill")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    Text(vm.settings.outputMode == .coreAudioExclusive ? Loc.t("已开启", "Enabled") : Loc.t("未开启", "Shared"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(vm.settings.outputMode == .coreAudioExclusive ? Color.orange.opacity(0.22) : rowBg)
                        .foregroundColor(vm.settings.outputMode == .coreAudioExclusive ? .orange : .secondary)
                        .cornerRadius(6)
                }

                Toggle(isOn: Binding(
                    get: { vm.settings.outputMode == .coreAudioExclusive },
                    set: { vm.setOutputMode($0 ? .coreAudioExclusive : .coreAudioShared) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Loc.t("启用 CoreAudio 硬件独占访问与采样率直通匹配", "Enable Exclusive CoreAudio Hog Lock & Native Rate Handoff"))
                        Text(Loc.t("开启后向 DAC 申请独占锁并同步硬件标称采样率，绕过系统混音重采样以降低抖动", "Requests kAudioDevicePropertyHogMode and locks hardware sample rate during playback"))
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                }
                .toggleStyle(.switch)

                Picker(Loc.t("输出路由模式", "Routing Mode"), selection: Binding(
                    get: { vm.settings.outputMode },
                    set: { vm.setOutputMode($0) }
                )) {
                    ForEach(MacOutputMode.allCases) { mode in
                        Text(mode.localizedTitle).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 420)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBg)
            .cornerRadius(12)

            // 2.3 音频播放进程保护
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(Loc.t("音频播放进程保护", "Playback Process Protection"), systemImage: "bolt.shield.fill")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    Text(vm.isProcessProtectionActive ? Loc.t("保护已激活", "Protected") : Loc.t("未激活", "Inactive"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(vm.isProcessProtectionActive ? Color.green.opacity(0.22) : rowBg)
                        .foregroundColor(vm.isProcessProtectionActive ? .green : .secondary)
                        .cornerRadius(6)
                }

                Toggle(isOn: Binding(
                    get: { vm.settings.processProtectionEnabled },
                    set: { vm.setProcessProtectionEnabled($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Loc.t("启用音频播放进程实时保护 (App Nap 免疫与低延迟调度)", "Enable Real-Time Process Protection (Anti-App-Nap & Latency Critical)"))
                        Text(Loc.t("防止 macOS 在后台挂起音频渲染线程或降频，保障 DSP 与升频持续无卡顿", "Keeps audio render and DSP threads immune to macOS App Nap throttling"))
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                }
                .toggleStyle(.switch)

                Toggle(isOn: Binding(
                    get: { vm.settings.keepAwakeDuringPlayback },
                    set: { vm.setKeepAwakeDuringPlayback($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Loc.t("播放期间阻止系统自动休眠 (IOKit Assertion)", "Prevent System Idle Sleep During Playback (IOKit)"))
                        Text(Loc.t("防止长时间聆听高解析音频时因无人操作触发整机休眠中断输出", "Holds IOKit PreventUserIdleSystemSleep while playing"))
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                }
                .toggleStyle(.switch)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBg)
            .cornerRadius(12)
        }
    }

    private func quickDeviceRow(title: String, subtitle: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13))
                    .foregroundColor(selected ? Color(red: 0.30, green: 0.78, blue: 1.0) : .secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                    Text(subtitle)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(.secondary)
                }
                Spacer()
                if !selected {
                    Text(Loc.t("切换", "Switch"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.accentColor)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Color.accentColor.opacity(0.14) : rowBg)
            .cornerRadius(8)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? Color.accentColor.opacity(0.45) : borderStroke, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 3. 桌面歌词与在线网络歌词匹配 (参考 ECHO DesktopLyrics)

    private var desktopLyricsSettingsCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            // 3.1 桌面歌词主开关与展示选项
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(Loc.t("桌面悬浮歌词", "Desktop Floating Lyrics"), systemImage: "captions.bubble.fill")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    Button(vm.settings.desktopLyrics.enabled ? Loc.t("隐藏桌面歌词", "Hide Overlay") : Loc.t("立即显示桌面歌词", "Show Overlay")) {
                        vm.toggleDesktopLyrics()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                HStack(spacing: 16) {
                    Toggle(isOn: Binding(
                        get: { vm.settings.desktopLyrics.enabled },
                        set: { _ in vm.toggleDesktopLyrics() }
                    )) {
                        Text(Loc.t("开启桌面歌词悬浮窗", "Enable Desktop Lyrics Overlay"))
                    }
                    .toggleStyle(.switch)

                    Toggle(isOn: Binding(
                        get: { vm.settings.desktopLyrics.locked },
                        set: { _ in vm.toggleDesktopLyricsLock() }
                    )) {
                        Text(Loc.t("锁定窗口位置（鼠标穿透）", "Lock & Click-Through"))
                    }
                    .toggleStyle(.switch)
                }

                Divider().background(borderStroke)

                HStack(spacing: 16) {
                    Toggle(Loc.t("逐字卡拉OK擦除", "Word-by-Word Karaoke"), isOn: bindingLyrics(\.wordByWordEnabled))
                        .toggleStyle(.switch)
                    Toggle(Loc.t("歌词翻译显示", "Translation"), isOn: bindingLyrics(\.showTranslation))
                        .toggleStyle(.switch)
                    Toggle(Loc.t("罗马音 (Romaji)", "Romanization"), isOn: bindingLyrics(\.showRomaji))
                        .toggleStyle(.switch)
                    Toggle(Loc.t("自动匹配网络歌词", "Auto Online Match"), isOn: bindingLyrics(\.autoOnlineMatchEnabled))
                        .toggleStyle(.switch)
                }

                HStack(spacing: 14) {
                    Text(Loc.t("排版布局", "Row Layout")).frame(width: 90, alignment: .leading)
                    Picker("", selection: bindingLyrics(\.lineMode)) {
                        ForEach(DesktopLyricsLineMode.allCases) { mode in
                            Text(mode.localizedTitle).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 320)

                    Spacer()

                    Button(Loc.t("重置坐标位置", "Reset Bounds")) {
                        vm.settings.desktopLyrics.savedFrame = nil
                        vm.saveDesktopLyricsSettings()
                        NotificationCenter.default.post(name: NSNotification.Name("FurinaResetDesktopLyricsFrame"), object: nil)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBg)
            .cornerRadius(12)

            // 3.2 桌面歌词样式个性化 (字体 / 字号 / 颜色 / 行距 / 描边 / 阴影 / 透明度)
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label(Loc.t("桌面歌词样式自定义", "Desktop Lyrics Style Customization"), systemImage: "paintbrush.fill")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    Button(Loc.t("恢复默认样式", "Reset Style")) {
                        let keepEnabled = vm.settings.desktopLyrics.enabled
                        let keepFrame = vm.settings.desktopLyrics.savedFrame
                        vm.settings.desktopLyrics = DesktopLyricsSettingsModel()
                        vm.settings.desktopLyrics.enabled = keepEnabled
                        vm.settings.desktopLyrics.savedFrame = keepFrame
                        vm.saveDesktopLyricsSettings()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                // 字体与主副字号/行距/透明度
                HStack(spacing: 14) {
                    Text(Loc.t("字体选择", "Font")).frame(width: 90, alignment: .leading)
                    Picker("", selection: bindingLyrics(\.fontFamily)) {
                        ForEach(AppFontHelper.curatedFamilies(), id: \.self) { fam in
                            Text(fam.isEmpty ? Loc.t("系统默认 (SF Pro)", "System Default (SF Pro)") : fam).tag(fam)
                        }
                    }
                    .frame(maxWidth: 240)

                    Spacer()

                    Picker(Loc.t("着色模式", "Color Mode"), selection: bindingLyrics(\.colorMode)) {
                        ForEach(DesktopLyricsColorMode.allCases) { mode in
                            Text(mode.localizedTitle).tag(mode)
                        }
                    }
                    .frame(width: 240)
                }

                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Loc.t("主歌词字号：\(Int(vm.settings.desktopLyrics.fontSize)) pt", "Font Size: \(Int(vm.settings.desktopLyrics.fontSize)) pt"))
                            .font(.system(size: 11.5))
                        Slider(value: bindingLyrics(\.fontSize), in: 18...64, step: 1)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Loc.t("副行字号：\(Int(vm.settings.desktopLyrics.secondaryFontSize)) pt", "Sub Size: \(Int(vm.settings.desktopLyrics.secondaryFontSize)) pt"))
                            .font(.system(size: 11.5))
                        Slider(value: bindingLyrics(\.secondaryFontSize), in: 11...34, step: 1)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Loc.t("行距：\(Int(vm.settings.desktopLyrics.lineSpacing)) px", "Spacing: \(Int(vm.settings.desktopLyrics.lineSpacing)) px"))
                            .font(.system(size: 11.5))
                        Slider(value: bindingLyrics(\.lineSpacing), in: 0...32, step: 1)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Loc.t("透明度：\(Int(vm.settings.desktopLyrics.opacity * 100))%", "Opacity: \(Int(vm.settings.desktopLyrics.opacity * 100))%"))
                            .font(.system(size: 11.5))
                        Slider(value: bindingLyrics(\.opacity), in: 0.25...1.0, step: 0.05)
                    }
                }

                Divider().background(borderStroke)

                // 颜色搭配
                HStack(spacing: 18) {
                    hexColorPicker(Loc.t("已唱起始色", "Played Start"), hex: bindingLyrics(\.playedColorHex))
                    if vm.settings.desktopLyrics.colorMode == .gradient {
                        hexColorPicker(Loc.t("已唱渐变色", "Played End"), hex: bindingLyrics(\.gradientEndColorHex))
                    }
                    hexColorPicker(Loc.t("未唱颜色", "Unplayed"), hex: bindingLyrics(\.unplayedColorHex))
                    hexColorPicker(Loc.t("翻译/罗马音色", "Sub Text"), hex: bindingLyrics(\.secondaryColorHex))
                }

                Divider().background(borderStroke)

                // 描边与阴影
                HStack(spacing: 24) {
                    HStack(spacing: 10) {
                        Toggle(Loc.t("文字描边", "Stroke"), isOn: bindingLyrics(\.strokeEnabled))
                            .toggleStyle(.switch)
                            .controlSize(.small)
                        if vm.settings.desktopLyrics.strokeEnabled {
                            hexColorPicker("", hex: bindingLyrics(\.strokeColorHex))
                            Slider(value: bindingLyrics(\.strokeWidth), in: 0.5...4.0, step: 0.5)
                                .frame(width: 90)
                            Text(String(format: "%.1fpx", vm.settings.desktopLyrics.strokeWidth))
                                .font(.system(size: 11, design: .monospaced))
                        }
                    }

                    HStack(spacing: 10) {
                        Toggle(Loc.t("文字阴影", "Shadow"), isOn: bindingLyrics(\.shadowEnabled))
                            .toggleStyle(.switch)
                            .controlSize(.small)
                        if vm.settings.desktopLyrics.shadowEnabled {
                            Slider(value: bindingLyrics(\.shadowRadius), in: 1...14, step: 1)
                                .frame(width: 90)
                            Text("\(Int(vm.settings.desktopLyrics.shadowRadius))px")
                                .font(.system(size: 11, design: .monospaced))
                        }
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBg)
            .cornerRadius(12)

            // 3.3 网络歌词在线匹配与显示 (NetEase + LRCLIB)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(Loc.t("网络歌词在线匹配与候选词库", "Online Lyrics Matching & Candidates"), systemImage: "magnifyingglass.circle.fill")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    if !vm.matchedLyricSourceLabel.isEmpty {
                        Text(vm.matchedLyricSourceLabel)
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.green.opacity(0.20))
                            .foregroundColor(.green)
                            .cornerRadius(5)
                    }
                }

                HStack(spacing: 10) {
                    TextField(
                        Loc.t("输入歌名或歌手（留空默认匹配当前曲目）", "Track title or artist (empty = current track)"),
                        text: $onlineLyricQuery
                    )
                    .textFieldStyle(.roundedBorder)

                    Button {
                        vm.searchOnlineLyrics(customQuery: onlineLyricQuery)
                    } label: {
                        HStack(spacing: 5) {
                            if vm.isSearchingOnlineLyrics {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath")
                            }
                            Text(Loc.t("在线搜索匹配", "Search Lyrics"))
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(vm.isSearchingOnlineLyrics)
                }

                if vm.onlineLyricCandidates.isEmpty {
                    Text(Loc.t("点击「在线搜索匹配」将同时从网易云音乐（含 YRC 逐字、翻译、罗马音）与 LRCLIB 检索候选歌词并支持一键应用。", "Searches NetEase (with YRC word timing, translation, romaji) and LRCLIB for multi-line lyric candidates."))
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                        .padding(.vertical, 6)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(vm.onlineLyricCandidates) { candidate in
                            HStack(spacing: 10) {
                                Text(candidate.provider)
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.accentColor.opacity(0.22))
                                    .foregroundColor(.accentColor)
                                    .cornerRadius(4)

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(candidate.title)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .lineLimit(1)
                                    Text("\(candidate.artist) · \(candidate.album)")
                                        .font(.system(size: 11))
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }

                                Spacer()

                                if candidate.hasWordTiming {
                                    tagBadge(Loc.t("逐字", "Word"), color: .purple)
                                }
                                if candidate.hasTranslation {
                                    tagBadge(Loc.t("翻译", "Trans"), color: .blue)
                                }
                                if candidate.hasRomaji {
                                    tagBadge(Loc.t("罗马音", "Romaji"), color: .teal)
                                }

                                Button(Loc.t("应用歌词", "Apply")) {
                                    vm.applyOnlineLyricCandidate(candidate)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(rowBg)
                            .cornerRadius(8)
                        }
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBg)
            .cornerRadius(12)
        }
    }

    private func bindingLyrics<Value>(_ keyPath: WritableKeyPath<DesktopLyricsSettingsModel, Value>) -> Binding<Value> {
        Binding(
            get: { vm.settings.desktopLyrics[keyPath: keyPath] },
            set: { newValue in
                vm.settings.desktopLyrics[keyPath: keyPath] = newValue
                vm.saveDesktopLyricsSettings()
            }
        )
    }

    private func hexColorPicker(_ title: String, hex: Binding<String>) -> some View {
        HStack(spacing: 6) {
            if !title.isEmpty {
                Text(title).font(.system(size: 11.5))
            }
            ColorPicker("", selection: Binding(
                get: { Color(hex: hex.wrappedValue, fallback: .white) },
                set: { hex.wrappedValue = $0.toHexString() ?? hex.wrappedValue }
            ))
            .labelsHidden()
        }
    }

    private func tagBadge(_ label: String, color: Color) -> some View {
        Text(label)
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.20))
            .foregroundColor(color)
            .cornerRadius(4)
    }

    // MARK: - 3B. 桌面宠物 (看板娘)

    private var desktopPetSettingsCard: some View {
        let pet = vm.settings.desktopPet
        let isShown = pet.visible || vm.petWindowVisible
        let bubbleStyles: [(id: String, title: String)] = [
            ("classic", Loc.t("经典芙宁娜（深蓝细框）", "Classic Furina (Deep Blue)")),
            ("crown", Loc.t("皇冠小鱼寝（柔蓝圆框）", "Crown Bubble (Soft Blue)")),
            ("ice", Loc.t("冰雪晶语（漫威晶冰）", "Ice Crystal")),
            ("umbrella", Loc.t("阳伞水母礼帽（圆润蓝边）", "Umbrella Jellyfish")),
            ("angel", Loc.t("天使小猫互动（双层蓝框）", "Angel Cat (Double Frame)"))
        ]
        let colorPresets: [(name: String, hex: String)] = [
            (Loc.t("深海蓝", "Deep Blue"), "#1D4ED8"),
            (Loc.t("亮海蓝", "Sky Blue"), "#38BDF8"),
            (Loc.t("极光紫", "Aurora Purple"), "#7C3AED"),
            (Loc.t("樱花粉", "Sakura Pink"), "#EC4899"),
            (Loc.t("芙宁娜金", "Furina Gold"), "#D97706"),
            (Loc.t("翡翠绿", "Emerald Green"), "#10B981"),
            (Loc.t("纯净白", "Pure White"), "#FFFFFF")
        ]
        let systemPetFonts = ["", "PingFang SC", "Hiragino Sans GB", "STHeiti", "Songti SC", "Helvetica Neue", "Avenir Next", "SF Pro"]

        return VStack(alignment: .leading, spacing: 16) {
            // 3B.1 核心控制与尺寸/风格
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(Loc.t("桌面宠物（看板娘）", "Desktop Pet (Furina)"), systemImage: "pawprint.fill")
                            .font(.system(size: 15, weight: .bold))
                        Text(Loc.t("在桌面悬浮展示芙宁娜动态看板娘，支持律动同步、拖拽定位与快捷播放控制。", "Floating animated Furina companion with beat-synced motion, drag positioning, and quick playback controls."))
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Text(isShown ? Loc.t("已显示", "Visible") : Loc.t("已隐藏", "Hidden"))
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(isShown ? Color.green.opacity(0.20) : rowBg)
                        .foregroundColor(isShown ? .green : .secondary)
                        .cornerRadius(999)
                }

                HStack(spacing: 10) {
                    Button {
                        vm.settings.desktopPet.visible.toggle()
                        vm.petWindowVisible = vm.settings.desktopPet.visible
                        vm.notifyPetSettingsChanged()
                    } label: {
                        Label(
                            isShown ? Loc.t("隐藏看板娘", "Hide Pet") : Loc.t("显示看板娘", "Show Pet"),
                            systemImage: isShown ? "eye.slash.fill" : "eye.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(isShown ? .secondary : .accentColor)
                    .controlSize(.small)

                    Button {
                        vm.requestPetResetPosition()
                    } label: {
                        Label(Loc.t("重置位置", "Reset Position"), systemImage: "scope")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        vm.settings.desktopPet.showLyricsBubble.toggle()
                        vm.notifyPetSettingsChanged()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: pet.showLyricsBubble ? "text.bubble.fill" : "text.bubble")
                            Text(Loc.t("看板娘歌词气泡", "Lyric Bubble") + ": " + (pet.showLyricsBubble ? Loc.t("开", "On") : Loc.t("关", "Off")))
                        }
                        .font(.system(size: 11.5, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(pet.showLyricsBubble ? Color(red: 0.20, green: 0.58, blue: 0.96).opacity(0.26) : rowBg)
                        .foregroundColor(pet.showLyricsBubble ? Color(red: 0.55, green: 0.88, blue: 1.0) : .primary.opacity(0.75))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .stroke(pet.showLyricsBubble ? Color(red: 0.45, green: 0.82, blue: 1.0).opacity(0.65) : borderStroke, lineWidth: 1)
                        )
                        .cornerRadius(7)
                    }
                    .buttonStyle(.plain)
                }

                Divider().background(borderStroke)

                HStack(spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(Loc.t("宠物大小", "Pet Size")).font(.system(size: 12))
                            Spacer()
                            Text("\(Int((min(max(pet.petScale, 0.10), 2.00) * 100).rounded()))%")
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundColor(.accentColor)
                        }
                        Slider(value: bindingPet(\.petScale), in: 0.10...2.00, step: 0.05)
                        HStack {
                            Text("10%")
                            Spacer()
                            Text("200%")
                        }
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundColor(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(Loc.t("GIF 播放速度", "GIF Speed")).font(.system(size: 12))
                            Spacer()
                            Text("\(Int((pet.gifSpeed * 100).rounded()))%")
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundColor(.accentColor)
                        }
                        Slider(value: bindingPet(\.gifSpeed), in: 0.3...2.0, step: 0.05)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(Loc.t("歌词气泡大小", "Bubble Size")).font(.system(size: 12))
                            Spacer()
                            Text("\(Int((pet.bubbleSize * 100).rounded()))%")
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundColor(.accentColor)
                        }
                        Slider(value: bindingPet(\.bubbleSize), in: 0.6...1.6, step: 0.05)
                    }
                }

                HStack(spacing: 12) {
                    Text(Loc.t("歌词气泡样式", "Bubble Style"))
                        .font(.system(size: 12.5))
                        .frame(width: 110, alignment: .leading)
                    Picker("", selection: bindingPet(\.bubbleStyle)) {
                        ForEach(bubbleStyles, id: \.id) { item in
                            Text(item.title).tag(item.id)
                        }
                    }
                    .frame(maxWidth: 320)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBg)
            .cornerRadius(12)

            // 3B.1B 看板娘形象预设
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Label(Loc.t("看板娘形象预设", "Character Presets"), systemImage: "person.crop.rectangle.stack")
                            .font(.system(size: 15, weight: .bold))
                        Text(Loc.t("选择内置动态形象，待机 / 音乐律动 / 点击互动三态 GIF 将自动对应切换。", "Choose a built-in animated character preset with matched idle, groove, and click GIF states."))
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Text(PetCharacterPreset.resolve(pet.petPreset).displayTitle)
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.18))
                        .foregroundColor(.accentColor)
                        .cornerRadius(999)
                }

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 10),
                        GridItem(.flexible(), spacing: 10),
                        GridItem(.flexible(), spacing: 10)
                    ],
                    spacing: 10
                ) {
                    ForEach(PetCharacterPreset.allPresets) { preset in
                        let isSelected = (pet.petPreset == preset.id) || (pet.petPreset.isEmpty && preset.id == "furina_preview")
                        Button {
                            if vm.settings.desktopPet.petPreset != preset.id {
                                vm.settings.desktopPet.idleGifPath = ""
                                vm.settings.desktopPet.grooveGifPath = ""
                                vm.settings.desktopPet.clickGifPath = ""
                            }
                            vm.settings.desktopPet.petPreset = preset.id
                            vm.petPreviewState = nil
                            vm.objectWillChange.send()
                            vm.notifyPetSettingsChanged()
                        } label: {
                            HStack(spacing: 10) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color.black.opacity(0.18))
                                        .frame(width: 52, height: 52)
                                    if let thumb = PetResourceLoader.firstFrameImage(forResource: preset.idleResource) {
                                        Image(nsImage: thumb)
                                            .resizable()
                                            .interpolation(.high)
                                            .aspectRatio(contentMode: .fit)
                                            .frame(width: 46, height: 46)
                                    } else {
                                        Image(systemName: "sparkles")
                                            .font(.system(size: 18))
                                            .foregroundColor(.secondary)
                                    }
                                }

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(preset.displayTitle)
                                        .font(.system(size: 12.5, weight: isSelected ? .bold : .semibold))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                    Text(preset.displaySubtitle)
                                        .font(.system(size: 10.5))
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)

                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 14))
                                        .foregroundColor(.accentColor)
                                }
                            }
                            .padding(10)
                            .background(isSelected ? Color.accentColor.opacity(0.14) : rowBg)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(isSelected ? Color.accentColor.opacity(0.70) : borderStroke, lineWidth: isSelected ? 1.5 : 1.0)
                            )
                            .cornerRadius(10)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBg)
            .cornerRadius(12)

            // 3B.2 桌宠歌词外观样式
            VStack(alignment: .leading, spacing: 14) {
                Label(Loc.t("桌宠歌词外观样式", "Pet Lyric Bubble Appearance"), systemImage: "paintbrush.pointed.fill")
                    .font(.system(size: 15, weight: .bold))

                HStack(spacing: 10) {
                    Text(Loc.t("系统歌词字体", "System Font"))
                        .font(.system(size: 12.5))
                        .frame(width: 110, alignment: .leading)

                    let fontOptions = systemPetFonts.contains(pet.fontFamily) ? systemPetFonts : (systemPetFonts + [pet.fontFamily])
                    Picker("", selection: bindingPet(\.fontFamily)) {
                        ForEach(fontOptions, id: \.self) { fam in
                            Text(fam.isEmpty ? Loc.t("系统默认", "System Default") : fam).tag(fam)
                        }
                    }
                    .frame(maxWidth: 210)

                    Button(Loc.t("导入自定义字体 (.ttf / .otf)", "Import Custom Font (.ttf / .otf)")) {
                        pickPetCustomFont()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button(Loc.t("恢复系统字体", "Use System Font")) {
                        vm.settings.desktopPet.customFontPath = ""
                        vm.notifyPetSettingsChanged()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(pet.customFontPath.isEmpty)
                }

                HStack(spacing: 8) {
                    Text(Loc.t("当前生效字体：", "Active Font:"))
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                    if !pet.customFontPath.isEmpty {
                        Text(URL(fileURLWithPath: pet.customFontPath).lastPathComponent + " " + Loc.t("(自定义字体)", "(Custom)"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.accentColor)
                    } else {
                        Text(pet.fontFamily.isEmpty ? Loc.t("系统默认 (SF Pro / 苹方)", "System Default (SF Pro)") : pet.fontFamily)
                            .font(.system(size: 11.5, weight: .medium))
                    }
                }

                HStack(spacing: 12) {
                    Text(Loc.t("歌词透明度", "Text Opacity"))
                        .font(.system(size: 12.5))
                        .frame(width: 110, alignment: .leading)
                    Slider(value: bindingPet(\.textOpacity), in: 0.25...1.0, step: 0.05)
                        .frame(maxWidth: 260)
                    Text("\(Int((pet.textOpacity * 100).rounded()))%")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .frame(width: 48, alignment: .trailing)
                }

                Divider().background(borderStroke)

                petColorRow(
                    title: Loc.t("歌词文字颜色", "Lyric Text Color"),
                    selection: bindingPet(\.textColorHex),
                    presets: colorPresets
                )

                petColorRow(
                    title: Loc.t("渐变副色", "Gradient Secondary"),
                    selection: bindingPet(\.gradientSecondaryHex),
                    presets: colorPresets
                )

                HStack(spacing: 24) {
                    Toggle(Loc.t("启用歌词渐变色", "Enable Text Gradient"), isOn: bindingPet(\.gradientEnabled))
                        .toggleStyle(.switch)
                        .controlSize(.small)

                    Toggle(Loc.t("当前播放歌词高亮", "Highlight Active Lyric"), isOn: bindingPet(\.highlightEnabled))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                if pet.highlightEnabled {
                    petColorRow(
                        title: Loc.t("高亮颜色", "Highlight Color"),
                        selection: bindingPet(\.highlightColorHex),
                        presets: colorPresets
                    )
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBg)
            .cornerRadius(12)

            // 3B.3 自定义动画 (GIF) 与三态对应校验
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(Loc.t("自定义动画与三态校验 (GIF)", "Custom Animations & State Test"), systemImage: "film.stack")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    let activeStateLabel: String = {
                        if let prev = vm.petPreviewState {
                            switch prev {
                            case .idle: return Loc.t("状态预览：待机", "Preview: Idle")
                            case .groove: return Loc.t("状态预览：律动", "Preview: Groove")
                            case .click: return Loc.t("状态预览：点击", "Preview: Click")
                            }
                        }
                        return vm.isPlaying ? Loc.t("当前跟随：律动（播放中）", "Live: Groove (Playing)") : Loc.t("当前跟随：待机（未播放）", "Live: Idle (Standby)")
                    }()
                    Text(activeStateLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                }

                HStack(spacing: 8) {
                    Text(Loc.t("动作测试:", "Test State:"))
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)

                    Button(Loc.t("预览待机", "Preview Idle")) {
                        vm.setPetPreviewState(.idle)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)

                    Button(Loc.t("预览律动", "Preview Groove")) {
                        vm.setPetPreviewState(.groove)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)

                    Button(Loc.t("触发点击互动", "Trigger Click")) {
                        vm.triggerPetClickPreview()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)

                    if vm.petPreviewState != nil {
                        Button(Loc.t("恢复自动跟随", "Auto Follow")) {
                            vm.setPetPreviewState(nil)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }

                petGifPathRow(
                    title: Loc.t("待机 GIF", "Idle GIF"),
                    fallbackPresetResource: PetCharacterPreset.resolve(pet.petPreset).idleResource,
                    path: bindingPet(\.idleGifPath)
                )
                petGifPathRow(
                    title: Loc.t("律动 GIF", "Groove GIF"),
                    fallbackPresetResource: PetCharacterPreset.resolve(pet.petPreset).grooveResource,
                    path: bindingPet(\.grooveGifPath)
                )
                petGifPathRow(
                    title: Loc.t("点击 GIF", "Click GIF"),
                    fallbackPresetResource: PetCharacterPreset.resolve(pet.petPreset).clickResource,
                    path: bindingPet(\.clickGifPath)
                )
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBg)
            .cornerRadius(12)
        }
    }

    private func bindingPet<Value>(_ keyPath: WritableKeyPath<DesktopPetSettingsModel, Value>) -> Binding<Value> {
        Binding(
            get: { vm.settings.desktopPet[keyPath: keyPath] },
            set: { newValue in
                vm.settings.desktopPet[keyPath: keyPath] = newValue
                vm.notifyPetSettingsChanged()
            }
        )
    }

    private func petColorRow(
        title: String,
        selection: Binding<String>,
        presets: [(name: String, hex: String)]
    ) -> some View {
        let knownHexes = Set(presets.map { $0.hex.uppercased() })
        let currentUpper = selection.wrappedValue.uppercased()

        return HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 12.5))
                .frame(width: 110, alignment: .leading)

            Picker("", selection: selection) {
                ForEach(presets, id: \.hex) { item in
                    Text("\(item.name) \(item.hex)").tag(item.hex)
                }
                if !knownHexes.contains(currentUpper) && !selection.wrappedValue.isEmpty {
                    Text(Loc.t("自定义", "Custom") + " \(selection.wrappedValue)").tag(selection.wrappedValue)
                }
            }
            .frame(width: 210)

            HStack(spacing: 7) {
                ForEach(presets, id: \.hex) { item in
                    let isSelected = currentUpper == item.hex.uppercased()
                    Button {
                        selection.wrappedValue = item.hex
                    } label: {
                        Circle()
                            .fill(Color(hex: item.hex, fallback: .white))
                            .frame(width: 18, height: 18)
                            .overlay(
                                Circle()
                                    .stroke(isSelected ? Color.accentColor : Color.gray.opacity(0.45), lineWidth: isSelected ? 2.2 : 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .help(item.name)
                }
            }

            ColorPicker("", selection: Binding(
                get: { Color(hex: selection.wrappedValue, fallback: .white) },
                set: { selection.wrappedValue = $0.toHexString() ?? selection.wrappedValue }
            ))
            .labelsHidden()
        }
    }

    private func petGifPathRow(title: String, fallbackPresetResource: String, path: Binding<String>) -> some View {
        let trimmed = path.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayName = trimmed.isEmpty
            ? Loc.t("预设内置 (\(fallbackPresetResource).gif)", "Preset (\(fallbackPresetResource).gif)")
            : URL(fileURLWithPath: trimmed).lastPathComponent

        return HStack(spacing: 10) {
            if let thumb = PetResourceLoader.firstFrameImage(forResource: fallbackPresetResource, customPath: trimmed) {
                Image(nsImage: thumb)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 26, height: 26)
                    .background(Color.black.opacity(0.15))
                    .cornerRadius(5)
            }

            Text(title)
                .font(.system(size: 12.5))
                .frame(width: 82, alignment: .leading)

            Text(displayName)
                .font(.system(size: 11.5, design: trimmed.isEmpty ? .default : .monospaced))
                .foregroundColor(trimmed.isEmpty ? .secondary : .primary)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(rowBg)
                .cornerRadius(7)

            Button(Loc.t("选择 GIF...", "Choose GIF...")) {
                pickPetGifFile(into: path)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button(Loc.t("恢复默认", "Reset")) {
                path.wrappedValue = ""
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(trimmed.isEmpty)
        }
    }

    private func pickPetCustomFont() {
        let panel = NSOpenPanel()
        panel.title = Loc.t("选择自定义字体文件", "Select Custom Font File")
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        var types: [UTType] = [.font]
        if let ttf = UTType(filenameExtension: "ttf") { types.append(ttf) }
        if let otf = UTType(filenameExtension: "otf") { types.append(otf) }
        panel.allowedContentTypes = types
        if panel.runModal() == .OK, let url = panel.url {
            vm.settings.desktopPet.customFontPath = url.path
            vm.notifyPetSettingsChanged()
        }
    }

    private func pickPetGifFile(into binding: Binding<String>) {
        let panel = NSOpenPanel()
        panel.title = Loc.t("选择桌面宠物 GIF 动画", "Select Desktop Pet GIF")
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.gif]
        if panel.runModal() == .OK, let url = panel.url {
            binding.wrappedValue = url.path
        }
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
        .background(cardBg)
        .cornerRadius(12)
    }

    private var storageCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            // 4.1 音乐库扫描、导入与大曲库去重管理
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(Loc.t("音乐库扫描、导入与目录管理", "Library Scan, Import & Folder Management"), systemImage: "music.note.house.fill")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    Text("\(vm.tracks.count) " + Loc.t("首曲目", "Tracks") + " · \(vm.settings.libraryFolders.count) " + Loc.t("个目录", "Folders"))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(rowBg)
                        .cornerRadius(6)
                }

                Toggle(isOn: Binding(
                    get: { vm.settings.deduplicateOnImport },
                    set: {
                        vm.settings.deduplicateOnImport = $0
                        SettingsStore.shared.save(vm.settings)
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Loc.t("大曲库分批并发导入与重复歌曲自动剔除", "Batched Concurrent Scan & Duplicate Removal"))
                        Text(Loc.t("导入或扫描文件夹时自动规范化路径并按（歌名+歌手+时长）剔除重复文件，采用 SQLite 事务批量写入优化万级曲库性能", "Deduplicates by canonical path & (title + artist + duration) using batched SQLite transactions"))
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                }
                .toggleStyle(.switch)

                HStack(spacing: 10) {
                    Button {
                        pickLibraryFolders()
                    } label: {
                        Label(Loc.t("添加并扫描目录...", "Add & Scan Folder..."), systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button {
                        pickSingleAudioFiles()
                    } label: {
                        Label(Loc.t("导入单曲文件...", "Import Files..."), systemImage: "doc.badge.plus")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        vm.rescanAllWatchedFolders()
                    } label: {
                        Label(Loc.t("全量重新扫描目录", "Rescan All Folders"), systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(vm.settings.libraryFolders.isEmpty || vm.libraryImportProgress != nil)
                }

                if let prog = vm.libraryImportProgress {
                    HStack(spacing: 10) {
                        ProgressView(value: prog)
                            .progressViewStyle(.linear)
                        Text("\(Int(prog * 100))%")
                            .font(.system(size: 11, design: .monospaced))
                            .frame(width: 38, alignment: .trailing)
                    }
                }

                if let summary = vm.libraryImportSummary {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.seal.fill").foregroundColor(.green)
                        Text(String(
                            format: Loc.t("最近导入：共发现 %d 个文件 · 新增 %d 首 · 更新 %d 首 · 剔除重复 %d 首 · 用时 %.2fs", "Last import: %d scanned, +%d new, %d updated, %d duplicates skipped (%.2fs)"),
                            summary.totalDiscovered, summary.importedCount, summary.updatedCount, summary.duplicateSkippedCount, summary.elapsedSeconds
                        ))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(rowBg)
                    .cornerRadius(7)
                }

                if !vm.settings.libraryFolders.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(vm.settings.libraryFolders, id: \.self) { folder in
                            let canon = LibraryStore.canonicalPath(for: folder)
                            let cnt = vm.tracks.filter { $0.filePath.hasPrefix(canon) }.count
                            HStack(spacing: 8) {
                                Image(systemName: "folder.fill")
                                    .font(.system(size: 12))
                                    .foregroundColor(.accentColor)
                                Text(folder)
                                    .font(.system(size: 11, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Text("\(cnt) " + Loc.t("首", "tracks"))
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundColor(.secondary)
                                Button {
                                    vm.removeWatchedFolder(folder)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11))
                                        .foregroundColor(.red.opacity(0.85))
                                }
                                .buttonStyle(.plain)
                                .help(Loc.t("从监听列表移除该目录", "Remove folder from watch list"))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(rowBg)
                            .cornerRadius(7)
                        }
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBg)
            .cornerRadius(12)

            // 4.2 音乐封面、元数据与歌词在线补全
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(Loc.t("音乐封面、元数据与歌词在线补全", "Online Cover, Metadata & Lyrics Enrichment"), systemImage: "wand.and.stars")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    Button {
                        vm.enrichMissingLibraryOnline(
                            includeMetadata: enrichIncludeMetadata,
                            includeArtwork: enrichIncludeArtwork,
                            includeLyrics: enrichIncludeLyrics
                        )
                    } label: {
                        HStack(spacing: 5) {
                            if vm.onlineEnrichProgress.isRunning {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "icloud.and.arrow.down.fill")
                            }
                            Text(Loc.t("一键在线补全缺失内容", "Enrich Missing Online"))
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(vm.onlineEnrichProgress.isRunning || vm.tracks.isEmpty)
                }

                HStack(spacing: 20) {
                    Toggle(Loc.t("补全缺失艺术家/专辑元数据", "Missing Metadata"), isOn: $enrichIncludeMetadata)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    Toggle(Loc.t("补全专辑封面图片", "Missing Artwork"), isOn: $enrichIncludeArtwork)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    Toggle(Loc.t("匹配并缓存网络歌词", "Missing Lyrics"), isOn: $enrichIncludeLyrics)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                if vm.onlineEnrichProgress.isRunning || vm.onlineEnrichProgress.total > 0 {
                    let p = vm.onlineEnrichProgress
                    VStack(alignment: .leading, spacing: 6) {
                        if p.total > 0 {
                            ProgressView(value: Double(p.processed), total: Double(max(1, p.total)))
                                .progressViewStyle(.linear)
                        }
                        HStack {
                            Text(p.isRunning
                                 ? Loc.t("正在处理 (\(p.processed)/\(p.total))：\(p.currentTrackTitle)", "Processing (\(p.processed)/\(p.total)): \(p.currentTrackTitle)")
                                 : Loc.t("最近补全统计：共扫描 \(p.total) 首", "Completed scan of \(p.total) tracks"))
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                            Spacer()
                            Text(Loc.t("封面 +\(p.enrichedArtworkCount) · 元数据 +\(p.enrichedMetadataCount) · 歌词 +\(p.enrichedLyricsCount)", "Art +\(p.enrichedArtworkCount) · Meta +\(p.enrichedMetadataCount) · Lrc +\(p.enrichedLyricsCount)"))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.green)
                        }
                    }
                    .padding(10)
                    .background(rowBg)
                    .cornerRadius(8)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBg)
            .cornerRadius(12)

            // 4.3 曲库维护：完整性检查 / 重建曲库 / 清除缓存 / 打开目录
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label(Loc.t("曲库维护与完整性诊断", "Library Maintenance & Diagnostics"), systemImage: "stethoscope")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    Text(String(format: Loc.t("当前缓存：%.2f MB", "Cache: %.2f MB"), Double(vm.cacheSizeBytes) / (1024.0 * 1024.0)))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(rowBg)
                        .cornerRadius(6)
                }

                Text(SettingsStore.shared.appSupportFolder.path)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary)

                HStack(spacing: 10) {
                    Button {
                        vm.runIntegrityCheck()
                    } label: {
                        HStack(spacing: 5) {
                            if vm.isCheckingIntegrity { ProgressView().controlSize(.small) } else { Image(systemName: "checkmark.shield") }
                            Text(Loc.t("曲库完整性检查", "Integrity Check"))
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(vm.isCheckingIntegrity)

                    Button {
                        showRebuildConfirm = true
                    } label: {
                        Label(Loc.t("重建曲库", "Rebuild Library"), systemImage: "arrow.triangle.2.circlepath.circle")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        showClearCacheConfirm = true
                    } label: {
                        Label(Loc.t("删除曲库数据缓存", "Clear Data Cache"), systemImage: "trash.slash")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button(Loc.t("在 Finder 中打开数据目录", "Open Data Folder")) {
                        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: SettingsStore.shared.appSupportFolder.path)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if let report = vm.integrityReport {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            tagBadge(Loc.t("总计 \(report.totalTracks)", "Total \(report.totalTracks)"), color: .blue)
                            tagBadge(Loc.t("正常 \(report.healthyCount)", "Healthy \(report.healthyCount)"), color: .green)
                            tagBadge(Loc.t("文件缺失 \(report.missingFiles.count)", "Missing \(report.missingFiles.count)"), color: report.missingFiles.isEmpty ? .gray : .red)
                            tagBadge(Loc.t("重复条目 \(report.duplicateTracks.count)", "Duplicates \(report.duplicateTracks.count)"), color: report.duplicateTracks.isEmpty ? .gray : .orange)
                            tagBadge(Loc.t("缺元数据 \(report.missingMetadataCount)", "No Meta \(report.missingMetadataCount)"), color: .yellow)
                            tagBadge(Loc.t("缺封面 \(report.missingArtworkCount)", "No Art \(report.missingArtworkCount)"), color: .purple)
                            tagBadge(Loc.t("缺歌词 \(report.missingLyricsCount)", "No Lrc \(report.missingLyricsCount)"), color: .teal)
                            Spacer()
                            if report.hasCleanableIssues {
                                Button(Loc.t("一键清理失效与重复条目", "Clean Invalid & Duplicates")) {
                                    vm.cleanIntegrityIssues()
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.orange)
                                .controlSize(.small)
                            }
                        }
                    }
                    .padding(10)
                    .background(rowBg)
                    .cornerRadius(8)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBg)
            .cornerRadius(12)
            .alert(Loc.t("确认重建曲库？", "Rebuild Library?"), isPresented: $showRebuildConfirm) {
                Button(Loc.t("取消", "Cancel"), role: .cancel) {}
                Button(Loc.t("立即重建", "Rebuild"), role: .destructive) {
                    vm.rebuildLibrary()
                }
            } message: {
                Text(Loc.t("将保留您的「我喜欢」收藏与播放次数统计，并从磁盘重新读取全部音频标签与规范化索引（同时剔除重复歌曲）。", "Keeps favorites and play counts, clears the index, and rescans all audio metadata cleanly."))
            }
            .alert(Loc.t("确认删除曲库数据缓存？", "Delete Library Data Caches?"), isPresented: $showClearCacheConfirm) {
                Button(Loc.t("取消", "Cancel"), role: .cancel) {}
                Button(Loc.t("删除缓存", "Clear Caches"), role: .destructive) {
                    vm.clearLibraryCaches()
                }
            } message: {
                Text(Loc.t("将清理本地缓存的在线封面图片、在线歌词缓存与网络响应缓存（不会删除您的本地音乐原文件或账号凭据）。", "Removes cached covers, lyrics cache, and URL cache without deleting source audio files."))
            }

            // 4.4 危险操作：重置软件为初始状态
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Label(Loc.t("重置软件为初始状态", "Reset Application to Initial State"), systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.red)
                        Text(Loc.t("清空所有曲库索引、播放历史、DSP 参数、壁纸与字体设置、流媒体登录凭据及本地缓存（不会删除磁盘上的原始音频文件）", "Clears all library entries, history, DSP/appearance settings, streaming credentials, and caches."))
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Button(role: .destructive) {
                        showResetAppConfirm = true
                    } label: {
                        Label(Loc.t("重置为初始状态", "Reset App"), systemImage: "arrow.counterclockwise")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .controlSize(.small)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.red.opacity(0.08))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.red.opacity(0.28), lineWidth: 1))
            .cornerRadius(12)
            .alert(Loc.t("确认将 FurinaPlayer 完全重置为初始状态？", "Reset FurinaPlayer to Initial State?"), isPresented: $showResetAppConfirm) {
                Button(Loc.t("取消", "Cancel"), role: .cancel) {}
                Button(Loc.t("确认全部重置", "Reset Everything"), role: .destructive) {
                    vm.resetApplicationToInitialState()
                }
            } message: {
                Text(Loc.t("此操作不可撤销：所有软件设置、DSP 方案、流媒体凭据、曲库记录与缓存都将被清空并恢复出厂默认配置。", "This action cannot be undone. All settings, library database, history, credentials, and caches will be wiped."))
            }
        }
    }

    private func pickLibraryFolders() {
        let panel = NSOpenPanel()
        panel.title = Loc.t("添加曲库文件夹", "Add Library Folder")
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        if panel.runModal() == .OK {
            vm.importFolders(panel.urls)
        }
    }

    private func pickSingleAudioFiles() {
        let panel = NSOpenPanel()
        panel.title = Loc.t("导入音频文件", "Import Audio Files")
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.audio]
        if panel.runModal() == .OK {
            vm.importFiles(panel.urls)
        }
    }

    private struct OpenSourceNoticeItem: Identifiable {
        let id = UUID()
        let name: String
        let license: String
        let description: String
    }

    private func loadAppLogoImage() -> NSImage? {
        if let url = Bundle.main.url(forResource: "AppLogo", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        let cwdLogo = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Sources/FurinaPlayerApp/Resources/AppLogo.png")
        if FileManager.default.fileExists(atPath: cwdLogo.path),
           let img = NSImage(contentsOf: cwdLogo) {
            return img
        }
        var dir = Bundle.main.bundleURL
        for _ in 0..<6 {
            dir.deleteLastPathComponent()
            let candidate = dir.appendingPathComponent("Sources/FurinaPlayerApp/Resources/AppLogo.png")
            if FileManager.default.fileExists(atPath: candidate.path),
               let img = NSImage(contentsOf: candidate) {
                return img
            }
        }
        return NSApp.applicationIconImage
    }

    private func openCrashLogsFolder() {
        let fm = FileManager.default
        let diagURL = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports", isDirectory: true)
        if fm.fileExists(atPath: diagURL.path) {
            NSWorkspace.shared.open(diagURL)
        } else {
            let logsURL = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs", isDirectory: true)
            NSWorkspace.shared.open(logsURL)
        }
    }

    private var aboutCard: some View {
        let notices: [OpenSourceNoticeItem] = [
            OpenSourceNoticeItem(
                name: "Apple macOS SDK & Swift",
                license: "Apache 2.0 / Apple SDK",
                description: Loc.t("原生 Swift 5.9、SwiftUI 与 AppKit 桌面界面框架，支持 Apple Silicon 与 Intel 通用二进制。", "Native Swift 5.9, SwiftUI, and AppKit desktop framework for Universal macOS binaries.")
            ),
            OpenSourceNoticeItem(
                name: "CoreAudio / AudioToolbox / AudioUnit / AVFoundation",
                license: "Apple System Frameworks",
                description: Loc.t("低延迟 AUHAL 共享与独占 (Hog) 模式音频输出引擎及多格式媒体解码管线。", "Low-latency AUHAL shared/exclusive audio output and multi-format media decoding pipeline.")
            ),
            OpenSourceNoticeItem(
                name: "Accelerate vDSP",
                license: "Apple System Framework",
                description: Loc.t("硬件加速 FFT 频谱变换、向量卷积与实时音频信号处理。", "Hardware-accelerated FFT, vector convolution, and real-time audio signal math.")
            ),
            OpenSourceNoticeItem(
                name: "Metal & MetalKit",
                license: "Apple System Frameworks",
                description: Loc.t("GPU 加速高精度音频波形、频谱与声场视觉渲染。", "GPU-accelerated spectrum, scope, and visual metering.")
            ),
            OpenSourceNoticeItem(
                name: "WebKit (WKWebView)",
                license: "LGPL / BSD / Apple SDK",
                description: Loc.t("驱动 Audition DAW 与 PowerPoint 风格等多主题播放与歌词交互舞台。", "Powers Audition DAW and PowerPoint multi-theme Now Playing lyric views.")
            ),
            OpenSourceNoticeItem(
                name: "SQLite",
                license: "Public Domain",
                description: Loc.t("事务型本地曲库索引、播放历史与听感数据持久化引擎。", "Transactional local music library, playback history, and metadata persistence.")
            ),
            OpenSourceNoticeItem(
                name: "OPRA & AutoEq Database",
                license: "CC BY-SA 4.0",
                description: Loc.t("内置 600+ 耳机型号频响校正数据与参量均衡目标配置文件。", "Built-in 600+ headphone frequency response compensation profiles.")
            ),
            OpenSourceNoticeItem(
                name: "FFmpeg (Optional External CLI)",
                license: "LGPL v2.1 / GPL v3",
                description: Loc.t("按需调用本机已安装的 ffmpeg 执行扩展音频编码转换。", "Optional external CLI invoked for extended format transcoding when installed.")
            ),
            OpenSourceNoticeItem(
                name: "Online Lyrics & Metadata Public APIs",
                license: "Third-Party Web Services",
                description: Loc.t("集成 LRCLIB、NetEase、QQ Music 与 iTunes Search 用于在线歌词、封面及元数据补全。", "Integrates LRCLIB, NetEase, QQ Music, and iTunes Search for lyrics, covers, and metadata.")
            ),
            OpenSourceNoticeItem(
                name: "Audition & PowerPoint Web Themes",
                license: "Xeon Studio",
                description: Loc.t("专为 FurinaPlayer 设计的原生桌面播放视觉舞台主题。", "Custom Now Playing visual stage themes crafted for FurinaPlayer.")
            )
        ]

        return VStack(alignment: .leading, spacing: 16) {
            // 6.1 品牌头部与版本信息
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 16) {
                    if let logo = loadAppLogoImage() {
                        Image(nsImage: logo)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 68, height: 68)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(borderStroke, lineWidth: 1)
                            )
                            .shadow(color: Color.black.opacity(0.22), radius: 8, x: 0, y: 4)
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text(Loc.t("FurinaPlayer · 全格式无损音乐播放器", "FurinaPlayer · Lossless Audio Player"))
                            .font(.system(size: 18, weight: .bold))
                        Text(Loc.t("开发商：Xeon Studio", "Developer: Xeon Studio"))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(.secondary)
                        HStack(spacing: 12) {
                            Text(Loc.t("软件版本：", "Version: ") + AppVersionInfo.displayString)
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundColor(Color(red: 0.48, green: 0.86, blue: 1.0))
                        }
                        Text(Loc.t("运行环境：", "Runtime: ") + LiquidGlassSupport.osVersionString)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(Color(red: 0.35, green: 0.80, blue: 1.0))
                    }
                    Spacer()
                }

                Divider().background(borderStroke)

                VStack(alignment: .leading, spacing: 6) {
                    Text(Loc.t("核心技术栈", "Technology Stack"))
                        .font(.system(size: 12.5, weight: .bold))
                    Text(Loc.t(
                        "SwiftUI · AppKit · CoreAudio (AUHAL / AVFoundation) · Accelerate vDSP · Metal / MetalKit · C++20 实时 DSP · WebKit · SQLite",
                        "SwiftUI · AppKit · CoreAudio (AUHAL / AVFoundation) · Accelerate vDSP · Metal / MetalKit · C++20 Real-Time DSP · WebKit · SQLite"
                    ))
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundColor(Color(red: 0.45, green: 0.82, blue: 1.0))
                        .textSelection(.enabled)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(Loc.t("架构与功能说明", "Architecture & Capabilities"))
                        .font(.system(size: 12.5, weight: .bold))
                    Text(Loc.t(
                        "FurinaPlayer macOS 采用独立的 C++20 实时音频 DSP 引擎与 CoreAudio 渲染管线，集成 10 段参量均衡器与 Mix Assistant V2 智能调音、OPRA 600+ 耳机频响校正、3 引擎 Neoverb Pro FDN 混响（含双 3 段 EQ 与 Unmask/AutoCut）、最高 384 kHz 多相 SRC 升频、ECHO SDM 1-bit 调制与 DoP 封装、房间校正与 IR 脉冲卷积、WSOLA 变速变调、9 频点纯音测听、Insight Pro 五联分析仪、音频波形编辑器与标签工作台、多主题 WKWebView 歌词舞台、桌面悬浮歌词以及芙宁娜动态桌面看板娘。",
                        "FurinaPlayer macOS pairs an independent C++20 real-time DSP engine with CoreAudio output: 10-band Parametric EQ + Mix Assistant V2, OPRA 600+ headphone correction, 3-engine Neoverb Pro FDN reverb with Dual 3-Band EQ & Unmask/AutoCut, Polyphase SRC up to 384 kHz, ECHO SDM 1-bit modulation & DoP, Room Correction + IR convolution, WSOLA pitch/speed, 9-point Pure-Tone Audiometry, Insight Pro 5-panel analyzer, Audio Waveform Editor & Tag Workbench, multi-theme WKWebView lyrics, Desktop Lyrics, and Animated Furina Desktop Pet."
                    ))
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }

                HStack {
                    Button {
                        openCrashLogsFolder()
                    } label: {
                        Label(Loc.t("打开崩溃日志文件夹", "Open Crash Logs Folder"), systemImage: "folder.badge.gearshape")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Text("~/Library/Logs/DiagnosticReports")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBg)
            .cornerRadius(12)

            // 6.2 开源库与许可
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(Loc.t("开源库与许可：", "Open-Source Libraries & Licenses:"), systemImage: "doc.text.fill")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    Text("\(notices.count) " + Loc.t("项组件声明", "Components"))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(notices) { item in
                            HStack(alignment: .top, spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 8) {
                                        Text(item.name)
                                            .font(.system(size: 12.5, weight: .semibold))
                                        Text(item.license)
                                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(Color.accentColor.opacity(0.18))
                                            .foregroundColor(.accentColor)
                                            .cornerRadius(4)
                                    }
                                    Text(item.description)
                                        .font(.system(size: 11))
                                        .foregroundColor(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(rowBg)
                            .cornerRadius(8)
                        }
                    }
                }
                .frame(maxHeight: 420)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBg)
            .cornerRadius(12)
        }
    }
}
