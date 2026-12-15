import SwiftUI
import AppKit
import AVFoundation

extension Color {
    /// Initializes a SwiftUI Color from `#RRGGBB` or `#RRGGBBAA` hex string.
    init(hex: String, fallback: Color = .white) {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        var rgba: UInt64 = 0
        guard Scanner(string: cleaned).scanHexInt64(&rgba) else {
            self = fallback
            return
        }
        switch cleaned.count {
        case 6:
            let r = Double((rgba >> 16) & 0xFF) / 255.0
            let g = Double((rgba >> 8) & 0xFF) / 255.0
            let b = Double(rgba & 0xFF) / 255.0
            self = Color(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
        case 8:
            let r = Double((rgba >> 24) & 0xFF) / 255.0
            let g = Double((rgba >> 16) & 0xFF) / 255.0
            let b = Double((rgba >> 8) & 0xFF) / 255.0
            let a = Double(rgba & 0xFF) / 255.0
            self = Color(.sRGB, red: r, green: g, blue: b, opacity: a)
        default:
            self = fallback
        }
    }

    func toHexString() -> String? {
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? NSColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.getRed(&r, green: &g, blue: &b, alpha: &a)
        let ri = Int(round(min(max(r, 0), 1) * 255))
        let gi = Int(round(min(max(g, 0), 1) * 255))
        let bi = Int(round(min(max(b, 0), 1) * 255))
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }
}

enum AppFontHelper {
    static func font(family: String, size: CGFloat, bold: Bool = false) -> Font {
        let weight: Font.Weight = bold ? .bold : .regular
        let trimmed = family.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "System" {
            return .system(size: size, weight: weight)
        }
        if trimmed == "Rounded" {
            return .system(size: size, weight: weight, design: .rounded)
        }
        if trimmed == "Serif" {
            return .system(size: size, weight: weight, design: .serif)
        }
        if trimmed == "Monospaced" {
            return .system(size: size, weight: weight, design: .monospaced)
        }
        return .custom(trimmed, size: size).weight(weight)
    }

    static func curatedFamilies() -> [String] {
        let defaults = ["", "Rounded", "PingFang SC", "Hiragino Sans", "Serif", "Monospaced", "Helvetica Neue", "Avenir Next"]
        let system = NSFontManager.shared.availableFontFamilies.sorted()
        return defaults + system.filter { !defaults.contains($0) }
    }
}

/// Seamless muted looping AVPlayerLayer view for custom dynamic video wallpapers.
struct LoopingVideoWallpaperView: NSViewRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = VideoContainerNSView()
        context.coordinator.configure(url: url, on: view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let container = nsView as? VideoContainerNSView {
            context.coordinator.configure(url: url, on: container)
        }
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.teardown()
    }

    final class VideoContainerNSView: NSView {
        let playerLayer = AVPlayerLayer()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            playerLayer.videoGravity = .resizeAspectFill
            layer?.addSublayer(playerLayer)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            playerLayer.frame = bounds
            CATransaction.commit()
        }
    }

    final class Coordinator {
        private var currentURL: URL?
        private var looper: AVPlayerLooper?
        private var queuePlayer: AVQueuePlayer?

        func configure(url: URL, on view: VideoContainerNSView) {
            if currentURL == url, queuePlayer != nil { return }
            teardown()
            currentURL = url
            let item = AVPlayerItem(url: url)
            let player = AVQueuePlayer(playerItem: item)
            player.isMuted = true
            player.actionAtItemEnd = .none
            let looper = AVPlayerLooper(player: player, templateItem: item)
            view.playerLayer.player = player
            player.play()
            self.queuePlayer = player
            self.looper = looper
        }

        func teardown() {
            queuePlayer?.pause()
            looper?.disableLooping()
            looper = nil
            queuePlayer = nil
            currentURL = nil
        }
    }
}
