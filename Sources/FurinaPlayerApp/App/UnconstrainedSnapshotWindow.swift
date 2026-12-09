import AppKit

/// Allows `--snapshot-ui` verification to render at exact high-resolution dimensions (e.g. 2560x1440)
/// without AppKit clamping the offscreen frame to a smaller connected monitor.
final class UnconstrainedSnapshotWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        if CommandLine.arguments.contains("--snapshot-ui") {
            return frameRect
        }
        return super.constrainFrameRect(frameRect, to: screen)
    }
}
