import SwiftUI
import CoreImage

struct NowPlayingView: View {
    private static let sharedCIContext = CIContext(options: [.cacheIntermediates: false])

    @ObservedObject var vm: PlayerViewModel
    @State private var showTranslation: Bool = true
    @State private var blurredBackdrop: NSImage? = nil
    @State private var blurredTrackId: String = ""
    @State private var hoveredLyricIndex: Int? = nil

    private var displayTrack: TrackItem? {
        vm.currentTrack ?? vm.tracks.first
    }

    private var displayArtwork: NSImage? {
        if let art = vm.currentArtwork { return art }
        if let t = displayTrack { return vm.artworkCache[t.id] }
        return nil
    }

    private var displayLyrics: [LyricLineItem] {
        vm.currentLyrics
    }

    var body: some View {
        ZStack {
            switch vm.nowPlayingLayout {
            case .liquidGlass:
                appleMusicView
            case .auditionDaw, .pptSlide:
                ZStack(alignment: .topTrailing) {
                    NowPlayingWebHostView(vm: vm, mode: vm.nowPlayingLayout)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    floatingWebThemeSwitcher
                        .padding(.top, 5)
                        .padding(.trailing, 244)
                }
                .ignoresSafeArea(.container, edges: .top)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            if let t = displayTrack {
                vm.preloadArtwork(for: t)
                vm.ensureLyricsLoadedIfNeeded(for: t)
            }
            refreshBlurredBackdropIfNeeded()
        }
        .onChange(of: displayTrack?.id) { _ in
            if let t = displayTrack {
                vm.preloadArtwork(for: t)
                vm.ensureLyricsLoadedIfNeeded(for: t)
            }
            refreshBlurredBackdropIfNeeded()
        }
        .onChange(of: displayArtwork) { _ in
            refreshBlurredBackdropIfNeeded()
        }
    }

    private func refreshBlurredBackdropIfNeeded() {
        let tid = displayTrack?.id ?? ""
        guard let art = displayArtwork else {
            blurredBackdrop = nil
            blurredTrackId = ""
            return
        }
        if blurredTrackId == tid && blurredBackdrop != nil { return }
        blurredTrackId = tid
        DispatchQueue.global(qos: .userInitiated).async {
            let smallSize = NSSize(width: 180, height: 180)
            guard let srcCG = art.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            let rawCI = CIImage(cgImage: srcCG)
            let extentIn = rawCI.extent
            guard extentIn.width > 0 && extentIn.height > 0 else { return }
            let scaleX = smallSize.width / extentIn.width
            let scaleY = smallSize.height / extentIn.height
            let ciInput = rawCI
                .transformed(by: CGAffineTransform(translationX: -extentIn.origin.x, y: -extentIn.origin.y))
                .transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))

            let clamped = ciInput.clampedToExtent()
            guard let blur = CIFilter(name: "CIGaussianBlur") else { return }
            blur.setValue(clamped, forKey: kCIInputImageKey)
            blur.setValue(38.0, forKey: kCIInputRadiusKey)
            guard let sat = CIFilter(name: "CIColorControls") else { return }
            sat.setValue(blur.outputImage, forKey: kCIInputImageKey)
            sat.setValue(1.38, forKey: kCIInputSaturationKey)
            sat.setValue(-0.08, forKey: kCIInputBrightnessKey)

            let extent = CGRect(x: 0, y: 0, width: smallSize.width, height: smallSize.height)
            guard let out = sat.outputImage?.cropped(to: extent),
                  let cgImg = Self.sharedCIContext.createCGImage(out, from: extent) else { return }
            let finalImg = NSImage(cgImage: cgImg, size: smallSize)
            DispatchQueue.main.async {
                if self.blurredTrackId == tid {
                    self.blurredBackdrop = finalImg
                }
            }
        }
    }

    // MARK: - Top-Right Floating Theme Switcher (Matches Audition DAW & PowerPoint Screenshots)

    private var floatingWebThemeSwitcher: some View {
        Menu {
            Button {
                vm.nowPlayingLayout = .liquidGlass
            } label: {
                Label("Apple Music", systemImage: vm.nowPlayingLayout == .liquidGlass ? "checkmark" : "music.note")
            }
            Button {
                vm.nowPlayingLayout = .auditionDaw
            } label: {
                Label(Loc.t("Audition DAW 模式", "Audition DAW Mode"), systemImage: vm.nowPlayingLayout == .auditionDaw ? "checkmark" : "waveform")
            }
            Button {
                vm.nowPlayingLayout = .pptSlide
            } label: {
                Label(Loc.t("PowerPoint 演示模式", "PowerPoint Mode"), systemImage: vm.nowPlayingLayout == .pptSlide ? "checkmark" : "play.rectangle")
            }
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(vm.nowPlayingLayout == .auditionDaw ? Color(red: 0.0, green: 0.90, blue: 1.0) : Color(red: 0.92, green: 0.36, blue: 0.18))
                    .frame(width: 7, height: 7)
                Text(vm.nowPlayingLayout == .auditionDaw ? Loc.t("Audition DAW 模式", "Audition DAW Mode") : Loc.t("PowerPoint 演示模式", "PowerPoint Mode"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(.white)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.white.opacity(0.75))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Color.black.opacity(0.55))
            .cornerRadius(14)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.18), lineWidth: 1))
        }
        .menuStyle(.borderlessButton)
        .fixedSize(horizontal: true, vertical: false)
    }

    // MARK: - Apple Music Lyrics Theme (Replaces Legacy Liquid Glass Theme)

    private var appleMusicView: some View {
        GeometryReader { geo in
            let isCompact = geo.size.width < 1100
            let coverSize: CGFloat = min(380, max(240, min(geo.size.width * 0.25, geo.size.height * 0.44)))

            ZStack {
                VStack(spacing: 0) {
                    // Minimal Apple Music top bar w/ theme switcher aligned cleanly beside floating utility controls
                    HStack(spacing: 12) {
                        HStack(spacing: 8) {
                            Image(systemName: "applelogo")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white.opacity(0.85))
                            Text(Loc.t("Apple Music 歌词", "Apple Music Lyrics"))
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(.white.opacity(0.88))
                                .lineLimit(1)
                        }
                        Spacer()
                        Picker("", selection: $vm.nowPlayingLayout) {
                            Text("Apple Music").tag(NowPlayingLayoutMode.liquidGlass)
                            Text("Audition DAW").tag(NowPlayingLayoutMode.auditionDaw)
                            Text("PowerPoint").tag(NowPlayingLayoutMode.pptSlide)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 296)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.leading, 26)
                    .padding(.trailing, 258)
                    .padding(.top, 9)
                    .padding(.bottom, 6)

                    // Main Two-Column Apple Music Layout (Matches Screenshot 1)
                    HStack(spacing: isCompact ? 32 : 72) {
                        // Left Column: Centered Album Cover + Star/Menu + Transport + Volume
                        VStack(alignment: .leading, spacing: 18) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 18)
                                    .fill(Color.white.opacity(0.08))
                                    .shadow(color: .black.opacity(0.55), radius: 34, x: 0, y: 18)
                                if let art = displayArtwork {
                                    Image(nsImage: art)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: coverSize, height: coverSize)
                                        .clipShape(RoundedRectangle(cornerRadius: 18))
                                } else {
                                    RoundedRectangle(cornerRadius: 18)
                                        .fill(Color.white.opacity(0.10))
                                        .frame(width: coverSize, height: coverSize)
                                        .overlay(
                                            Image(systemName: "music.quarternote.3")
                                                .font(.system(size: 68))
                                                .foregroundColor(.white.opacity(0.5))
                                        )
                                }
                            }
                            .frame(width: coverSize, height: coverSize)

                            // Title Row + Favorite Star + More Menu
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(alignment: .center, spacing: 10) {
                                    Text(displayTrack?.title ?? "FurinaPlayer")
                                        .font(.system(size: 20, weight: .bold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)

                                    Spacer()

                                    Button {
                                        if let tr = displayTrack {
                                            vm.toggleFavorite(track: tr)
                                        }
                                    } label: {
                                        let isFav = displayTrack?.isFavorite ?? false
                                        Image(systemName: isFav ? "star.fill" : "star")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundColor(isFav ? .yellow : .white.opacity(0.85))
                                            .frame(width: 28, height: 28)
                                            .background(Color.white.opacity(0.16))
                                            .clipShape(Circle())
                                    }
                                    .buttonStyle(.plain)

                                    Menu {
                                        Toggle(Loc.t("显示翻译歌词", "Show Translation"), isOn: $showTranslation)
                                        Divider()
                                        Button(Loc.t("切换至 Audition DAW 模式", "Switch to Audition DAW")) {
                                            vm.nowPlayingLayout = .auditionDaw
                                        }
                                        Button(Loc.t("切换至 PowerPoint 模式", "Switch to PowerPoint")) {
                                            vm.nowPlayingLayout = .pptSlide
                                        }
                                        Divider()
                                        Button(Loc.t("打开声音增益与处理", "Open Sound Gain & Processing")) {
                                            vm.selectedTab = .dsp
                                        }
                                    } label: {
                                        Image(systemName: "ellipsis")
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundColor(.white.opacity(0.85))
                                            .frame(width: 28, height: 28)
                                            .background(Color.white.opacity(0.16))
                                            .clipShape(Circle())
                                    }
                                    .menuStyle(.borderlessButton)
                                    .frame(width: 28, height: 28)
                                }

                                let artistStr = displayTrack?.artist ?? Loc.t("准备就绪", "Ready")
                                let albumStr = displayTrack?.album ?? ""
                                Text(albumStr.isEmpty ? artistStr : "\(artistStr) — \(albumStr)")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(.white.opacity(0.68))
                                    .lineLimit(1)
                            }
                            .frame(width: coverSize)

                            // Progress Slider + Clocks
                            AppleMusicSeekBarView(
                                clock: vm.clockState,
                                fallbackDuration: displayTrack?.durationSeconds ?? 0,
                                onCommitSeek: { sec in vm.commitSeek(to: sec) }
                            )
                            .frame(width: coverSize)

                            // Apple Music Transport Controls
                            HStack(spacing: 24) {
                                Button {
                                    vm.cyclePlaybackMode()
                                } label: {
                                    Image(systemName: vm.playbackMode.sfSymbol)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(vm.playbackMode == .sequential ? .white.opacity(0.65) : .white)
                                        .frame(width: 28, height: 28)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help(vm.playbackMode.localizedTitle)

                                Button {
                                    vm.playPrevious()
                                } label: {
                                    Image(systemName: "backward.fill")
                                        .font(.system(size: 21, weight: .semibold))
                                        .foregroundColor(.white.opacity(0.92))
                                }
                                .buttonStyle(.plain)

                                Button {
                                    if vm.currentTrack == nil, let first = displayTrack {
                                        vm.playTrack(first)
                                    } else {
                                        vm.togglePlayPause()
                                    }
                                } label: {
                                    Image(systemName: vm.isPlaying ? "pause.fill" : "play.fill")
                                        .font(.system(size: 22, weight: .bold))
                                        .foregroundColor(.white)
                                        .frame(width: 50, height: 50)
                                        .background(Color.white.opacity(0.20))
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)

                                Button {
                                    vm.playNext()
                                } label: {
                                    Image(systemName: "forward.fill")
                                        .font(.system(size: 21, weight: .semibold))
                                        .foregroundColor(.white.opacity(0.92))
                                }
                                .buttonStyle(.plain)
                            }
                            .frame(width: coverSize, alignment: .center)

                            // Volume Bar
                            HStack(spacing: 10) {
                                Image(systemName: vm.settings.volumeLocked ? "lock.fill" : "speaker.fill")
                                    .font(.system(size: 11))
                                    .foregroundColor(vm.settings.volumeLocked ? .orange : .white.opacity(0.65))
                                Slider(
                                    value: Binding(
                                        get: { Double(vm.settings.volume) },
                                        set: { vm.setVolume(Float($0)) }
                                    ),
                                    in: 0...1
                                )
                                .tint(.white.opacity(0.85))
                                .controlSize(.mini)
                                .disabled(vm.settings.volumeLocked)
                                Image(systemName: "speaker.wave.3.fill")
                                    .font(.system(size: 11))
                                    .foregroundColor(.white.opacity(0.65))
                            }
                            .frame(width: coverSize)
                        }
                        .frame(maxHeight: .infinity, alignment: .center)

                        // Right Column: Large Apple Music Synchronized Scrolling Lyrics
                        appleMusicLyricsColumn(height: geo.size.height - 96)
                            .frame(maxWidth: 680, maxHeight: .infinity, alignment: .center)
                    }
                    .frame(maxWidth: 1320, maxHeight: .infinity)
                    .padding(.horizontal, 48)
                    .padding(.bottom, 26)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .background {
                ZStack {
                    LinearGradient(
                        colors: [
                            Color(red: 0.14, green: 0.10, blue: 0.28),
                            Color(red: 0.28, green: 0.11, blue: 0.32),
                            Color(red: 0.08, green: 0.09, blue: 0.18)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    MetalFluidMeshView()
                        .opacity(0.78)

                    if let bgImg = blurredBackdrop ?? displayArtwork {
                        GeometryReader { bgGeo in
                            Image(nsImage: bgImg)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: bgGeo.size.width, height: bgGeo.size.height)
                                .clipped()
                        }
                        .opacity(blurredBackdrop != nil ? 0.78 : 0.35)
                        .allowsHitTesting(false)
                    }

                    LinearGradient(
                        colors: [Color.black.opacity(0.16), Color.black.opacity(0.28)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .allowsHitTesting(false)
                }
                .ignoresSafeArea(.container, edges: .top)
                .clipped()
            }
        }
    }

    @ViewBuilder
    private func appleMusicLyricsColumn(height: CGFloat) -> some View {
        let lines = displayLyrics
        if lines.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: "quote.opening")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundColor(.white.opacity(0.45))
                Text(Loc.t("暂无同步歌词", "Lyrics Not Available"))
                    .font(.system(size: 30, weight: .bold))
                    .foregroundColor(.white.opacity(0.62))
                Text(Loc.t("纯音乐或当前音频未包含时间轴歌词", "Instrumental track or no synced lyrics found"))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.white.opacity(0.42))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 28)
        } else {
            let hasTiming = lines.contains { $0.timeSeconds > 0.05 }
            let activeIdx = hasTiming ? (vm.activeLyricIndex ?? 0) : 0
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 26) {
                        Spacer().frame(height: max(120, height * 0.28))
                        ForEach(Array(lines.enumerated()), id: \.element.id) { idx, line in
                            let isActive = hasTiming && (idx == activeIdx)
                            let isHovered = hoveredLyricIndex == idx
                            let dist = abs(idx - activeIdx)
                            let baseOpacity: Double = {
                                if !hasTiming { return 0.88 }
                                switch dist {
                                case 0: return 1.0
                                case 1: return 0.50
                                case 2: return 0.28
                                case 3: return 0.16
                                default: return 0.09
                                }
                            }()
                            let opacity = isHovered ? max(0.82, baseOpacity) : baseOpacity

                            Button {
                                guard hasTiming else { return }
                                if vm.currentTrack == nil, let t = displayTrack {
                                    vm.playTrack(t)
                                }
                                vm.commitSeek(to: line.timeSeconds)
                            } label: {
                                VStack(alignment: .leading, spacing: 7) {
                                    Text(line.text)
                                        .font(.system(size: isActive ? 34 : 30, weight: isActive ? .bold : .semibold))
                                        .foregroundColor(.white.opacity(opacity))
                                        .multilineTextAlignment(.leading)
                                        .scaleEffect(isActive ? 1.04 : 1.0, anchor: .leading)
                                        .shadow(color: isActive ? .white.opacity(0.24) : .clear, radius: 12)

                                    if showTranslation, let tr = line.translation, !tr.isEmpty {
                                        Text(tr)
                                            .font(.system(size: isActive ? 19 : 16.5, weight: .semibold))
                                            .foregroundColor(.white.opacity(isActive ? 0.84 : opacity * 0.78))
                                            .multilineTextAlignment(.leading)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 6)
                                .padding(.horizontal, 12)
                                .background(
                                    RoundedRectangle(cornerRadius: 12)
                                        .fill(isHovered ? Color.white.opacity(0.08) : Color.clear)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .onHover { over in
                                hoveredLyricIndex = over ? idx : (hoveredLyricIndex == idx ? nil : hoveredLyricIndex)
                            }
                            .animation(.spring(response: 0.45, dampingFraction: 0.84), value: activeIdx)
                            .id(idx)
                        }
                        Spacer().frame(height: max(180, height * 0.44))
                    }
                    .padding(.horizontal, 18)
                }
                .transparentScrollBackground()
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black, location: 0.11),
                            .init(color: .black, location: 0.82),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .onChange(of: vm.activeLyricIndex) { newIdx in
                    if let i = newIdx {
                        withAnimation(.spring(response: 0.58, dampingFraction: 0.84)) {
                            proxy.scrollTo(i, anchor: UnitPoint(x: 0.5, y: 0.36))
                        }
                    }
                }
            }
        }
    }

}

private struct AppleMusicSeekBarView: View {
    @ObservedObject var clock: PlaybackClockState
    let fallbackDuration: Double
    let onCommitSeek: (Double) -> Void

    @State private var isHoveringSeek: Bool = false
    @State private var dragSeekSeconds: Double = 0

    var body: some View {
        let resolvedDur = clock.duration > 0 ? clock.duration : fallbackDuration
        let totalDur = max(resolvedDur, 1.0)
        VStack(spacing: 5) {
            Slider(
                value: Binding(
                    get: { isHoveringSeek ? dragSeekSeconds : clock.currentTime },
                    set: { newVal in
                        isHoveringSeek = true
                        dragSeekSeconds = newVal
                    }
                ),
                in: 0...totalDur,
                onEditingChanged: { editing in
                    if !editing {
                        onCommitSeek(dragSeekSeconds)
                        isHoveringSeek = false
                    }
                }
            )
            .tint(.white.opacity(0.92))
            .controlSize(.small)

            HStack {
                Text(formatClock(isHoveringSeek ? dragSeekSeconds : clock.currentTime))
                Spacer()
                Text(formatClock(resolvedDur))
            }
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .foregroundColor(.white.opacity(0.62))
        }
    }

    private func formatClock(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
