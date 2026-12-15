import AppKit
import CoreText
import ImageIO
import SwiftUI

enum PetResourceLoader {
    private static var registeredFontNames: [String: String] = [:]
    private static var firstFrameCache: [String: NSImage] = [:]

    static func url(for name: String, ext: String, customPath: String? = nil) -> URL? {
        if let customPath = customPath?.trimmingCharacters(in: .whitespacesAndNewlines),
           !customPath.isEmpty,
           FileManager.default.fileExists(atPath: customPath) {
            return URL(fileURLWithPath: customPath)
        }
        if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Pet") {
            return url
        }
        if let url = Bundle.main.url(forResource: name, withExtension: ext) {
            return url
        }
        let cwdCandidate = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Sources/FurinaPlayerApp/Resources/Pet/\(name).\(ext)")
        if FileManager.default.fileExists(atPath: cwdCandidate.path) {
            return cwdCandidate
        }
        var dir = Bundle.main.bundleURL
        for _ in 0..<6 {
            dir.deleteLastPathComponent()
            let candidate = dir.appendingPathComponent("Sources/FurinaPlayerApp/Resources/Pet/\(name).\(ext)")
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    static func image(named name: String) -> NSImage? {
        guard let url = url(for: name, ext: "png") else { return nil }
        return NSImage(contentsOf: url)
    }

    static func imagePixelSize(named name: String) -> CGSize? {
        guard let img = image(named: name) else { return nil }
        if let rep = img.representations.first, rep.pixelsWide > 0 && rep.pixelsHigh > 0 {
            return CGSize(width: CGFloat(rep.pixelsWide), height: CGFloat(rep.pixelsHigh))
        }
        return img.size.width > 0 && img.size.height > 0 ? img.size : nil
    }

    static func firstFrameImage(forResource name: String, customPath: String? = nil) -> NSImage? {
        let key = "\(name)|\(customPath ?? "")"
        if let cached = firstFrameCache[key] {
            return cached
        }
        guard let url = url(for: name, ext: "gif", customPath: customPath) else { return nil }
        let result: NSImage?
        if let src = CGImageSourceCreateWithURL(url as CFURL, nil),
           let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) {
            result = NSImage(cgImage: cg, size: NSSize(width: CGFloat(cg.width), height: CGFloat(cg.height)))
        } else {
            result = NSImage(contentsOf: url)
        }
        if let result = result {
            firstFrameCache[key] = result
        }
        return result
    }

    static func registerCustomFontIfNeeded(at path: String) -> String? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, FileManager.default.fileExists(atPath: trimmed) else {
            return nil
        }
        if let cached = registeredFontNames[trimmed] {
            return cached
        }
        let url = URL(fileURLWithPath: trimmed)
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        if let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
           let first = descriptors.first {
            if let psName = CTFontDescriptorCopyAttribute(first, kCTFontNameAttribute) as? String, !psName.isEmpty {
                registeredFontNames[trimmed] = psName
                return psName
            }
            if let familyName = CTFontDescriptorCopyAttribute(first, kCTFontFamilyNameAttribute) as? String, !familyName.isEmpty {
                registeredFontNames[trimmed] = familyName
                return familyName
            }
        }
        return nil
    }
}

struct FurinaPetView: View {
    @ObservedObject var vm: PlayerViewModel
    @State private var isClicked: Bool = false
    @State private var clickGeneration: Int = 0
    @State private var clickResetWorkItem: DispatchWorkItem?
    @State private var isHoveringControls: Bool = false
    @State private var isControlBarVisible: Bool = true
    @State private var controlBarHideWorkItem: DispatchWorkItem?

    private let controlBarTimeoutMs: Int = 2500
    private var cfg: DesktopPetSettingsModel { vm.settings.desktopPet }

    private var activePreset: PetCharacterPreset {
        PetCharacterPreset.resolve(cfg.petPreset)
    }

    private var activeState: PetAnimationState {
        if isClicked { return .click }
        if let preview = vm.petPreviewState { return preview }
        return vm.isPlaying ? .groove : .idle
    }

    private func gifURL(for state: PetAnimationState) -> URL? {
        let preset = activePreset
        switch state {
        case .idle:
            return PetResourceLoader.url(for: preset.idleResource, ext: "gif", customPath: cfg.idleGifPath)
        case .groove:
            return PetResourceLoader.url(for: preset.grooveResource, ext: "gif", customPath: cfg.grooveGifPath)
        case .click:
            return PetResourceLoader.url(for: preset.clickResource, ext: "gif", customPath: cfg.clickGifPath)
        }
    }

    private var activeGifURL: URL? {
        gifURL(for: activeState)
    }

