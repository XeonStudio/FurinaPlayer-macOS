import AppKit
import SwiftUI

enum LiquidGlassSupport {
    /// Detects at runtime whether the host macOS supports NSVisualEffectView (macOS 10.10+, always true on Monterey 12+).
    static var isSupported: Bool {
        if NSClassFromString("NSVisualEffectView") == nil {
            return false
        }
        return !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }

    static var osVersionString: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }
}

struct LiquidGlassBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .underWindowBackground
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var isEnabled: Bool = true
    var isLight: Bool = false
    var fallbackColor: NSColor = NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.12, alpha: 0.96)

    func makeNSView(context: Context) -> NSView {
        if isEnabled && LiquidGlassSupport.isSupported {
            let v = NSVisualEffectView()
            v.material = material
            v.blendingMode = blendingMode
            v.state = .active
            v.appearance = NSAppearance(named: isLight ? .aqua : .darkAqua)
            v.wantsLayer = true
            return v
        } else {
            let v = NSView()
            v.wantsLayer = true
            v.layer?.backgroundColor = fallbackColor.cgColor
            return v
        }
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let effectView = nsView as? NSVisualEffectView {
            if effectView.material != material {
                effectView.material = material
            }
            if effectView.blendingMode != blendingMode {
                effectView.blendingMode = blendingMode
            }
            let targetState: NSVisualEffectView.State = (isEnabled && LiquidGlassSupport.isSupported) ? .active : .inactive
            if effectView.state != targetState {
                effectView.state = targetState
            }
            let targetAppearanceName: NSAppearance.Name = isLight ? .aqua : .darkAqua
            if effectView.appearance?.name != targetAppearanceName {
                effectView.appearance = NSAppearance(named: targetAppearanceName)
            }
        } else {
            nsView.layer?.backgroundColor = fallbackColor.cgColor
        }
    }
}

struct TransparentScrollModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 13.0, *) {
            content.scrollContentBackground(.hidden)
        } else {
            content
        }
    }
}

extension View {
    func transparentScrollBackground() -> some View {
        modifier(TransparentScrollModifier())
    }
}
