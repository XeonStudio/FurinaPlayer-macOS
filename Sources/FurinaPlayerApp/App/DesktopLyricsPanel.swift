import AppKit
import SwiftUI
import Combine

/// ECHO-referenced borderless floating Desktop Lyrics overlay controller (double/single line, word-by-word sweep, stroke, shadow, translation, romaji, hover controls, click-through lock).
final class DesktopLyricsPanelController: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private weak var viewModel: PlayerViewModel?
    private var cancellables: Set<AnyCancellable> = []
    private var frameSaveWorkItem: DispatchWorkItem?
    private var isUpdatingProgrammatically = false

    func attach(viewModel: PlayerViewModel) {
        self.viewModel = viewModel
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleConfigChange),
            name: NSNotification.Name("FurinaDesktopLyricsChanged"),
            object: nil
        )
        syncWithSettings()
    }

    @objc private func handleConfigChange() {
        syncWithSettings()
    }

    func syncWithSettings() {
        guard let vm = viewModel else { return }
        let cfg = vm.settings.desktopLyrics
        if cfg.enabled {
            ensurePanel(vm: vm)
            if let p = panel {
                p.ignoresMouseEvents = cfg.locked
                p.orderFront(nil)
            }
        } else {
            panel?.orderOut(nil)
        }
    }

    private func ensurePanel(vm: PlayerViewModel) {
        if let existing = panel {
            existing.ignoresMouseEvents = vm.settings.desktopLyrics.locked
            return
        }

        let defaultWidth: CGFloat = 780
        let defaultHeight: CGFloat = 175
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var initialRect = NSRect(
            x: screenFrame.midX - defaultWidth / 2,
            y: screenFrame.minY + 86,
            width: defaultWidth,
            height: defaultHeight
        )
        if let saved = vm.settings.desktopLyrics.savedFrame {
            let candidate = NSRect(x: saved.x, y: saved.y, width: max(420, saved.width), height: max(110, saved.height))
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(candidate) }) {
                initialRect = candidate
            }
        }

        let p = NSPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        p.delegate = self
        p.isFloatingPanel = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.isMovableByWindowBackground = true
        p.minSize = NSSize(width: 420, height: 110)
        p.ignoresMouseEvents = vm.settings.desktopLyrics.locked

        let host = NSHostingView(rootView: DesktopLyricsOverlayView(vm: vm))
        if #available(macOS 13.0, *) {
            host.sizingOptions = []
        }
        p.contentView = host
        isUpdatingProgrammatically = true
        p.setFrame(initialRect, display: true)
        isUpdatingProgrammatically = false
        self.panel = p
    }

    func windowDidMove(_ notification: Notification) {
        scheduleFrameSave()
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        scheduleFrameSave()
    }

    private func scheduleFrameSave() {
        guard !isUpdatingProgrammatically, let p = panel, let vm = viewModel else { return }
        frameSaveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak p, weak vm] in
            guard let p = p, let vm = vm else { return }
            let f = p.frame
            vm.settings.desktopLyrics.savedFrame = WindowFrameRecord(
                x: f.origin.x,
                y: f.origin.y,
                width: f.size.width,
                height: f.size.height
            )
            SettingsStore.shared.save(vm.settings)
        }
        frameSaveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: item)
    }
}

struct DesktopLyricsOverlayView: View {
    @ObservedObject var vm: PlayerViewModel
    @State private var isHovering = false

    private var dl: DesktopLyricsSettingsModel {
        vm.settings.desktopLyrics
    }

    private var activeTrackTitle: String {
        if let tr = vm.currentTrack ?? vm.featuredTrack {
            return "\(tr.title) — \(tr.artist)"
        }
        return "FurinaPlayer"
    }