    private var playbackSpec: PetGifPlaybackSpec {
        let urlPath = activeGifURL?.path ?? ""
        let gen = (activeState == .click) ? clickGeneration : 0
        let key = "\(cfg.petPreset)|\(activeState.rawValue)|\(urlPath)|\(gen)"
        return PetGifPlaybackSpec(key: key, urlPath: urlPath, speed: cfg.gifSpeed)
    }

    var body: some View {
        let scale = CGFloat(min(max(cfg.petScale, 0.10), 2.00))
        let petWidth = 170.0 * scale
        let petHeight = 150.0 * scale

        let bScale = CGFloat(min(max(cfg.bubbleSize, 0.6), 1.8))
        let bubbleSpec = PetBubbleThemeSpec.resolve(cfg.bubbleStyle)

        VStack(spacing: cfg.showLyricsBubble ? bubbleSpec.bottomPetClearance * bScale : 8) {
            if cfg.showLyricsBubble {
                PetLyricBubbleView(vm: vm)
            }

            PetAnimatedGifView(
                spec: playbackSpec,
                fallbackSymbol: vm.isPlaying ? "waveform.circle.fill" : "sparkles"
            )
            .frame(width: petWidth, height: petHeight)
            .overlay(
                PetDragAndTapOverlay(
                    onTap: {
                        revealControlBar()
                        triggerClickAnimation()
                    },
                    onHoverActivity: {
                        revealControlBar()
                    }
                )
            )
            .contextMenu {
                Menu(Loc.t("切换形象预设", "Pet Character Preset")) {
                    ForEach(PetCharacterPreset.allPresets) { preset in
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
                            if cfg.petPreset == preset.id {
                                Label(preset.displayTitle, systemImage: "checkmark")
                            } else {
                                Text(preset.displayTitle)
                            }
                        }
                    }
                }
                Button(vm.isPlaying ? Loc.t("暂停播放", "Pause") : Loc.t("播放音乐", "Play")) {
                    vm.togglePlayPause()
                }
                Button(Loc.t("触发点击互动", "Trigger Click Reaction")) {
                    revealControlBar()
                    triggerClickAnimation()
                }
                Button(cfg.showLyricsBubble ? Loc.t("隐藏歌词气泡", "Hide Lyric Bubble") : Loc.t("显示歌词气泡", "Show Lyric Bubble")) {
                    vm.settings.desktopPet.showLyricsBubble.toggle()
                    vm.notifyPetSettingsChanged()
                }
                Divider()
                Button(Loc.t("重置看板娘位置", "Reset Pet Position")) {
                    vm.requestPetResetPosition()
                }
                Button(Loc.t("隐藏看板娘", "Hide Desktop Pet")) {
                    vm.settings.desktopPet.visible = false
                    vm.petWindowVisible = false
                    vm.notifyPetSettingsChanged()
                }
            }
            .shadow(color: Color.black.opacity(0.28), radius: 8, x: 0, y: 4)
            .onChange(of: vm.petClickTriggerCounter) { _ in
                revealControlBar()
                triggerClickAnimation()
            }
            .onChange(of: vm.isPlaying) { _ in
                if vm.petPreviewState != nil {
                    vm.petPreviewState = nil
                }
            }

            compactTransportBar
                .opacity(isControlBarVisible ? 1.0 : 0.0)
                .scaleEffect(isControlBarVisible ? 1.0 : 0.94, anchor: .top)
                .allowsHitTesting(isControlBarVisible)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .onAppear {
            scheduleControlBarAutoHide()
        }
    }

    private var compactTransportBar: some View {
        HStack(spacing: 6) {
            petControlButton(systemName: "backward.end.fill", help: Loc.t("上一曲", "Previous Track")) {
                revealControlBar()
                vm.playPrevious()
            }

            petControlButton(
                systemName: vm.isPlaying ? "pause.fill" : "play.fill",
                help: Loc.t("播放 / 暂停", "Play / Pause"),
                emphasized: true
            ) {
                revealControlBar()
                vm.togglePlayPause()
            }

            petControlButton(systemName: "forward.end.fill", help: Loc.t("下一曲", "Next Track")) {
                revealControlBar()
                vm.playNext()
            }

            Divider()
                .frame(height: 14)
                .background(Color.white.opacity(0.22))

            petControlButton(systemName: "scope", help: Loc.t("重置看板娘位置", "Reset Pet Position")) {
                revealControlBar()
                vm.requestPetResetPosition()
            }

            petControlButton(systemName: "xmark", help: Loc.t("隐藏看板娘", "Hide Desktop Pet")) {
                vm.settings.desktopPet.visible = false
                vm.petWindowVisible = false
                vm.notifyPetSettingsChanged()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(Color(red: 0.08, green: 0.12, blue: 0.22).opacity(isHoveringControls ? 0.90 : 0.78))
        )
        .overlay(
            Capsule()
                .stroke(Color(red: 0.45, green: 0.78, blue: 1.0).opacity(0.45), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.32), radius: 8, x: 0, y: 3)
        .onHover { hovering in
            isHoveringControls = hovering
            if hovering {
                controlBarHideWorkItem?.cancel()
                if !isControlBarVisible {
                    withAnimation(.easeOut(duration: 0.16)) {
                        isControlBarVisible = true
                    }
                }
            } else {
                scheduleControlBarAutoHide()
            }
        }
    }

    private func revealControlBar() {
        controlBarHideWorkItem?.cancel()
        if !isControlBarVisible {
            withAnimation(.easeOut(duration: 0.16)) {
                isControlBarVisible = true
            }
        }
        if !isHoveringControls {
            scheduleControlBarAutoHide()
        }
    }

    private func scheduleControlBarAutoHide() {
        controlBarHideWorkItem?.cancel()
        let work = DispatchWorkItem {
            if !isHoveringControls {
                withAnimation(.easeInOut(duration: 0.22)) {
                    isControlBarVisible = false
                }
            }
        }
        controlBarHideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(controlBarTimeoutMs), execute: work)
    }

