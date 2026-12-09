import SwiftUI
import CoreImage

struct NowPlayingView: View {
    @ObservedObject var vm: PlayerViewModel
    @State private var showTranslation: Bool = true
    @State private var isHoveringSeek: Bool = false
    @State private var dragSeekSeconds: Double = 0
    @State private var blurredBackdrop: NSImage? = nil
    @State private var blurredTrackId: String = ""

    private var displayTrack: TrackItem? {
        vm.currentTrack ?? vm.tracks.first
    }

    private var displayArtwork: NSImage? {
        if let art = vm.currentArtwork { return art }
        if let t = displayTrack { return vm.artworkCache[t.id] }
        return nil
    }

    private var displayLyrics: [LyricLineItem] {
        if !vm.currentLyrics.isEmpty { return vm.currentLyrics }
        if vm.currentTrack == nil, let first = vm.tracks.first {
            return LyricParser.loadSidecarLyrics(for: first.fileURL)
        }
        return []
    }

    var body: some View {
        ZStack {
            switch vm.nowPlayingLayout {
            case .liquidGlass:
                appleMusicView
            case .auditionDaw, .pptSlide:
                NowPlayingWebHostView(vm: vm, mode: vm.nowPlayingLayout)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .topTrailing) {
                        floatingWebThemeSwitcher
                            .padding(.top, 7)
                            .padding(.trailing, 14)
                    }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            if let t = displayTrack {
                vm.preloadArtwork(for: t)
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
            let small = NSImage(size: smallSize)
            small.lockFocus()
            NSGraphicsContext.current?.imageInterpolation = .medium
            art.draw(in: NSRect(origin: .zero, size: smallSize), from: NSRect(origin: .zero, size: art.size), operation: .copy, fraction: 1.0)
            small.unlockFocus()
            guard let tiff = small.tiffRepresentation,
                  let ciInput = CIImage(data: tiff) else { return }

            let clamped = ciInput.clampedToExtent()
            guard let blur = CIFilter(name: "CIGaussianBlur") else { return }
            blur.setValue(clamped, forKey: kCIInputImageKey)
            blur.setValue(38.0, forKey: kCIInputRadiusKey)
            guard let sat = CIFilter(name: "CIColorControls") else { return }
            sat.setValue(blur.outputImage, forKey: kCIInputImageKey)
            sat.setValue(1.38, forKey: kCIInputSaturationKey)
            sat.setValue(-0.08, forKey: kCIInputBrightnessKey)

            let extent = CGRect(x: 0, y: 0, width: smallSize.width, height: smallSize.height)
            let ctx = CIContext(options: nil)
            guard let out = sat.outputImage?.cropped(to: extent),
                  let cgImg = ctx.createCGImage(out, from: extent) else { return }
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
                Label("Audition DAW 模式", systemImage: vm.nowPlayingLayout == .auditionDaw ? "checkmark" : "waveform")
            }
            Button {
                vm.nowPlayingLayout = .pptSlide
            } label: {
                Label("PowerPoint 演示模式", systemImage: vm.nowPlayingLayout == .pptSlide ? "checkmark" : "play.rectangle")
            }
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(vm.nowPlayingLayout == .auditionDaw ? Color(red: 0.0, green: 0.90, blue: 1.0) : Color(red: 0.92, green: 0.36, blue: 0.18))
                    .frame(width: 7, height: 7)
                Text(vm.nowPlayingLayout == .auditionDaw ? "Audition DAW 模式" : "PowerPoint 演示模式")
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
                // Animated ambient fluid mesh backdrop + richly blurred scaled album art (Apple Music style)
                LinearGradient(
                    colors: [
                        Color(red: 0.14, green: 0.10, blue: 0.28),
                        Color(red: 0.28, green: 0.11, blue: 0.32),
                        Color(red: 0.08, green: 0.09, blue: 0.18)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

                MetalFluidMeshView()
                    .opacity(0.78)
                    .ignoresSafeArea()

                if let bgImg = blurredBackdrop ?? displayArtwork {
                    Image(nsImage: bgImg)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: geo.size.width * 1.15, height: geo.size.height * 1.15)
                        .opacity(blurredBackdrop != nil ? 0.78 : 0.35)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }

                // Subtle contrast vignette for lyric legibility
                LinearGradient(
                    colors: [Color.black.opacity(0.16), Color.black.opacity(0.28)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)

                VStack(spacing: 0) {
                    // Minimal Apple Music top bar w/ theme switcher
                    HStack {
                        HStack(spacing: 8) {
                            Image(systemName: "applelogo")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white.opacity(0.85))
                            Text(Loc.t("Apple Music 歌词", "Apple Music Lyrics"))
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(.white.opacity(0.88))
                        }
                        Spacer()
                        Picker("", selection: $vm.nowPlayingLayout) {
                            Text("Apple Music").tag(NowPlayingLayoutMode.liquidGlass)
                            Text("Audition DAW").tag(NowPlayingLayoutMode.auditionDaw)
                            Text("PowerPoint").tag(NowPlayingLayoutMode.pptSlide)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 310)
                    }
                    .padding(.horizontal, 26)
                    .padding(.top, 14)
                    .padding(.bottom, 8)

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
                            let totalDur = max(vm.duration > 0 ? vm.duration : (displayTrack?.durationSeconds ?? 0), 1.0)
                            VStack(spacing: 5) {
                                Slider(
                                    value: Binding(
                                        get: { isHoveringSeek ? dragSeekSeconds : vm.currentTime },
                                        set: { newVal in
                                            isHoveringSeek = true
                                            dragSeekSeconds = newVal
                                        }
                                    ),
                                    in: 0...totalDur,
                                    onEditingChanged: { editing in
                                        if !editing {
                                            vm.commitSeek(to: dragSeekSeconds)
                                            isHoveringSeek = false
                                        }
                                    }
                                )
                                .tint(.white.opacity(0.92))
                                .controlSize(.small)

                                HStack {
                                    Text(formatClock(isHoveringSeek ? dragSeekSeconds : vm.currentTime))
                                    Spacer()
                                    Text(formatClock(vm.duration > 0 ? vm.duration : (displayTrack?.durationSeconds ?? 0)))
                                }
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundColor(.white.opacity(0.62))
                            }
                            .frame(width: coverSize)

                            // Apple Music Transport Controls
                            HStack(spacing: 24) {
                                Button {
                                    vm.isShuffleEnabled.toggle()
                                } label: {
                                    Image(systemName: "shuffle")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(vm.isShuffleEnabled ? .white : .white.opacity(0.55))
                                }
                                .buttonStyle(.plain)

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

                                Button {
                                    vm.isRepeatEnabled.toggle()
                                } label: {
                                    Image(systemName: "repeat")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(vm.isRepeatEnabled ? .white : .white.opacity(0.55))
                                }
                                .buttonStyle(.plain)
                            }
                            .frame(width: coverSize, alignment: .center)

                            // Volume Bar
                            HStack(spacing: 10) {
                                Image(systemName: "speaker.fill")
                                    .font(.system(size: 11))
                                    .foregroundColor(.white.opacity(0.65))
                                Slider(
                                    value: Binding(
                                        get: { Double(vm.settings.volume) },
                                        set: { vm.setVolume(Float($0)) }
                                    ),
                                    in: 0...1
                                )
                                .tint(.white.opacity(0.85))
                                .controlSize(.mini)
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
            }
        }
    }

    @ViewBuilder
    private func appleMusicLyricsColumn(height: CGFloat) -> some View {
        let lines = displayLyrics
        if lines.isEmpty {
            VStack(spacing: 18) {
                SpectrumVisualizerView(bins: vm.spectrumBins)
                    .frame(height: 110)
                    .padding(16)
                    .background(Color.white.opacity(0.06))
                    .cornerRadius(16)
                Text(Loc.t("纯音乐或未检测到内嵌歌词", "Instrumental or no synced lyrics found"))
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.white.opacity(0.58))
            }
            .padding(.horizontal, 24)
        } else {
            let activeIdx = vm.activeLyricIndex ?? 0
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .center, spacing: 26) {
                        Spacer().frame(height: max(60, height * 0.16))
                        ForEach(Array(lines.enumerated()), id: \.element.id) { idx, line in
                            let isActive = idx == activeIdx
                            let dist = abs(idx - activeIdx)
                            let opacity = isActive ? 1.0 : max(0.30, 0.56 - Double(dist) * 0.055)
                            let blurRadius: CGFloat = isActive ? 0.0 : min(1.8, CGFloat(max(0, dist - 1)) * 0.35)

                            Button {
                                if vm.currentTrack == nil, let t = displayTrack {
                                    vm.playTrack(t)
                                }
                                vm.commitSeek(to: line.timeSeconds)
                            } label: {
                                VStack(alignment: .center, spacing: 6) {
                                    Text(line.text)
                                        .font(.system(size: isActive ? 34 : 28, weight: .heavy, design: .rounded))
                                        .foregroundColor(.white.opacity(opacity))
                                        .multilineTextAlignment(.center)
                                        .scaleEffect(isActive ? 1.03 : 0.96)
                                        .blur(radius: blurRadius)
                                        .shadow(color: isActive ? .white.opacity(0.22) : .clear, radius: 10)

                                    if showTranslation, let tr = line.translation, !tr.isEmpty {
                                        Text(tr)
                                            .font(.system(size: isActive ? 18 : 15, weight: .semibold, design: .rounded))
                                            .foregroundColor(.white.opacity(isActive ? 0.85 : opacity * 0.8))
                                            .multilineTextAlignment(.center)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .animation(.easeOut(duration: 0.25), value: isActive)
                            .id(idx)
                        }
                        Spacer().frame(height: max(80, height * 0.22))
                    }
                    .padding(.horizontal, 12)
                }
                .transparentScrollBackground()
                .onChange(of: vm.activeLyricIndex) { newIdx in
                    if let i = newIdx {
                        withAnimation(.easeInOut(duration: 0.35)) {
                            proxy.scrollTo(i, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    private func formatClock(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
