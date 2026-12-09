import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct RootSplitView: View {
    @ObservedObject var vm: PlayerViewModel
    let onTogglePet: () -> Void
    @State private var showQueuePopover = false
    @State private var showAudioOutputPopover = false

    var body: some View {
        ZStack {
            // Whole-window Liquid Glass backdrop matching ECHO
            LiquidGlassBackground(
                material: .hudWindow,
                blendingMode: .behindWindow,
                isEnabled: vm.settings.preferLiquidGlass,
                fallbackColor: NSColor(calibratedRed: 0.06, green: 0.08, blue: 0.14, alpha: 0.96)
            )
            .ignoresSafeArea()

            // Subtle ambient radial sheen so Liquid Glass feels alive on any wallpaper
            RadialGradient(
                colors: [Color(red: 0.14, green: 0.32, blue: 0.68).opacity(0.22), Color.clear],
                center: .topTrailing,
                startRadius: 40,
                endRadius: 680
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    sidebarView
                        .frame(width: 214)

                    Divider()
                        .background(Color.white.opacity(0.08))

                    VStack(spacing: 0) {
                        topUtilityBar
                        mainContentView
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }

                Divider()
                    .background(Color.white.opacity(0.10))

                bottomPlayerBar
            }
        }
        .preferredColorScheme(.dark)
    }

    private var topUtilityBar: some View {
        HStack(spacing: 10) {
            Spacer()
            Button {
                vm.selectedTab = .library
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.75))
                    .frame(width: 26, height: 26)
                    .background(Color.white.opacity(0.06))
                    .cornerRadius(6)
            }
            .buttonStyle(.plain)
            .help(Loc.t("搜索曲库", "Search Library"))

            Button(action: openAudioFilePanel) {
                Image(systemName: "plus")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.75))
                    .frame(width: 26, height: 26)
                    .background(Color.white.opacity(0.06))
                    .cornerRadius(6)
            }
            .buttonStyle(.plain)
            .help(Loc.t("打开音频文件", "Open Audio File"))

            Button(action: onTogglePet) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12))
                    .foregroundColor(vm.petWindowVisible ? Color(red: 0.35, green: 0.82, blue: 1.0) : .white.opacity(0.75))
                    .frame(width: 26, height: 26)
                    .background(vm.petWindowVisible ? Color.blue.opacity(0.28) : Color.white.opacity(0.06))
                    .cornerRadius(6)
            }
            .buttonStyle(.plain)
            .help(Loc.t("切换桌面宠物", "Toggle Desktop Pet"))

            Button {
                vm.selectedTab = .settings
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.75))
                    .frame(width: 26, height: 26)
                    .background(Color.white.opacity(0.06))
                    .cornerRadius(6)
            }
            .buttonStyle(.plain)
            .help(Loc.t("系统设置", "Settings"))
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .padding(.bottom, 2)
    }

    private var sidebarView: some View {
        ZStack {
            LiquidGlassBackground(
                material: .sidebar,
                blendingMode: .behindWindow,
                isEnabled: vm.settings.preferLiquidGlass,
                fallbackColor: NSColor(calibratedRed: 0.08, green: 0.10, blue: 0.16, alpha: 0.96)
            )

            VStack(alignment: .leading, spacing: 3) {
                Spacer().frame(height: 22)

                // Brand header matching ECHO top-left
                HStack(spacing: 8) {
                    Image(systemName: "waveform.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(LinearGradient(colors: [Color(red: 0.25, green: 0.78, blue: 1.0), Color(red: 0.42, green: 0.45, blue: 1.0)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Text("FurinaPlayer")
                        .font(.system(size: 14, weight: .bold))
                    Text("macOS")
                        .font(.system(size: 9.5, weight: .semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.10))
                        .cornerRadius(4)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 6)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 2) {
                        sidebarButton(tab: .home, icon: "house.fill", title: Loc.t("主页", "Home"))
                        sidebarButton(tab: .library, icon: "music.note", title: Loc.t("歌曲", "Songs"))
                        sidebarButton(tab: .albums, icon: "opticaldisc", title: Loc.t("专辑", "Albums"))
                        sidebarButton(tab: .artists, icon: "person.2", title: Loc.t("艺术家", "Artists"))
                        sidebarButton(tab: .folders, icon: "folder", title: Loc.t("文件夹", "Folders"))

                        Divider().background(Color.white.opacity(0.08)).padding(.vertical, 4).padding(.horizontal, 12)

                        sidebarButton(tab: .streaming, icon: "globe", title: Loc.t("在线流媒体", "Streaming"))
                        sidebarButton(tab: .dsp, icon: "slider.horizontal.3", title: Loc.t("声音增益与处理", "Sound Gain & DSP"))
                        sidebarButton(tab: .editor, icon: "waveform", title: Loc.t("音频编辑器", "Audio Editor"))
                        sidebarButton(tab: .converter, icon: "arrow.triangle.2.circlepath", title: Loc.t("转换与测听", "Convert & Hearing"))

                        Divider().background(Color.white.opacity(0.08)).padding(.vertical, 4).padding(.horizontal, 12)

                        sidebarButton(tab: .queue, icon: "list.bullet", title: Loc.t("队列", "Queue"))
                        sidebarButton(tab: .history, icon: "clock", title: Loc.t("历史", "History"))
                        sidebarButton(tab: .nowPlaying, icon: "sparkles.tv", title: Loc.t("沉浸歌词", "Lyrics"))
                    }
                }
                .transparentScrollBackground()

                Divider().background(Color.white.opacity(0.08)).padding(.horizontal, 12)

                sidebarButton(tab: .favorites, icon: "heart", title: Loc.t("我喜欢", "Favorites"))
                sidebarButton(tab: .settings, icon: "gearshape", title: Loc.t("设置", "Settings"))

                HStack(spacing: 6) {
                    Circle()
                        .fill(vm.isPlaying ? Color.green : Color.gray.opacity(0.6))
                        .frame(width: 6, height: 6)
                    Text(vm.settings.outputMode == .coreAudioExclusive ? "CoreAudio Hog" : "CoreAudio")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(.secondary)
                    Spacer()
                    Text("\(Int(vm.activeSampleRate / 1000))k")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
        }
    }

    private func sidebarButton(tab: AppTab, icon: String, title: String) -> some View {
        let selected = vm.selectedTab == tab
        return Button {
            withAnimation(.easeInOut(duration: 0.14)) {
                vm.selectedTab = tab
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                Spacer()
            }
            .foregroundColor(selected ? .white : .white.opacity(0.76))
            .padding(.horizontal, 11)
            .padding(.vertical, 5.5)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(selected ? Color(red: 0.22, green: 0.56, blue: 1.0).opacity(0.28) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(selected ? Color(red: 0.38, green: 0.75, blue: 1.0).opacity(0.32) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
    }

    @ViewBuilder
    private var mainContentView: some View {
        switch vm.selectedTab {
        case .home: HomeView(vm: vm, onOpenFile: openAudioFilePanel, onOpenFolder: openFolderPanel)
        case .library: LibraryBrowseView(vm: vm, onOpenFolder: openFolderPanel)
        case .albums: AlbumsView(vm: vm)
        case .artists: ArtistsView(vm: vm)
        case .folders: FoldersView(vm: vm, onOpenFolder: openFolderPanel)
        case .nowPlaying: NowPlayingView(vm: vm)
        case .dsp: SoundGainProcessingView(vm: vm)
        case .editor: AudioEditorView(vm: vm)
        case .converter: ConverterView(vm: vm)
        case .streaming: StreamingView(vm: vm)
        case .queue: QueuePageView(vm: vm)
        case .history: HistoryView(vm: vm)
        case .favorites: FavoritesView(vm: vm)
        case .settings: SettingsView(vm: vm)
        }
    }

    private var bottomPlayerBar: some View {
        ZStack {
            LiquidGlassBackground(
                material: .hudWindow,
                blendingMode: .withinWindow,
                isEnabled: vm.settings.preferLiquidGlass,
                fallbackColor: NSColor(calibratedRed: 0.08, green: 0.10, blue: 0.17, alpha: 0.98)
            )

            HStack(spacing: 16) {
                // Left: Cover + Track Info + Favorite + Format Pill
                HStack(spacing: 10) {
                    CoverTileView(track: vm.currentTrack, artwork: vm.currentArtwork, size: 46)
                        .onTapGesture {
                            vm.selectedTab = .nowPlaying
                        }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(vm.currentTrack?.title ?? Loc.t("未选择曲目", "No Track Selected"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            Text(vm.currentTrack?.artist ?? Loc.t("打开音频开始播放", "Ready"))
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                            if let fmt = vm.currentTrack?.format {
                                Text(fmt)
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(Color.yellow.opacity(0.22))
                                    .foregroundColor(Color.yellow)
                                    .cornerRadius(3)
                            }
                        }
                    }

                    if let track = vm.currentTrack {
                        Button {
                            vm.toggleFavorite(track: track)
                        } label: {
                            Image(systemName: track.isFavorite ? "heart.fill" : "heart")
                                .font(.system(size: 13))
                                .foregroundColor(track.isFavorite ? .pink : .secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(width: 260, alignment: .leading)

                // Center: Transport + Thin Scrubber matching ECHO screenshot
                VStack(spacing: 5) {
                    HStack(spacing: 18) {
                        Button {
                            vm.isShuffleEnabled.toggle()
                        } label: {
                            Image(systemName: "shuffle")
                                .font(.system(size: 12))
                                .foregroundColor(vm.isShuffleEnabled ? Color(red: 0.35, green: 0.80, blue: 1.0) : .white.opacity(0.65))
                        }
                        .buttonStyle(.plain)

                        Button(action: { vm.playPrevious() }) {
                            Image(systemName: "backward.fill")
                                .font(.system(size: 14))
                        }
                        .buttonStyle(.plain)

                        Button(action: { vm.togglePlayPause() }) {
                            Image(systemName: vm.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 28))
                                .foregroundColor(.white)
                        }
                        .buttonStyle(.plain)

                        Button(action: { vm.playNext() }) {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 14))
                        }
                        .buttonStyle(.plain)

                        Button {
                            vm.isRepeatEnabled.toggle()
                        } label: {
                            Image(systemName: "repeat")
                                .font(.system(size: 12))
                                .foregroundColor(vm.isRepeatEnabled ? Color(red: 0.35, green: 0.80, blue: 1.0) : .white.opacity(0.65))
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 8) {
                        Text(formatTime(vm.currentTime))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.secondary)
                            .frame(width: 38, alignment: .trailing)

                        Slider(
                            value: Binding(
                                get: { vm.currentTime },
                                set: { newVal in vm.currentTime = newVal }
                            ),
                            in: 0...max(vm.duration, 1.0),
                            onEditingChanged: { editing in
                                if editing {
                                    vm.beginSeek()
                                } else {
                                    vm.commitSeek(to: vm.currentTime)
                                }
                            }
                        )
                        .controlSize(.mini)

                        Text(formatTime(vm.duration))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.secondary)
                            .frame(width: 38, alignment: .leading)
                    }
                }
                .frame(maxWidth: .infinity)

                // Right: Output Drawer, Queue Drawer, Gain Shortcut & Volume
                HStack(spacing: 10) {
                    Button {
                        showAudioOutputPopover.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "hifispeaker.fill").font(.system(size: 10))
                            Text(vm.settings.outputMode == .coreAudioExclusive ? "Hog" : "\(Int(vm.activeSampleRate / 1000))k")
                                .font(.system(size: 10, design: .monospaced))
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(showAudioOutputPopover ? Color.blue.opacity(0.45) : Color.white.opacity(0.08))
                        .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showAudioOutputPopover, arrowEdge: .top) {
                        audioOutputPopoverView
                    }

                    Button {
                        showQueuePopover.toggle()
                    } label: {
                        Image(systemName: "list.bullet")
                            .font(.system(size: 12))
                            .padding(5)
                            .background(showQueuePopover ? Color.blue.opacity(0.45) : Color.white.opacity(0.08))
                            .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showQueuePopover, arrowEdge: .top) {
                        playbackQueuePopoverView
                    }

                    Button {
                        vm.selectedTab = .dsp
                    } label: {
                        Text(Loc.t("增益", "Gain"))
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background((vm.settings.dsp.eqEnabled || vm.settings.dsp.opraEnabled || vm.dspActive) ? Color.blue.opacity(0.45) : Color.white.opacity(0.08))
                            .cornerRadius(6)
                    }
                    .buttonStyle(.plain)

                    Image(systemName: vm.settings.volume < 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)

                    Slider(
                        value: Binding(
                            get: { Double(vm.settings.volume) },
                            set: { vm.setVolume(Float($0)) }
                        ),
                        in: 0...1
                    )
                    .frame(width: 78)
                    .controlSize(.small)
                }
                .frame(width: 262, alignment: .trailing)
            }
            .padding(.horizontal, 18)
        }
        .frame(height: 78)
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private func openAudioFilePanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.audio]
        if panel.runModal() == .OK {
            vm.importFiles(panel.urls)
        }
    }

    private func openFolderPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        if panel.runModal() == .OK {
            vm.importFolders(panel.urls)
        }
    }

    private var playbackQueuePopoverView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(Loc.t("播放队列 (\(vm.playbackQueue.count))", "Playback Queue (\(vm.playbackQueue.count))"))
                    .font(.system(size: 14, weight: .bold))
                Spacer()
                Button(Loc.t("清空", "Clear")) {
                    vm.playbackQueue.removeAll()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            }
            Divider()
            if vm.playbackQueue.isEmpty {
                Text(Loc.t("队列为空", "Queue is empty"))
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(vm.playbackQueue) { item in
                            let current = vm.currentTrack?.id == item.id
                            HStack {
                                Button {
                                    vm.playTrack(item)
                                } label: {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.title)
                                            .font(.system(size: 12, weight: current ? .semibold : .regular))
                                            .foregroundColor(current ? Color(red: 0.35, green: 0.8, blue: 1.0) : .white)
                                            .lineLimit(1)
                                        Text(item.artist)
                                            .font(.system(size: 10))
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    vm.playbackQueue.removeAll { $0.id == item.id }
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 10))
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(current ? Color.white.opacity(0.08) : Color.clear)
                            .cornerRadius(6)
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 300, height: 340)
        .preferredColorScheme(.dark)
    }

    private var audioOutputPopoverView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(Loc.t("音频输出快捷控制", "Audio Output Quick Control"))
                .font(.system(size: 14, weight: .bold))
            Divider()
            Picker(Loc.t("模式", "Mode"), selection: Binding(
                get: { vm.settings.outputMode },
                set: { vm.settings.outputMode = $0; SettingsStore.shared.save(vm.settings) }
            )) {
                ForEach(MacOutputMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            Picker(Loc.t("设备", "Device"), selection: Binding(
                get: { vm.settings.selectedDeviceID },
                set: { vm.settings.selectedDeviceID = $0; SettingsStore.shared.save(vm.settings) }
            )) {
                Text(Loc.t("系统默认", "System Default")).tag(UInt32(0))
                ForEach(vm.devices) { dev in
                    Text("\(dev.name)").tag(dev.id)
                }
            }
            HStack {
                Text(Loc.t("当前采样率", "Sample Rate"))
                    .font(.system(size: 11)).foregroundColor(.secondary)
                Spacer()
                Text("\(Int(vm.activeSampleRate)) Hz")
                    .font(.system(size: 11, design: .monospaced))
            }
            HStack {
                Text(Loc.t("声音增益与处理", "Gain & DSP"))
                    .font(.system(size: 11)).foregroundColor(.secondary)
                Spacer()
                Text(vm.dspActive ? Loc.t("已激活", "Active") : Loc.t("旁路", "Bypassed"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(vm.dspActive ? .green : .secondary)
            }
        }
        .padding(14)
        .frame(width: 300)
        .preferredColorScheme(.dark)
    }
}