    private func petControlButton(
        systemName: String,
        help: String,
        emphasized: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: emphasized ? 12 : 10.5, weight: .semibold))
                .foregroundColor(emphasized ? Color(red: 0.45, green: 0.85, blue: 1.0) : .white.opacity(0.92))
                .frame(width: 24, height: 22)
                .background(emphasized ? Color.white.opacity(0.14) : Color.clear)
                .clipShape(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func triggerClickAnimation() {
        clickResetWorkItem?.cancel()
        clickGeneration &+= 1
        isClicked = true
        let rawDuration = PetGifAnimator.gifTotalDuration(for: gifURL(for: .click))
        let speed = min(max(cfg.gifSpeed, 0.3), 2.0)
        let effectiveDuration = max(1.2, min(5.5, rawDuration / speed))
        let work = DispatchWorkItem {
            isClicked = false
        }
        clickResetWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + effectiveDuration, execute: work)
    }
}

private struct PetBubbleThemeSpec {
    let prefix: String
    let fillColor: Color
    let borderColor: Color
    let innerBorderColor: Color?
    let borderWidth: CGFloat
    let cornerRadius: CGFloat
    let cornerScale: CGFloat
    let horizPad: CGFloat
    let verticalGap: CGFloat
    let bottomPetClearance: CGFloat
    let tlOffX: CGFloat
    let tlOffY: CGFloat
    let trOffX: CGFloat
    let trOffY: CGFloat
    let blOffX: CGFloat
    let blOffY: CGFloat
    let brOffX: CGFloat
    let brOffY: CGFloat

    static func resolve(_ style: String) -> PetBubbleThemeSpec {
        switch style {
        case "classic":
            return PetBubbleThemeSpec(
                prefix: "pet_bubble",
                fillColor: Color.white.opacity(0.955),
                borderColor: Color(hex: "#1E3A8A"),
                innerBorderColor: nil,
                borderWidth: 2.4,
                cornerRadius: 6,
                cornerScale: 0.30,
                horizPad: 24,
                verticalGap: 34,
                bottomPetClearance: 16,
                tlOffX: 40, tlOffY: 84,
                trOffX: 37, trOffY: 84,
                blOffX: 35, blOffY: 48,
                brOffX: 46, brOffY: 44
            )
        case "ice":
            return PetBubbleThemeSpec(
                prefix: "pet_bubble_ice",
                fillColor: Color.white.opacity(0.955),
                borderColor: Color(hex: "#38BDF8"),
                innerBorderColor: nil,
                borderWidth: 2.0,
                cornerRadius: 10,
                cornerScale: 0.36,
                horizPad: 28,
                verticalGap: 34,
                bottomPetClearance: 20,
                tlOffX: 9, tlOffY: 12,
                trOffX: 53, trOffY: 6,
                blOffX: 6, blOffY: 29,
                brOffX: 108, brOffY: 64
            )
        case "umbrella":
            return PetBubbleThemeSpec(
                prefix: "pet_bubble_umbrella",
                fillColor: Color.white.opacity(0.955),
                borderColor: Color(hex: "#5B6AD0"),
                innerBorderColor: nil,
                borderWidth: 2.3,
                cornerRadius: 12,
                cornerScale: 0.36,
                horizPad: 28,
                verticalGap: 38,
                bottomPetClearance: 22,
                tlOffX: 40, tlOffY: 48,
                trOffX: 78, trOffY: 50,
                blOffX: 39, blOffY: 61,
                brOffX: 98, brOffY: 61
            )
        case "angel":
            return PetBubbleThemeSpec(
                prefix: "pet_bubble_angel",
                fillColor: Color.white.opacity(0.955),
                borderColor: Color(hex: "#60A5FA"),
                innerBorderColor: Color(hex: "#1D4ED8").opacity(0.75),
                borderWidth: 2.2,
                cornerRadius: 8,
                cornerScale: 0.36,
                horizPad: 28,
                verticalGap: 36,
                bottomPetClearance: 20,
                tlOffX: 26, tlOffY: 59,
                trOffX: 73, trOffY: 39,
                blOffX: 31, blOffY: 26,
                brOffX: 98, brOffY: 26
            )
        default: // "crown"
            return PetBubbleThemeSpec(
                prefix: "pet_bubble_crown",
                fillColor: Color.white.opacity(0.955),
                borderColor: Color(hex: "#60A5FA"),
                innerBorderColor: nil,
                borderWidth: 2.2,
                cornerRadius: 12,
                cornerScale: 0.36,
                horizPad: 28,
                verticalGap: 36,
                bottomPetClearance: 20,
                tlOffX: 19, tlOffY: 36,
                trOffX: 67, trOffY: 28,
                blOffX: 23, blOffY: 29,
                brOffX: 112, brOffY: 49
            )
        }
    }
}