    var body: some View {
        let lines = vm.currentLyrics
        let activeIdx = vm.activeLyricIndex ?? 0
        let activeLine: LyricLineItem? = lines.indices.contains(activeIdx) ? lines[activeIdx] : nil
        let nextLine: LyricLineItem? = lines.indices.contains(activeIdx + 1) ? lines[activeIdx + 1] : nil
        let nextNextTime: Double? = lines.indices.contains(activeIdx + 2) ? lines[activeIdx + 2].timeSeconds : nil

        VStack(spacing: 8) {
            // ECHO-style floating control toolbar revealed smoothly on hover
            if isHovering && !dl.locked {
                HStack(spacing: 10) {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.6))

                    Text(activeTrackTitle)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.8))
                        .lineLimit(1)

                    Spacer()

                    Button(action: { vm.playPrevious() }) {
                        Image(systemName: "backward.fill").font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .help(Loc.t("上一曲", "Previous Track"))

                    Button(action: { vm.togglePlayPause() }) {
                        Image(systemName: vm.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 12))
                    }
                    .buttonStyle(.plain)
                    .help(Loc.t("播放 / 暂停", "Play / Pause"))

                    Button(action: { vm.playNext() }) {
                        Image(systemName: "forward.fill").font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .help(Loc.t("下一曲", "Next Track"))

                    Divider().frame(height: 12).background(Color.white.opacity(0.2))

                    Button {
                        vm.searchOnlineLyrics()
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .help(Loc.t("在线匹配歌词", "Match Lyrics Online"))

                    Button {
                        vm.selectedTab = .settings
                        vm.snapshotSettingsCategory = "desktopLyrics"
                        NSApp.activate(ignoringOtherApps: true)
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .help(Loc.t("桌面歌词样式设置", "Desktop Lyrics Settings"))

                    Button {
                        vm.toggleDesktopLyricsLock()
                    } label: {
                        Image(systemName: "lock.open.fill")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .help(Loc.t("锁定位置 (鼠标穿透)", "Lock Position (Click-Through)"))

                    Button {
                        vm.settings.desktopLyrics.enabled = false
                        vm.saveDesktopLyricsSettings()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .buttonStyle(.plain)
                    .help(Loc.t("关闭桌面歌词", "Close Desktop Lyrics"))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.62))
                .cornerRadius(14)
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.18), lineWidth: 1))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            // Main Lyric Stage
            VStack(spacing: CGFloat(dl.lineSpacing)) {
                if let current = activeLine {
                    let progress: Double = dl.wordByWordEnabled
                        ? LyricParser.lineFillProgress(for: current, nextLineTime: nextLine?.timeSeconds, at: vm.currentTime)
                        : 1.0

                    // Optional Romaji row above main lyric (ECHO standard)
                    if dl.showRomaji, let roma = current.romaji, !roma.isEmpty {
                        styledSecondaryText(roma, size: CGFloat(dl.secondaryFontSize * 0.88))
                    }

                    // Primary active karaoke row
                    karaokePrimaryLine(
                        text: current.text,
                        progress: progress,
                        alignment: dl.lineMode == .double ? (activeIdx % 2 == 0 ? .leading : .trailing) : .center
                    )

                    // Translation for current line
                    if dl.showTranslation, let trans = current.translation, !trans.isEmpty {
                        styledSecondaryText(trans, size: CGFloat(dl.secondaryFontSize))
                    }

                    // Second line in ECHO double-row alternating layout
                    if dl.lineMode == .double, let nxt = nextLine {
                        let nextProg: Double = 0.0
                        let _ = nextNextTime
                        karaokePrimaryLine(
                            text: nxt.text,
                            progress: nextProg,
                            alignment: (activeIdx % 2 == 0) ? .trailing : .leading,
                            isSecondaryRow: true
                        )
                    }
                } else {
                    karaokePrimaryLine(
                        text: activeTrackTitle,
                        progress: 1.0,
                        alignment: .center
                    )
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill((isHovering && !dl.locked) ? Color.black.opacity(0.32) : Color.clear)
            )
            .opacity(dl.opacity)
        }
        .padding(8)
        .onHover { over in
            withAnimation(.easeInOut(duration: 0.16)) {
                isHovering = over
            }
        }
    }

    @ViewBuilder
    private func karaokePrimaryLine(
        text: String,
        progress: Double,
        alignment: Alignment,
        isSecondaryRow: Bool = false
    ) -> some View {
        let size = CGFloat(isSecondaryRow ? dl.fontSize * 0.86 : dl.fontSize)
        let font = AppFontHelper.font(family: dl.fontFamily, size: size, bold: true)
        let baseUnplayed = Color(hex: dl.unplayedColorHex, fallback: .white.opacity(0.88))
        let playedStart: Color = {
            switch dl.colorMode {
            case .theme: return Color.accentColor
            case .solid, .gradient: return Color(hex: dl.playedColorHex, fallback: Color.cyan)
            }
        }()
        let playedEnd: Color = (dl.colorMode == .gradient)
            ? Color(hex: dl.gradientEndColorHex, fallback: .pink)
            : playedStart

        ZStack(alignment: .leading) {
            // Layer 1: Stroke outline + Base unplayed text
            strokedText(text: text, font: font, color: baseUnplayed)

            // Layer 2: Word-by-word clipped karaoke highlight gradient
            if progress > 0.005 {
                strokedText(
                    text: text,
                    font: font,
                    gradient: LinearGradient(
                        colors: [playedStart, playedEnd],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    drawOutline: false
                )
                .mask(
                    GeometryReader { geo in
                        Rectangle()
                            .frame(width: max(0, geo.size.width * CGFloat(min(max(progress, 0), 1))))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                )
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .frame(maxWidth: .infinity, alignment: alignment)
        .shadow(
            color: dl.shadowEnabled ? Color.black.opacity(0.65) : .clear,
            radius: dl.shadowEnabled ? CGFloat(dl.shadowRadius) : 0,
            x: 0,
            y: dl.shadowEnabled ? 2 : 0
        )
    }

    @ViewBuilder
    private func strokedText(
        text: String,
        font: Font,
        color: Color? = nil,
        gradient: LinearGradient? = nil,
        drawOutline: Bool = true
    ) -> some View {
        let strokeColor = Color(hex: dl.strokeColorHex, fallback: .black)
        let sw = CGFloat(dl.strokeWidth)
        ZStack {
            if drawOutline && dl.strokeEnabled {
                let offsets: [(CGFloat, CGFloat)] = [
                    (-sw, 0), (sw, 0), (0, -sw), (0, sw),
                    (-sw * 0.7, -sw * 0.7), (sw * 0.7, -sw * 0.7),
                    (-sw * 0.7, sw * 0.7), (sw * 0.7, sw * 0.7)
                ]
                ForEach(0..<offsets.count, id: \.self) { idx in
                    Text(text)
                        .font(font)
                        .foregroundColor(strokeColor)
                        .offset(x: offsets[idx].0, y: offsets[idx].1)
                }
            }
            if let gradient = gradient {
                Text(text)
                    .font(font)
                    .foregroundStyle(gradient)
            } else {
                Text(text)
                    .font(font)
                    .foregroundColor(color ?? .white)
            }
        }
    }

    @ViewBuilder
    private func styledSecondaryText(_ text: String, size: CGFloat) -> some View {
        let font = AppFontHelper.font(family: dl.fontFamily, size: size, bold: false)
        let strokeColor = Color(hex: dl.strokeColorHex, fallback: .black)
        let textColor = Color(hex: dl.secondaryColorHex, fallback: Color.white.opacity(0.85))
        ZStack {
            if dl.strokeEnabled {
                ForEach(0..<4, id: \.self) { i in
                    let dx: CGFloat = (i == 0 ? -1 : (i == 1 ? 1 : 0))
                    let dy: CGFloat = (i == 2 ? -1 : (i == 3 ? 1 : 0))
                    Text(text)
                        .font(font)
                        .foregroundColor(strokeColor)
                        .offset(x: dx, y: dy)
                }
            }
            Text(text)
                .font(font)
                .foregroundColor(textColor)
        }
        .multilineTextAlignment(.center)
        .shadow(
            color: dl.shadowEnabled ? Color.black.opacity(0.55) : .clear,
            radius: dl.shadowEnabled ? CGFloat(dl.shadowRadius * 0.5) : 0
        )
    }
}
