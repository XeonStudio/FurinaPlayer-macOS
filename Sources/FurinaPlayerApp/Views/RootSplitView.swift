import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct RootSplitView: View {
    @ObservedObject var vm: PlayerViewModel
    let onTogglePet: () -> Void
    @State private var showQueuePopover = false
    @State private var showAudioOutputPopover = false
    @State private var showPlaybackToolboxPopover = false
    @State private var loadedWallpaperImage: NSImage? = nil
    @State private var loadedWallpaperPath: String = ""

    private var glassOverlaySurface: Color {
        vm.isLightAppearance ? Color.black.opacity(0.08) : Color.white.opacity(0.08)
    }

    var body: some View {
        ZStack {
            // Standalone Liquid Glass backdrop unified across sidebar, content, and player bar
            LiquidGlassBackground(
                material: vm.isLightAppearance ? .underWindowBackground : .hudWindow,
                blendingMode: .behindWindow,
                isEnabled: vm.settings.preferLiquidGlass,
                isLight: vm.isLightAppearance,
                fallbackColor: vm.isLightAppearance
                    ? NSColor(calibratedWhite: 0.94, alpha: 0.92)
                    : NSColor(calibratedRed: 0.06, green: 0.08, blue: 0.14, alpha: 0.96)
            )
            .ignoresSafeArea()
            .transaction { $0.animation = nil }

            if vm.isLightAppearance {
                Color.white.opacity(0.24)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            RadialGradient(
                colors: [
                    Color(red: 0.20, green: 0.50, blue: 0.92).opacity(vm.isLightAppearance ? 0.07 : 0.22),
                    Color.clear
                ],
                center: .topTrailing,
                startRadius: 40,
                endRadius: 680
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            if vm.settings.wallpaperKind != .none {
                GeometryReader { wpGeo in
                    customWallpaperLayer(size: wpGeo.size)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .transaction { $0.animation = nil }
            }

            let scale = CGFloat(min(max(vm.settings.uiScale, 0.80), 1.35))
            if abs(scale - 1.0) <= 0.01 {
                splitShellContent
            } else {
                GeometryReader { geo in
                    let invScale = 1.0 / scale
                    splitShellContent
                        .frame(width: geo.size.width * invScale, height: geo.size.height * invScale)
                        .scaleEffect(scale, anchor: .center)
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            }
        }
        .preferredColorScheme(vm.preferredSwiftUIScheme)
        .onAppear {
            syncCachedWallpaperImage()
        }
        .onChange(of: vm.settings.wallpaperPath) { _ in
            syncCachedWallpaperImage()
        }
        .onChange(of: vm.settings.wallpaperKind) { _ in
            syncCachedWallpaperImage()
        }
        .onChange(of: vm.snapshotOpenToolbox) { open in
            showPlaybackToolboxPopover = open
        }
    }

    private var splitShellContent: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                sidebarView
                    .frame(width: 214)

                Divider()
                    .background(vm.isLightAppearance ? Color.black.opacity(0.08) : Color.white.opacity(0.08))

                VStack(spacing: 0) {
                    if vm.selectedTab != .nowPlaying {
                        topUtilityBar
                    }
                    mainContentView
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .overlay(alignment: .topTrailing) {
                            if vm.selectedTab == .nowPlaying {
                                let isWebTheme = vm.nowPlayingLayout != .liquidGlass
                                VStack(spacing: 0) {
                                    HStack(spacing: 0) {
                                        Spacer(minLength: 0)
                                        utilityButtonsRow
                                            .padding(.horizontal, isWebTheme ? 10 : 14)
                                            .padding(.vertical, isWebTheme ? 3.5 : 5)
                                            .background(
                                                Capsule()
                                                    .fill(vm.isLightAppearance ? Color.white.opacity(0.32) : Color.black.opacity(0.36))
                                            )
                                            .overlay(
                                                Capsule()
                                                    .stroke(Color.white.opacity(0.16), lineWidth: 1)
                                            )
                                    }
                                    .padding(.top, isWebTheme ? 5 : 8)
                                    .padding(.trailing, isWebTheme ? 10 : 14)
                                    Spacer(minLength: 0)
                                }
                                .ignoresSafeArea(.container, edges: isWebTheme ? .top : [])
                            }
                        }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
                .background(vm.isLightAppearance ? Color.black.opacity(0.10) : Color.white.opacity(0.10))

            bottomPlayerBar
        }
        .font(AppFontHelper.font(
            family: vm.settings.uiFontFamily,
            size: CGFloat(13.0 + vm.settings.uiFontSizeOffset),
            bold: vm.settings.uiFontBold
        ))
        .foregroundColor(vm.settings.uiCustomTextColorHex.isEmpty
            ? nil
            : Color(hex: vm.settings.uiCustomTextColorHex, fallback: .primary))
    }

    private func syncCachedWallpaperImage() {
        let targetPath = vm.settings.wallpaperPath
        if vm.settings.wallpaperKind == .image && !targetPath.isEmpty {
            if loadedWallpaperPath != targetPath || loadedWallpaperImage == nil {
                loadedWallpaperPath = targetPath
                loadedWallpaperImage = NSImage(contentsOfFile: targetPath)
            }
        } else {
            loadedWallpaperPath = ""
            loadedWallpaperImage = nil
        }
    }

    @ViewBuilder
    private func customWallpaperLayer(size: CGSize) -> some View {
        if vm.settings.wallpaperKind == .image,
           let nsImage = loadedWallpaperImage {
            ZStack {
                Image(nsImage: nsImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .opacity(vm.settings.wallpaperOpacity)
                    .blur(radius: CGFloat(vm.settings.wallpaperBlur))
                Color.black.opacity(vm.settings.wallpaperDimming)
                    .frame(width: size.width, height: size.height)
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .allowsHitTesting(false)
        } else if vm.settings.wallpaperKind == .video,
                  !vm.settings.wallpaperPath.isEmpty,
                  FileManager.default.fileExists(atPath: vm.settings.wallpaperPath) {
            ZStack {
                LoopingVideoWallpaperView(url: URL(fileURLWithPath: vm.settings.wallpaperPath))
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .opacity(vm.settings.wallpaperOpacity)
                    .blur(radius: CGFloat(vm.settings.wallpaperBlur))
                Color.black.opacity(vm.settings.wallpaperDimming)
                    .frame(width: size.width, height: size.height)
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .allowsHitTesting(false)
        }
    }

    private var topUtilityBar: some View {
        HStack(spacing: 10) {
            Spacer()
            utilityButtonsRow
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .padding(.bottom, 2)
    }

    private var utilityButtonsRow: some View {
        HStack(spacing: 8) {
            Button {
                vm.cycleAppearanceMode()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: vm.settings.appearanceMode.sfSymbol)
                        .font(.system(size: 11.5))
                    Text(vm.settings.appearanceMode.localizedTitle)
                        .font(.system(size: 10.5, weight: .medium))
                }
                .foregroundColor(.primary.opacity(0.85))
                .padding(.horizontal, 8)
                .frame(height: 26)
                .background(glassOverlaySurface)
                .cornerRadius(6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(Loc.t("切换外观模式：自动 / 深色 / 浅色", "Switch Appearance: Auto / Dark / Light"))

            Button {
                vm.selectedTab = .library
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundColor(.primary.opacity(0.82))
                    .frame(width: 26, height: 26)
                    .background(glassOverlaySurface)
                    .cornerRadius(6)
            }
            .buttonStyle(.plain)
            .help(Loc.t("搜索曲库", "Search Library"))

            Button(action: openAudioFilePanel) {
                Image(systemName: "plus")
                    .font(.system(size: 12))
                    .foregroundColor(.primary.opacity(0.82))
                    .frame(width: 26, height: 26)
                    .background(glassOverlaySurface)
                    .cornerRadius(6)
            }
            .buttonStyle(.plain)
            .help(Loc.t("打开音频文件", "Open Audio File"))

            Button {
                onTogglePet()
                vm.settings.desktopPet.visible = vm.petWindowVisible
                vm.notifyPetSettingsChanged()
            } label: {
                Image(systemName: "sparkles")
                    .font(.system(size: 12))
                    .foregroundColor(vm.petWindowVisible ? Color(red: 0.35, green: 0.82, blue: 1.0) : .primary.opacity(0.82))
                    .frame(width: 26, height: 26)
                    .background(vm.petWindowVisible ? Color.blue.opacity(0.28) : glassOverlaySurface)
                    .cornerRadius(6)
            }
            .buttonStyle(.plain)
            .help(Loc.t("切换桌面宠物", "Toggle Desktop Pet"))

            Button {
                vm.selectedTab = .settings
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 12))
                    .foregroundColor(.primary.opacity(0.82))
                    .frame(width: 26, height: 26)
                    .background(glassOverlaySurface)
                    .cornerRadius(6)
            }
            .buttonStyle(.plain)
            .help(Loc.t("系统设置", "Settings"))
        }
    }

    private var sidebarView: some View {
        VStack(alignment: .leading, spacing: 4) {
            Spacer().frame(height: 22)

            // Brand header matching ECHO top-left
            HStack(spacing: 8) {
                if let appIcon = Self.loadSidebarAppIcon() {
                    Image(nsImage: appIcon)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 24, height: 24)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                } else {
                    Image(systemName: "waveform.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(LinearGradient(colors: [Color(red: 0.25, green: 0.78, blue: 1.0), Color(red: 0.42, green: 0.45, blue: 1.0)], startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                Text("FurinaPlayer")
                    .font(.system(size: 14, weight: .bold))
                Text("macOS")
                    .font(.system(size: 9.5, weight: .semibold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(glassOverlaySurface)
                    .cornerRadius(4)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 6)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 5) {
                    sidebarButton(tab: .home, icon: "house.fill", title: Loc.t("主页", "Home"))
                    sidebarButton(tab: .library, icon: "music.note", title: Loc.t("歌曲", "Songs"))
                    sidebarButton(tab: .albums, icon: "opticaldisc", title: Loc.t("专辑", "Albums"))
                    sidebarButton(tab: .artists, icon: "person.2", title: Loc.t("艺术家", "Artists"))
                    sidebarButton(tab: .folders, icon: "folder", title: Loc.t("文件夹", "Folders"))

                    Divider().background(vm.isLightAppearance ? Color.black.opacity(0.08) : Color.white.opacity(0.08)).padding(.vertical, 6).padding(.horizontal, 12)

                    sidebarButton(tab: .streaming, icon: "globe", title: Loc.t("在线流媒体", "Streaming"))
                    sidebarButton(tab: .dsp, icon: "slider.horizontal.3", title: Loc.t("声音增益与处理", "Sound Gain & DSP"))
                    sidebarButton(tab: .editor, icon: "waveform", title: Loc.t("音频编辑器", "Audio Editor"))
                    sidebarButton(tab: .converter, icon: "wrench.and.screwdriver", title: Loc.t("工具箱", "Toolbox"))

                    Divider().background(vm.isLightAppearance ? Color.black.opacity(0.08) : Color.white.opacity(0.08)).padding(.vertical, 6).padding(.horizontal, 12)

                    sidebarButton(tab: .queue, icon: "list.bullet", title: Loc.t("队列", "Queue"))
                    sidebarButton(tab: .history, icon: "clock", title: Loc.t("历史", "History"))
                    sidebarButton(tab: .nowPlaying, icon: "sparkles.tv", title: Loc.t("沉浸歌词", "Lyrics"))
                }
            }
            .transparentScrollBackground()

            Divider().background(vm.isLightAppearance ? Color.black.opacity(0.08) : Color.white.opacity(0.08)).padding(.vertical, 4).padding(.horizontal, 12)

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

    private func sidebarButton(tab: AppTab, icon: String, title: String) -> some View {
        let selected = vm.selectedTab == tab
        return Button {
            withAnimation(.easeInOut(duration: 0.14)) {
                vm.selectedTab = tab
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 14.5, weight: .medium))
                    .frame(width: 20)
                Text(title)
                    .font(.system(size: 14, weight: selected ? .semibold : .regular))
                    .tracking(0.35)
                Spacer()
            }
            .foregroundColor(selected ? (vm.isLightAppearance ? .accentColor : .white) : .primary.opacity(0.84))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(selected ? Color(red: 0.22, green: 0.56, blue: 1.0).opacity(vm.isLightAppearance ? 0.16 : 0.28) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(selected ? Color(red: 0.38, green: 0.75, blue: 1.0).opacity(0.32) : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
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
            (vm.isLightAppearance ? Color.white.opacity(0.16) : Color.white.opacity(0.03))

            HStack(spacing: 16) {
                // Left: Cover + Track Info + Favorite + Format Pill
                HStack(spacing: 10) {
                    let activeArt = vm.currentArtwork ?? vm.currentTrack.flatMap { vm.artworkCache[$0.id] }
                    CoverTileView(track: vm.currentTrack, artwork: activeArt, size: 46)
                        .onTapGesture {
                            vm.selectedTab = .nowPlaying
                        }
                        .onChange(of: vm.currentTrack?.id) { _ in
                            if let cur = vm.currentTrack {
                                vm.preloadArtwork(for: cur)
                            }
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
                                    .background(vm.isLightAppearance ? Color.orange.opacity(0.16) : Color.yellow.opacity(0.22))
                                    .foregroundColor(vm.isLightAppearance ? Color(red: 0.72, green: 0.42, blue: 0.0) : Color.yellow)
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
                        .help(track.isFavorite ? Loc.t("取消喜欢", "Remove from Favorites") : Loc.t("我喜欢", "Add to Favorites"))
                    }
                }
                .frame(width: 260, alignment: .leading)

                // Center: Transport + Thin Scrubber matching ECHO screenshot
                VStack(spacing: 5) {
                    HStack(spacing: 18) {
                        Button {
                            vm.cyclePlaybackMode()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: vm.playbackMode.sfSymbol)
                                    .font(.system(size: 11.5, weight: .semibold))
                                Text(vm.playbackMode.localizedTitle)
                                    .font(.system(size: 10.5, weight: .medium))
                            }
                            .foregroundColor(vm.playbackMode == .sequential
                                ? (vm.isLightAppearance ? .primary.opacity(0.75) : .white.opacity(0.68))
                                : (vm.isLightAppearance ? .accentColor : Color(red: 0.35, green: 0.80, blue: 1.0)))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(glassOverlaySurface)
                            .cornerRadius(6)
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(.plain)
                        .help(vm.playbackMode.localizedTitle)

                        Button(action: { vm.playPrevious() }) {
                            Image(systemName: "backward.fill")
                                .font(.system(size: 14))
                        }
                        .buttonStyle(.plain)
                        .help(Loc.t("上一曲", "Previous Track"))

                        Button(action: { vm.togglePlayPause() }) {
                            Image(systemName: vm.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 28))
                                .foregroundColor(vm.isLightAppearance ? .primary.opacity(0.88) : .white)
                        }
                        .buttonStyle(.plain)
                        .help(vm.isPlaying ? Loc.t("暂停", "Pause") : Loc.t("播放", "Play"))

                        Button(action: { vm.playNext() }) {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 14))
                        }
                        .buttonStyle(.plain)
                        .help(Loc.t("下一曲", "Next Track"))
                    }

                    BottomSeekBarView(
                        clock: vm.clockState,
                        onBeginSeek: { vm.beginSeek() },
                        onCommitSeek: { sec in vm.commitSeek(to: sec) }
                    )
                }
                .frame(maxWidth: .infinity)

                // Right: Output Drawer, Queue Drawer, Gain Shortcut & Volume
                HStack(spacing: 10) {
                    // Independent Playback Toolbox (Speed, Pitch, Volume Lock, Crossfade, Mono, Sleep Timer)
                    Button {
                        showPlaybackToolboxPopover.toggle()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "slider.horizontal.below.rectangle")
                                .font(.system(size: 11))
                            if (vm.sleepTimerRemainingSeconds ?? 0) > 0 || vm.stopAfterCurrentTrack {
                                Text(vm.stopAfterCurrentTrack ? Loc.t("尾", "End") : formatTimerBadge(vm.sleepTimerRemainingSeconds ?? 0))
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundColor(.orange)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(
                            (showPlaybackToolboxPopover || abs(vm.settings.playbackRate - 1.0) > 0.01 || abs(vm.settings.pitchSemitones) > 0.05 || vm.settings.volumeLocked || vm.settings.crossfadeEnabled || vm.settings.dsp.channelMonoMode == 1 || (vm.sleepTimerRemainingSeconds ?? 0) > 0 || vm.stopAfterCurrentTrack)
                                ? Color.blue.opacity(vm.isLightAppearance ? 0.24 : 0.45)
                                : glassOverlaySurface
                        )
                        .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                    .help(Loc.t("播放音效工具箱（变速/变调/锁定音量/淡入淡出/单声道/定时）", "Playback Toolbox (Speed / Pitch / Volume Lock / Crossfade / Mono / Sleep Timer)"))
                    .popover(isPresented: $showPlaybackToolboxPopover, arrowEdge: .top) {
                        playbackToolboxPopoverView
                    }

                    // Desktop Lyrics quick toggle
                    Button {
                        vm.toggleDesktopLyrics()
                    } label: {
                        Text(Loc.t("词", "Lrc"))
                            .font(.system(size: 10.5, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .background(vm.settings.desktopLyrics.enabled ? Color.accentColor.opacity(vm.isLightAppearance ? 0.24 : 0.55) : glassOverlaySurface)
                            .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                    .help(Loc.t("开启/关闭桌面歌词", "Toggle Desktop Lyrics"))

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
                        .background(showAudioOutputPopover ? Color.blue.opacity(vm.isLightAppearance ? 0.24 : 0.45) : glassOverlaySurface)
                        .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                    .help(Loc.t("音频输出设备与模式", "Audio Output & Device"))
                    .popover(isPresented: $showAudioOutputPopover, arrowEdge: .top) {
                        audioOutputPopoverView
                    }

                    Button {
                        showQueuePopover.toggle()
                    } label: {
                        Image(systemName: "list.bullet")
                            .font(.system(size: 12))
                            .padding(5)
                            .background(showQueuePopover ? Color.blue.opacity(vm.isLightAppearance ? 0.24 : 0.45) : glassOverlaySurface)
                            .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                    .help(Loc.t("播放队列", "Playback Queue"))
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
                            .background((vm.settings.dsp.eqEnabled || vm.settings.dsp.opraEnabled || vm.dspActive) ? Color.blue.opacity(vm.isLightAppearance ? 0.24 : 0.45) : glassOverlaySurface)
                            .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                    .help(Loc.t("声音增益与处理", "Sound Gain & DSP"))

                    Image(systemName: vm.settings.volumeLocked ? "lock.fill" : (vm.settings.volume < 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill"))
                        .font(.system(size: 11.5))
                        .foregroundColor(vm.settings.volumeLocked ? .orange : .secondary)

                    Slider(
                        value: Binding(
                            get: { Double(vm.settings.volume) },
                            set: { vm.setVolume(Float($0)) }
                        ),
                        in: 0...1
                    )
                    .frame(width: 72)
                    .controlSize(.small)
                    .disabled(vm.settings.volumeLocked)
                    .help(vm.settings.volumeLocked ? Loc.t("音量已锁定", "Volume Locked") : Loc.t("输出音量", "Output Volume"))
                }
                .frame(width: 334, alignment: .trailing)
            }
            .padding(.horizontal, 18)
        }
        .frame(height: 78)
    }

    private func openAudioFilePanel() {
        let panel = NSOpenPanel()
        panel.title = Loc.t("选择音频文件", "Open Audio Files")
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
        panel.title = Loc.t("选择音乐文件夹", "Add Music Folder")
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
                                            .foregroundColor(current ? (vm.isLightAppearance ? .accentColor : Color(red: 0.35, green: 0.8, blue: 1.0)) : .primary)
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
                            .background(current ? glassOverlaySurface : Color.clear)
                            .cornerRadius(6)
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 300, height: 340)
        .preferredColorScheme(vm.preferredSwiftUIScheme)
    }

    private var audioOutputPopoverView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(Loc.t("音频输出快捷控制", "Audio Output Quick Control"))
                    .font(.system(size: 14, weight: .bold))
                Spacer()
                Button {
                    vm.refreshAudioDevices()
                } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .help(Loc.t("刷新音频设备", "Refresh Audio Devices"))
            }
            Divider()
            Picker(Loc.t("模式", "Mode"), selection: Binding(
                get: { vm.settings.outputMode },
                set: { vm.setOutputMode($0) }
            )) {
                ForEach(MacOutputMode.allCases) { mode in
                    Text(mode.localizedTitle).tag(mode)
                }
            }
            Picker(Loc.t("设备", "Device"), selection: Binding(
                get: { vm.settings.selectedDeviceID },
                set: { vm.selectAudioDevice($0) }
            )) {
                Text(Loc.t("系统默认", "System Default")).tag(UInt32(0))
                ForEach(vm.devices) { dev in
                    Text("\(dev.name) (\(Int(dev.sampleRate)) Hz)").tag(dev.id)
                }
            }
            HStack {
                Text(Loc.t("当前输出设备", "Active Device"))
                    .font(.system(size: 11)).foregroundColor(.secondary)
                Spacer()
                Text(vm.activeOutputDeviceName)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            HStack {
                Text(Loc.t("当前采样率", "Sample Rate"))
                    .font(.system(size: 11)).foregroundColor(.secondary)
                Spacer()
                Text("\(Int(vm.activeSampleRate)) Hz")
                    .font(.system(size: 11, design: .monospaced))
            }
            HStack {
                Text(Loc.t("进程保护", "Process Protection"))
                    .font(.system(size: 11)).foregroundColor(.secondary)
                Spacer()
                Text(vm.isProcessProtectionActive ? Loc.t("已激活", "Protected") : Loc.t("关闭", "Off"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(vm.isProcessProtectionActive ? .green : .secondary)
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
        .frame(width: 320)
        .preferredColorScheme(vm.preferredSwiftUIScheme)
    }

    private func formatTimerBadge(_ seconds: Int) -> String {
        let m = seconds / 60
        let s = seconds % 60
        return String(format: "%d:%02d", m, s)
    }

    private var playbackToolboxPopoverView: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(Loc.t("播放增强与快捷控制", "Playback Toolbox"), systemImage: "slider.horizontal.below.rectangle")
                    .font(.system(size: 14, weight: .bold))
                Spacer()
                Button(Loc.t("全部重置", "Reset All")) {
                    vm.setPlaybackRate(1.0)
                    vm.setPitchSemitones(0.0)
                    if vm.settings.volumeLocked { vm.toggleVolumeLock() }
                    if vm.settings.crossfadeEnabled { vm.setCrossfadeEnabled(false) }
                    if vm.settings.dsp.channelMonoMode == 1 { vm.toggleMonoAudio() }
                    vm.cancelSleepTimer()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundColor(.accentColor)
            }

            Divider()

            // 1. 声音变速
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label(Loc.t("声音变速", "Playback Speed"), systemImage: "gauge.with.dots.needle.67percent")
                        .font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    Text(String(format: "%.2fx", vm.settings.playbackRate))
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(abs(vm.settings.playbackRate - 1.0) > 0.01 ? .accentColor : .secondary)
                }
                Slider(
                    value: Binding(
                        get: { Double(vm.settings.playbackRate) },
                        set: { vm.setPlaybackRate(Float($0)) }
                    ),
                    in: 0.5...2.0,
                    step: 0.05
                )
                .controlSize(.small)
                HStack(spacing: 6) {
                    ForEach([Float(0.75), 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                        let active = abs(vm.settings.playbackRate - rate) < 0.02
                        Button(String(format: rate == 1.0 ? "1.0x" : "%.2fx", rate).replacingOccurrences(of: "2.00x", with: "2.0x")) {
                            vm.setPlaybackRate(rate)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: active ? .bold : .medium, design: .monospaced))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(active ? Color.accentColor.opacity(0.28) : Color.white.opacity(0.08))
                        .cornerRadius(5)
                    }
                }
            }

            // 2. 声音变调
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label(Loc.t("声音变调", "Pitch Shift"), systemImage: "tuningfork")
                        .font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    Text(String(format: "%+.0f st", vm.settings.pitchSemitones))
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(abs(vm.settings.pitchSemitones) > 0.05 ? .accentColor : .secondary)
                    if abs(vm.settings.pitchSemitones) > 0.05 {
                        Button(Loc.t("归零", "Reset")) {
                            vm.setPitchSemitones(0.0)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.10))
                        .cornerRadius(4)
                    }
                }
                Slider(
                    value: Binding(
                        get: { Double(vm.settings.pitchSemitones) },
                        set: { vm.setPitchSemitones(Float($0)) }
                    ),
                    in: -12...12,
                    step: 1.0
                )
                .controlSize(.small)
            }

            Divider()

            // 3. 音量锁定 + 4. 淡入淡出 + 5. 单声道音频
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: Binding(
                    get: { vm.settings.volumeLocked },
                    set: { _ in vm.toggleVolumeLock() }
                )) {
                    HStack(spacing: 6) {
                        Image(systemName: vm.settings.volumeLocked ? "lock.fill" : "lock.open")
                            .foregroundColor(vm.settings.volumeLocked ? .orange : .secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(Loc.t("音量锁定", "Volume Lock"))
                                .font(.system(size: 12.5, weight: .medium))
                            Text(Loc.t("锁定后阻止误触修改输出音量 (\(Int(vm.settings.volume * 100))%)", "Prevent accidental changes (locked at \(Int(vm.settings.volume * 100))%)"))
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                VStack(alignment: .leading, spacing: 4) {
                    Toggle(isOn: Binding(
                        get: { vm.settings.crossfadeEnabled },
                        set: { vm.setCrossfadeEnabled($0) }
                    )) {
                        HStack(spacing: 6) {
                            Image(systemName: "waveform.path.ecg")
                                .foregroundColor(vm.settings.crossfadeEnabled ? .accentColor : .secondary)
                            Text(Loc.t("切换音乐淡入淡出", "Crossfade"))
                                .font(.system(size: 12.5, weight: .medium))
                        }
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)

                    if vm.settings.crossfadeEnabled {
                        HStack {
                            Text(Loc.t("渐变时长", "Crossfade Duration"))
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary)
                            Slider(
                                value: Binding(
                                    get: { Double(vm.settings.crossfadeSeconds) },
                                    set: { vm.setCrossfadeSeconds(Float($0)) }
                                ),
                                in: 0.2...3.0,
                                step: 0.1
                            )
                            .controlSize(.small)
                            Text(String(format: "%.1fs", vm.settings.crossfadeSeconds))
                                .font(.system(size: 10.5, design: .monospaced))
                                .frame(width: 34, alignment: .trailing)
                        }
                        .padding(.leading, 22)
                    }
                }

                Toggle(isOn: Binding(
                    get: { vm.settings.dsp.channelMonoMode == 1 },
                    set: { enabled in
                        if (vm.settings.dsp.channelMonoMode == 1) != enabled {
                            vm.toggleMonoAudio()
                        }
                    }
                )) {
                    HStack(spacing: 6) {
                        Image(systemName: "ear.fill")
                            .foregroundColor(vm.settings.dsp.channelMonoMode == 1 ? .accentColor : .secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(Loc.t("单声道音频", "Mono Downmix"))
                                .font(.system(size: 12.5, weight: .medium))
                            Text(Loc.t("合并左右声道至一致单声道输出", "Downmix Left & Right channels to mono"))
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)
            }

            Divider()

            // 6. 音乐播放定时器
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(Loc.t("音乐播放定时器", "Sleep Timer"), systemImage: "timer")
                        .font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    if vm.stopAfterCurrentTrack {
                        Text(Loc.t("本曲结束后暂停", "Pause after track"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.orange)
                    } else if let remaining = vm.sleepTimerRemainingSeconds, remaining > 0 {
                        Text(formatTimerBadge(remaining))
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundColor(.orange)
                    } else {
                        Text(Loc.t("未开启", "Off"))
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                }

                HStack(spacing: 6) {
                    let rem = vm.sleepTimerRemainingSeconds ?? 0
                    timerPill(Loc.t("关闭", "Off"), active: rem == 0 && !vm.stopAfterCurrentTrack) {
                        vm.cancelSleepTimer()
                    }
                    timerPill("15m", active: rem > 0 && rem <= 900 && !vm.stopAfterCurrentTrack) {
                        vm.startSleepTimer(minutes: 15)
                    }
                    timerPill("30m", active: rem > 900 && rem <= 1800) {
                        vm.startSleepTimer(minutes: 30)
                    }
                    timerPill("45m", active: rem > 1800 && rem <= 2700) {
                        vm.startSleepTimer(minutes: 45)
                    }
                    timerPill("60m", active: rem > 2700) {
                        vm.startSleepTimer(minutes: 60)
                    }
                }

                Button {
                    vm.toggleStopAfterCurrentTrack()
                } label: {
                    HStack {
                        Image(systemName: vm.stopAfterCurrentTrack ? "checkmark.circle.fill" : "circle")
                            .foregroundColor(vm.stopAfterCurrentTrack ? .orange : .secondary)
                        Text(Loc.t("播完当前歌曲后自动暂停", "Pause after current track ends"))
                            .font(.system(size: 11.5))
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(vm.stopAfterCurrentTrack ? Color.orange.opacity(0.18) : Color.white.opacity(0.06))
                    .cornerRadius(7)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .frame(width: 348)
        .preferredColorScheme(vm.preferredSwiftUIScheme)
    }

    private func timerPill(_ label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(label, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: active ? .bold : .medium, design: .monospaced))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(active ? Color.orange.opacity(0.28) : Color.white.opacity(0.08))
            .foregroundColor(active ? .orange : .primary)
            .cornerRadius(6)
    }

    private static func loadSidebarAppIcon() -> NSImage? {
        if let icnsURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let img = NSImage(contentsOf: icnsURL) {
            return img
        }
        if let pngURL = Bundle.main.url(forResource: "AppLogo", withExtension: "png"),
           let img = NSImage(contentsOf: pngURL) {
            return img
        }
        let repoLogo = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Sources/FurinaPlayerApp/Resources/AppLogo.png")
        if let img = NSImage(contentsOf: repoLogo) {
            return img
        }
        return NSApp.applicationIconImage
    }
}

private struct BottomSeekBarView: View {
    @ObservedObject var clock: PlaybackClockState
    let onBeginSeek: () -> Void
    let onCommitSeek: (Double) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(formatTime(clock.currentTime))
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.secondary)
                .frame(width: 38, alignment: .trailing)

            Slider(
                value: Binding(
                    get: { clock.currentTime },
                    set: { newVal in clock.currentTime = newVal }
                ),
                in: 0...max(clock.duration, 1.0),
                onEditingChanged: { editing in
                    if editing {
                        onBeginSeek()
                    } else {
                        onCommitSeek(clock.currentTime)
                    }
                }
            )
            .controlSize(.mini)

            Text(formatTime(clock.duration))
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.secondary)
                .frame(width: 38, alignment: .leading)
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