private struct PetBubbleLineEntry: Identifiable, Equatable {
    let id: String
    let text: String
    let isCurrent: Bool
    let baseOpacity: Double
}

struct PetLyricBubbleView: View {
    @ObservedObject var vm: PlayerViewModel

    private var cfg: DesktopPetSettingsModel { vm.settings.desktopPet }

    private var activeLyricIndex: Int? {
        guard let idx = vm.activeLyricIndex, vm.currentLyrics.indices.contains(idx) else {
            return nil
        }
        return idx
    }

    private var activePreset: PetCharacterPreset {
        PetCharacterPreset.resolve(cfg.petPreset)
    }

    private var stackedEntries: [PetBubbleLineEntry] {
        let isGrooving = (vm.petPreviewState == .groove) || (vm.petPreviewState == nil && vm.isPlaying)

        if isGrooving {
            if let idx = activeLyricIndex {
                var list: [PetBubbleLineEntry] = []
                if idx >= 2 {
                    let t2 = vm.currentLyrics[idx - 2].text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t2.isEmpty {
                        list.append(PetBubbleLineEntry(id: "prev2-\(idx - 2)", text: t2, isCurrent: false, baseOpacity: 0.68))
                    }
                }
                if idx >= 1 {
                    let t1 = vm.currentLyrics[idx - 1].text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t1.isEmpty {
                        list.append(PetBubbleLineEntry(id: "prev1-\(idx - 1)", text: t1, isCurrent: false, baseOpacity: 0.86))
                    }
                }
                let cur = vm.currentLyrics[idx].text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cur.isEmpty {
                    list.append(PetBubbleLineEntry(id: "cur-\(idx)", text: cur, isCurrent: true, baseOpacity: 1.0))
                }
                if !list.isEmpty {
                    return list
                }
            }

            if let track = vm.currentTrack, !track.title.isEmpty {
                let label = track.artist.isEmpty ? track.title : "\(track.title) - \(track.artist)"
                return [PetBubbleLineEntry(id: "track-\(track.id)", text: label, isCurrent: true, baseOpacity: 1.0)]
            }
        }

        return [
            PetBubbleLineEntry(
                id: "standby",
                text: activePreset.restingStatusText,
                isCurrent: false,
                baseOpacity: 1.0
            )
        ]
    }

    private func bubbleNSFont(size: CGFloat, bold: Bool) -> NSFont {
        if !cfg.customFontPath.isEmpty,
           let customName = PetResourceLoader.registerCustomFontIfNeeded(at: cfg.customFontPath),
           let custom = NSFont(name: customName, size: size) {
            return custom
        }
        if cfg.fontFamily != "system", let named = NSFont(name: cfg.fontFamily, size: size) {
            if bold,
               let converted = NSFontManager.shared.convert(named, toHaveTrait: .boldFontMask) as NSFont? {
                return converted
            }
            return named
        }
        return NSFont.systemFont(ofSize: size, weight: bold ? .bold : .semibold)
    }

    private func bubbleFont(size: CGFloat, bold: Bool) -> Font {
        if !cfg.customFontPath.isEmpty,
           let customName = PetResourceLoader.registerCustomFontIfNeeded(at: cfg.customFontPath) {
            return Font.custom(customName, size: size)
        }
        return AppFontHelper.font(family: cfg.fontFamily, size: size, bold: bold)
    }

    private func textGradient(isCurrent: Bool, highlighted: Bool) -> LinearGradient {
        let base = Color(hex: cfg.textColorHex, fallback: Color(hex: "#D97706"))
        let secondary = Color(hex: cfg.gradientSecondaryHex, fallback: Color(hex: "#EC4899"))
        let highlight = Color(hex: cfg.highlightColorHex, fallback: Color(hex: "#38BDF8"))
        if cfg.gradientEnabled {
            let start = highlighted ? highlight : base
            return LinearGradient(colors: [start, secondary], startPoint: .leading, endPoint: .trailing)
        }
        let solid = (highlighted || isCurrent && cfg.highlightEnabled && activeLyricIndex != nil) ? highlight : base
        return LinearGradient(colors: [solid, solid], startPoint: .leading, endPoint: .trailing)
    }

