import AppKit
import SwiftUI

struct FurinaPetView: View {
    @ObservedObject var vm: PlayerViewModel

    private var activeLyricText: String {
        if let idx = vm.activeLyricIndex, vm.currentLyrics.indices.contains(idx) {
            return vm.currentLyrics[idx].text
        }
        return vm.currentTrack?.artist ?? Loc.t("桌面浮窗已就绪", "Desktop Pet Ready")
    }

    var body: some View {
        HStack(spacing: 12) {
            PetAvatarImageView(isPlaying: vm.isPlaying)
                .frame(width: 50, height: 50)

            VStack(alignment: .leading, spacing: 3) {
                Text(vm.currentTrack?.title ?? "Furina")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text(activeLyricText)
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.82))
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button {
                vm.togglePlayPause()
            } label: {
                Image(systemName: vm.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 14))
                    .foregroundColor(.white)
                    .frame(width: 28, height: 28)
                    .background(Color.white.opacity(0.14))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(width: 280, height: 70)
        .background(
            LiquidGlassBackground(
                material: .hudWindow,
                blendingMode: .behindWindow,
                isEnabled: vm.settings.preferLiquidGlass
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.white.opacity(0.22), lineWidth: 1)
        )
    }
}

final class FurinaPetPanelController {
    private var panel: NSPanel?

    func toggle(viewModel: PlayerViewModel) {
        if let p = panel, p.isVisible {
            p.orderOut(nil)
            viewModel.petWindowVisible = false
            return
        }

        if panel == nil {
            let p = NSPanel(
                contentRect: NSRect(x: 80, y: 120, width: 280, height: 70),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.level = .floating
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.isMovableByWindowBackground = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.contentViewController = NSHostingController(rootView: FurinaPetView(vm: viewModel))
            self.panel = p
        }

        panel?.orderFront(nil)
        viewModel.petWindowVisible = true
    }
}

struct PetAvatarImageView: NSViewRepresentable {
    let isPlaying: Bool

    func makeNSView(context: Context) -> NSImageView {
        let iv = NSImageView()
        iv.imageScaling = .scaleProportionallyUpOrDown
        iv.animates = true
        updateImage(iv)
        return iv
    }

    func updateNSView(_ nsView: NSImageView, context: Context) {
        updateImage(nsView)
    }

    private func updateImage(_ iv: NSImageView) {
        let name = isPlaying ? "furina_pet_groove" : "furina_pet_idle"
        if let url = Bundle.main.url(forResource: name, withExtension: "gif", subdirectory: "Pet"),
           let img = NSImage(contentsOf: url) {
            iv.image = img
        } else {
            iv.image = NSImage(systemSymbolName: isPlaying ? "waveform.circle.fill" : "sparkles", accessibilityDescription: "Furina")
        }
    }
}