    private func measureBubbleMetrics(
        text: String,
        fontSize: CGFloat,
        bold: Bool,
        bScale: CGFloat,
        theme: PetBubbleThemeSpec
    ) -> (width: CGFloat, height: CGFloat, lineCount: Int) {
        let minBubbleW = 128.0 * bScale
        let maxBubbleW = 356.0 * bScale
        let horizPad = theme.horizPad * bScale
        let maxTextW = max(40.0, maxBubbleW - horizPad * 2.0)

        let font = bubbleNSFont(size: fontSize, bold: bold)
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let framesetter = CTFramesetterCreateWithAttributedString(attrStr)
        let constraint = CGSize(width: maxTextW, height: 400.0)
        let fitSize = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter,
            CFRangeMake(0, attrStr.length),
            nil,
            constraint,
            nil
        )

        let path = CGMutablePath()
        path.addRect(CGRect(origin: .zero, size: CGSize(width: maxTextW, height: 400.0)))
        let frame = CTFramesetterCreateFrame(framesetter, CFRangeMake(0, attrStr.length), path, nil)
        let ctLines = CTFrameGetLines(frame) as? [CTLine] ?? []
        let lineCount = max(1, min(3, ctLines.count))

        var maxLineW = fitSize.width
        if !ctLines.isEmpty {
            maxLineW = ctLines.prefix(3).reduce(0.0) { partial, line in
                max(partial, CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
            }
        }

        let width = min(maxBubbleW, max(minBubbleW, ceil(maxLineW + horizPad * 2.0)))
        let baseH: CGFloat = (lineCount == 1) ? 30.0 : (lineCount == 2 ? 44.0 : 58.0)
        let height = baseH * bScale
        return (width, height, lineCount)
    }

    var body: some View {
        let bScale = CGFloat(min(max(cfg.bubbleSize, 0.6), 1.6))
        let theme = PetBubbleThemeSpec.resolve(cfg.bubbleStyle)
        let userAlpha = min(max(cfg.textOpacity, 0.2), 1.0)
        let entries = stackedEntries

        VStack(spacing: theme.verticalGap * bScale) {
            ForEach(entries) { entry in
                singleBubble(
                    entry: entry,
                    bScale: bScale,
                    theme: theme,
                    userAlpha: userAlpha
                )
            }
        }
        .padding(.top, 18 * bScale)
        .padding(.bottom, 10 * bScale)
        .animation(.easeOut(duration: 0.34), value: entries.map(\.id))
    }

    @ViewBuilder
    private func singleBubble(
        entry: PetBubbleLineEntry,
        bScale: CGFloat,
        theme: PetBubbleThemeSpec,
        userAlpha: Double
    ) -> some View {
        let isHighlighted = entry.isCurrent && cfg.highlightEnabled && (activeLyricIndex != nil || vm.isPlaying)
        let fontSize: CGFloat = (entry.isCurrent ? 13.8 : 12.2) * bScale
        let metrics = measureBubbleMetrics(
            text: entry.text,
            fontSize: fontSize,
            bold: entry.isCurrent,
            bScale: bScale,
            theme: theme
        )
        let strokeColor = isHighlighted
            ? Color(hex: cfg.highlightColorHex, fallback: theme.borderColor)
            : theme.borderColor
        let strokeWidth = theme.borderWidth * (isHighlighted ? 1.25 : 1.0) * bScale
        let radius = theme.cornerRadius * bScale
        let cornerScale = theme.cornerScale * bScale
        let combinedOpacity = min(max(entry.baseOpacity * userAlpha, 0.02), 1.0)

        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(theme.fillColor)
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .stroke(strokeColor, lineWidth: strokeWidth)
                )
                .overlay(
                    Group {
                        if let inner = theme.innerBorderColor {
                            RoundedRectangle(cornerRadius: max(4, radius - 3 * bScale), style: .continuous)
                                .stroke(inner, lineWidth: 1.0 * bScale)
                                .padding(3.2 * bScale)
                        }
                    }
                )
                .frame(width: metrics.width, height: metrics.height)
                .shadow(color: Color.black.opacity(entry.isCurrent ? 0.22 : 0.14), radius: 5 * bScale, x: 0, y: 2.5 * bScale)

            Text(entry.text)
                .font(bubbleFont(size: fontSize, bold: entry.isCurrent))
                .foregroundStyle(textGradient(isCurrent: entry.isCurrent, highlighted: isHighlighted))
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .truncationMode(.tail)
                .padding(.horizontal, theme.horizPad * bScale)
                .frame(width: metrics.width, height: metrics.height, alignment: .center)

            cornerAsset("\(theme.prefix)_tl", scale: cornerScale)
                .offset(x: -theme.tlOffX * cornerScale, y: -theme.tlOffY * cornerScale)

            cornerAsset("\(theme.prefix)_tr", scale: cornerScale)
                .offset(x: metrics.width - theme.trOffX * cornerScale, y: -theme.trOffY * cornerScale)

            cornerAsset("\(theme.prefix)_bl", scale: cornerScale)
                .offset(x: -theme.blOffX * cornerScale, y: metrics.height - theme.blOffY * cornerScale)

            cornerAsset("\(theme.prefix)_br", scale: cornerScale)
                .offset(x: metrics.width - theme.brOffX * cornerScale, y: metrics.height - theme.brOffY * cornerScale)
        }
        .frame(width: metrics.width, height: metrics.height)
        .opacity(combinedOpacity)
    }

    @ViewBuilder
    private func cornerAsset(_ name: String, scale: CGFloat) -> some View {
        if let nsImg = PetResourceLoader.image(named: name),
           let pxSize = PetResourceLoader.imagePixelSize(named: name) {
            Image(nsImage: nsImg)
                .resizable()
                .interpolation(.high)
                .frame(width: pxSize.width * scale, height: pxSize.height * scale)
                .allowsHitTesting(false)
        }
    }
}

final class FurinaPetPanelController: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private weak var viewModel: PlayerViewModel?
    private var frameSaveWorkItem: DispatchWorkItem?
    private var isUpdatingProgrammatically = false
    private var observersRegistered = false

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func attach(viewModel: PlayerViewModel) {
        self.viewModel = viewModel
        guard !observersRegistered else { return }
        observersRegistered = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSettingsChanged),
            name: PlayerViewModel.petSettingsDidChangeNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleResetPosition),
            name: PlayerViewModel.petResetPositionNotification,
            object: nil
        )
    }

    func showIfNeeded(viewModel: PlayerViewModel) {
        attach(viewModel: viewModel)
        if viewModel.settings.desktopPet.visible {
            ensurePanel(viewModel: viewModel)
            panel?.orderFront(nil)
            viewModel.petWindowVisible = true
        } else {
            viewModel.petWindowVisible = false
        }
    }

    func toggle(viewModel: PlayerViewModel) {
        attach(viewModel: viewModel)
        if let p = panel, p.isVisible {
            p.orderOut(nil)
            viewModel.petWindowVisible = false
            if viewModel.settings.desktopPet.visible {
                viewModel.settings.desktopPet.visible = false
                SettingsStore.shared.save(viewModel.settings)
            }
            return
        }

        ensurePanel(viewModel: viewModel)
        if !viewModel.settings.desktopPet.visible {
            viewModel.settings.desktopPet.visible = true
            SettingsStore.shared.save(viewModel.settings)
        }
        panel?.orderFront(nil)
        viewModel.petWindowVisible = true
    }

    @objc private func handleSettingsChanged() {
        guard let vm = viewModel else { return }
        if vm.settings.desktopPet.visible {
            ensurePanel(viewModel: vm)
            resizePanelPreservingAnchor(vm: vm)
            if panel?.isVisible != true {
                panel?.orderFront(nil)
            }
            if !vm.petWindowVisible {
                vm.petWindowVisible = true
            }
        } else {
            if panel?.isVisible == true {
                panel?.orderOut(nil)
            }
            if vm.petWindowVisible {
                vm.petWindowVisible = false
            }
        }
    }

    @objc private func handleResetPosition() {
        guard let vm = viewModel else { return }
        ensurePanel(viewModel: vm)
        guard let p = panel else { return }
        let targetSize = computedPanelSize(for: vm.settings.desktopPet)
        let origin = defaultSafeOrigin(for: targetSize)
        isUpdatingProgrammatically = true
        p.setFrame(NSRect(origin: origin, size: targetSize), display: true)
        isUpdatingProgrammatically = false
        vm.settings.desktopPet.savedFrame = WindowFrameRecord(
            x: origin.x,
            y: origin.y,
            width: targetSize.width,
            height: targetSize.height
        )
        SettingsStore.shared.save(vm.settings)
    }

    private func computedPanelSize(for cfg: DesktopPetSettingsModel) -> NSSize {
        Self.panelSize(for: cfg)
    }

    static func panelSize(for cfg: DesktopPetSettingsModel) -> NSSize {
        let pScale = CGFloat(min(max(cfg.petScale, 0.10), 2.00))
        let bScale = CGFloat(min(max(cfg.bubbleSize, 0.6), 1.6))
        let petW = 170.0 * pScale
        let petH = 150.0 * pScale
        let bubbleAreaW = cfg.showLyricsBubble ? max(260.0, 440.0 * bScale) : 0.0
        let bubbleAreaH = cfg.showLyricsBubble ? max(120.0, 276.0 * bScale) : 0.0
        let width = ceil(max(petW, max(bubbleAreaW, 210.0)) + 28.0)
        let height = ceil(bubbleAreaH + petH + 64.0)
        return NSSize(width: max(120.0, width), height: max(80.0, height))
    }

    private func defaultSafeOrigin(for size: NSSize) -> NSPoint {
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let maxX = max(screenFrame.minX, screenFrame.maxX - size.width)
        let maxY = max(screenFrame.minY, screenFrame.maxY - size.height)
        let x = min(max(screenFrame.minX + 80.0, screenFrame.minX), maxX)
        let y = min(max(screenFrame.minY + 120.0, screenFrame.minY), maxY)
        return NSPoint(x: x, y: y)
    }

    private func ensurePanel(viewModel: PlayerViewModel) {
        if let existing = panel {
            resizePanelPreservingAnchor(vm: viewModel, targetPanel: existing)
            return
        }

        let size = computedPanelSize(for: viewModel.settings.desktopPet)
        var origin = defaultSafeOrigin(for: size)
        if let saved = viewModel.settings.desktopPet.savedFrame {
            let candidate = NSRect(x: saved.x, y: saved.y, width: size.width, height: size.height)
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(candidate) }) {
                origin = candidate.origin
            }
        }
        let initialRect = NSRect(origin: origin, size: size)

        let p = NSPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.delegate = self
        p.isFloatingPanel = true
        p.level = .floating
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.isMovableByWindowBackground = true
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let petHost = NSHostingController(rootView: FurinaPetView(vm: viewModel))
        if #available(macOS 13.0, *) {
            petHost.sizingOptions = []
        }
        p.contentViewController = petHost
        isUpdatingProgrammatically = true
        p.setFrame(initialRect, display: true)
        isUpdatingProgrammatically = false
        self.panel = p
    }

    private func resizePanelPreservingAnchor(vm: PlayerViewModel, targetPanel: NSPanel? = nil) {
        guard let p = targetPanel ?? panel else { return }
        let newSize = computedPanelSize(for: vm.settings.desktopPet)
        let cur = p.frame
        if abs(cur.size.width - newSize.width) < 1.0 && abs(cur.size.height - newSize.height) < 1.0 {
            return
        }
        // Keep bottom-center anchored as petScale or bubbleSize changes
        let newX = cur.midX - newSize.width * 0.5
        let newY = cur.minY
        var nextRect = NSRect(x: newX, y: newY, width: newSize.width, height: newSize.height)
        if let screen = p.screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
            nextRect.origin.x = min(max(nextRect.origin.x, screen.minX), max(screen.minX, screen.maxX - newSize.width))
            nextRect.origin.y = min(max(nextRect.origin.y, screen.minY), max(screen.minY, screen.maxY - newSize.height))
        }
        isUpdatingProgrammatically = true
        p.setFrame(nextRect, display: true)
        p.contentView?.needsLayout = true
        p.contentView?.layoutSubtreeIfNeeded()
        isUpdatingProgrammatically = false
    }

    func windowDidMove(_ notification: Notification) {
        scheduleFrameSave()
    }

    private func scheduleFrameSave() {
        guard !isUpdatingProgrammatically, let p = panel, let vm = viewModel else { return }
        frameSaveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak p, weak vm] in
            guard let p = p, let vm = vm else { return }
            let f = p.frame
            vm.settings.desktopPet.savedFrame = WindowFrameRecord(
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

struct PetGifPlaybackSpec: Equatable {
    let key: String
    let urlPath: String
    let speed: Double
}

struct PetAnimatedGifView: View {
    let spec: PetGifPlaybackSpec
    let fallbackSymbol: String

    @StateObject private var animator = PetGifAnimator()

    var body: some View {
        Group {
            if let img = animator.currentFrame {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: fallbackSymbol)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding(6)
                    .foregroundColor(Color(red: 0.45, green: 0.85, blue: 1.0))
            }
        }
        .onAppear {
            animator.configure(spec: spec)
        }
        .onChange(of: spec) { newSpec in
            animator.configure(spec: newSpec)
        }
        .onDisappear {
            animator.stop()
        }
    }
}

@MainActor
final class PetGifAnimator: ObservableObject {
    @Published var currentFrame: NSImage? = nil

    private var loadedKey: String = ""
    private var frames: [(image: NSImage, duration: TimeInterval)] = []
    private var currentFrameIndex: Int = 0
    private var currentSpeed: Double = 1.0
    private var timer: Timer?

    deinit {
        timer?.invalidate()
    }

    func configure(spec: PetGifPlaybackSpec) {
        let url = spec.urlPath.isEmpty ? nil : URL(fileURLWithPath: spec.urlPath)
        configure(sourceKey: spec.key, url: url, speed: spec.speed)
    }

    func configure(sourceKey: String, url: URL?, speed: Double) {
        let clampedSpeed = min(max(speed, 0.3), 2.0)
        let speedChanged = abs(clampedSpeed - currentSpeed) > 0.01
        currentSpeed = clampedSpeed

        if loadedKey != sourceKey {
            loadedKey = sourceKey
            stop()
            if let url = url {
                frames = Self.parseGifFrames(from: url)
            } else {
                frames = []
            }
            currentFrameIndex = 0
            currentFrame = frames.first?.image
            if frames.count > 1 {
                scheduleNextFrame()
            }
        } else if speedChanged && frames.count > 1 {
            scheduleNextFrame()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    static func gifTotalDuration(for url: URL?) -> TimeInterval {
        guard let url = url,
              let src = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return 1.6
        }
        let count = CGImageSourceGetCount(src)
        guard count > 0 else { return 1.6 }
        var total: TimeInterval = 0
        for idx in 0..<count {
            total += frameDelay(from: src, index: idx)
        }
        return max(1.0, total)
    }

    private static func frameDelay(from src: CGImageSource, index: Int) -> TimeInterval {
        guard let props = CGImageSourceCopyPropertiesAtIndex(src, index, nil) as? [CFString: Any],
              let gifDict = props[kCGImagePropertyGIFDictionary] as? [CFString: Any] else {
            return 0.1
        }
        let unclamped = gifDict[kCGImagePropertyGIFUnclampedDelayTime] as? Double
        let clamped = gifDict[kCGImagePropertyGIFDelayTime] as? Double
        let raw = unclamped ?? clamped ?? 0.1
        return max(0.02, raw > 0.005 ? raw : 0.1)
    }

    private static func parseGifFrames(from url: URL) -> [(image: NSImage, duration: TimeInterval)] {
        if let src = CGImageSourceCreateWithURL(url as CFURL, nil) {
            let count = CGImageSourceGetCount(src)
            if count > 0 {
                var result: [(image: NSImage, duration: TimeInterval)] = []
                result.reserveCapacity(count)
                for idx in 0..<count {
                    if let cg = CGImageSourceCreateImageAtIndex(src, idx, nil) {
                        let size = NSSize(width: CGFloat(cg.width), height: CGFloat(cg.height))
                        result.append((NSImage(cgImage: cg, size: size), frameDelay(from: src, index: idx)))
                    }
                }
                if !result.isEmpty {
                    return result
                }
            }
        }
        if let img = NSImage(contentsOf: url) {
            return [(img, 0.1)]
        }
        return []
    }

    private func scheduleNextFrame() {
        timer?.invalidate()
        guard frames.count > 1 else { return }
        if currentFrameIndex >= frames.count {
            currentFrameIndex = 0
        }
        let current = frames[currentFrameIndex]
        currentFrame = current.image

        let interval = max(0.015, current.duration / max(0.3, currentSpeed))
        let nextTimer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self, !self.frames.isEmpty else { return }
                self.currentFrameIndex = (self.currentFrameIndex + 1) % self.frames.count
                self.scheduleNextFrame()
            }
        }
        RunLoop.main.add(nextTimer, forMode: .common)
        timer = nextTimer
    }
}

private struct PetDragAndTapOverlay: NSViewRepresentable {
    let onTap: () -> Void
    let onHoverActivity: () -> Void

    func makeNSView(context: Context) -> PetDragTapCaptureNSView {
        let view = PetDragTapCaptureNSView()
        view.onTap = onTap
        view.onHoverActivity = onHoverActivity
        return view
    }

    func updateNSView(_ nsView: PetDragTapCaptureNSView, context: Context) {
        nsView.onTap = onTap
        nsView.onHoverActivity = onHoverActivity
    }
}

private final class PetDragTapCaptureNSView: NSView {
    var onTap: (() -> Void)?
    var onHoverActivity: (() -> Void)?
    private var mouseDownScreenPoint: NSPoint = .zero
    private var didStartWindowDrag = false
    private var trackingArea: NSTrackingArea?

    override var mouseDownCanMoveWindow: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverActivity?()
    }

    override func mouseMoved(with event: NSEvent) {
        onHoverActivity?()
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownScreenPoint = NSEvent.mouseLocation
        didStartWindowDrag = false
        onHoverActivity?()
    }

    override func mouseDragged(with event: NSEvent) {
        guard !didStartWindowDrag else { return }
        let cur = NSEvent.mouseLocation
        let dist = hypot(cur.x - mouseDownScreenPoint.x, cur.y - mouseDownScreenPoint.y)
        if dist > 4.0 {
            didStartWindowDrag = true
            window?.performDrag(with: event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if !didStartWindowDrag {
            onTap?()
        }
        didStartWindowDrag = false
    }

    override func rightMouseDown(with event: NSEvent) {
        super.rightMouseDown(with: event)
    }
}
