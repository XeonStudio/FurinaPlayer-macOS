import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var mainWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private let petController = FurinaPetPanelController()
    let viewModel = PlayerViewModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.appearance = NSAppearance(named: .darkAqua)

        let rootView = RootSplitView(vm: viewModel, onTogglePet: { [weak self] in
            guard let self = self else { return }
            self.petController.toggle(viewModel: self.viewModel)
        })
        let hostingController = NSHostingController(rootView: rootView)

        let isSnapshot = CommandLine.arguments.contains("--snapshot-ui")
        let initialRect = isSnapshot
            ? NSRect(x: 0, y: 0, width: 2560, height: 1440)
            : NSRect(x: 0, y: 0, width: 1280, height: 820)
        let window = UnconstrainedSnapshotWindow(
            contentRect: initialRect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.appearance = NSAppearance(named: .darkAqua)
        window.minSize = NSSize(width: 920, height: 600)
        window.title = "FurinaPlayer"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentViewController = hostingController
        window.center()
        window.makeKeyAndOrderFront(nil)
        self.mainWindow = window

        setupMenuBarTray()
        NSApp.activate(ignoringOtherApps: true)

        if let idx = CommandLine.arguments.firstIndex(of: "--snapshot-ui"),
           CommandLine.arguments.indices.contains(idx + 1) {
            let outDir = CommandLine.arguments[idx + 1]
            captureAllTabsOffscreen(to: outDir)
        }
    }

    private func captureAllTabsOffscreen(to dirPath: String) {
        let dirURL = URL(fileURLWithPath: dirPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        let tabs: [(AppTab, NowPlayingLayoutMode?, String?, String)] = [
            (.home, nil, nil, "01_home.png"),
            (.library, nil, nil, "02_songs.png"),
            (.albums, nil, nil, "03_albums.png"),
            (.artists, nil, nil, "04_artists.png"),
            (.folders, nil, nil, "05_folders.png"),
            (.streaming, nil, nil, "06_streaming.png"),
            (.dsp, nil, SoundGainSection.soundEffects.rawValue, "07a_dsp_effects.png"),
            (.dsp, nil, SoundGainSection.src.rawValue, "07b_dsp_src.png"),
            (.dsp, nil, SoundGainSection.sdm.rawValue, "07c_dsp_sdm.png"),
            (.dsp, nil, SoundGainSection.opra.rawValue, "07d_dsp_opra.png"),
            (.dsp, nil, SoundGainSection.opra.rawValue, "07d2_dsp_opra_apple.png"),
            (.dsp, nil, SoundGainSection.eq.rawValue, "07h_dsp_eq.png"),
            (.dsp, nil, SoundGainSection.room.rawValue, "07e_dsp_room.png"),
            (.dsp, nil, SoundGainSection.virtualStage.rawValue, "07f_dsp_vstage.png"),
            (.dsp, nil, SoundGainSection.spatial.rawValue, "07g_dsp_spatial.png"),
            (.editor, nil, nil, "08_audio_editor.png"),
            (.converter, nil, nil, "09_converter.png"),
            (.queue, nil, nil, "10_queue.png"),
            (.history, nil, nil, "11_history.png"),
            (.favorites, nil, nil, "12_favorites.png"),
            (.nowPlaying, .liquidGlass, nil, "13_lyrics_apple_music.png"),
            (.nowPlaying, .auditionDaw, nil, "14_lyrics_audition_daw.png"),
            (.nowPlaying, .pptSlide, nil, "15_lyrics_ppt.png"),
            (.settings, nil, nil, "16_settings.png")
        ]
        let snapshotSize = NSSize(width: 2560, height: 1440)
        func enforceSnapshotWindowSize() {
            guard let win = self.mainWindow else { return }
            win.minSize = NSSize(width: 800, height: 500)
            win.maxSize = NSSize(width: 4096, height: 4096)
            win.setContentSize(snapshotSize)
            win.setFrame(NSRect(origin: .zero, size: snapshotSize), display: true)
            win.contentView?.frame = NSRect(origin: .zero, size: snapshotSize)
        }
        enforceSnapshotWindowSize()

        func captureNext(_ i: Int) {
            guard i < tabs.count else {
                NSApp.terminate(nil)
                return
            }
            let (tab, layout, dspSec, filename) = tabs[i]
            viewModel.selectedTab = tab
            if let layout = layout {
                viewModel.nowPlayingLayout = layout
            }
            if let dspSec = dspSec {
                viewModel.selectedDspSection = dspSec
            }
            if filename == "07d2_dsp_opra_apple.png" {
                viewModel.snapshotOpraVendorId = "apple"
            } else {
                viewModel.snapshotOpraVendorId = nil
            }
            enforceSnapshotWindowSize()
            let isWebTheme = (tab == .nowPlaying && (layout == .auditionDaw || layout == .pptSlide))
            let delay: TimeInterval = isWebTheme ? 1.8 : ((filename == "07d_dsp_opra.png") ? 1.5 : 0.35)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                enforceSnapshotWindowSize()
                guard let contentView = self.mainWindow?.contentView else {
                    captureNext(i + 1)
                    return
                }
                contentView.layoutSubtreeIfNeeded()
                let bounds = contentView.bounds
                guard let srcRep = contentView.bitmapImageRepForCachingDisplay(in: bounds) else {
                    captureNext(i + 1)
                    return
                }
                contentView.cacheDisplay(in: bounds, to: srcRep)

                let saveComposedImage: (NSImage?, NSRect?) -> Void = { webSnap, webFrame in
                    let outW = 2560
                    let outH = 1440
                    if let outRep = NSBitmapImageRep(
                        bitmapDataPlanes: nil,
                        pixelsWide: outW,
                        pixelsHigh: outH,
                        bitsPerSample: 8,
                        samplesPerPixel: 4,
                        hasAlpha: true,
                        isPlanar: false,
                        colorSpaceName: .deviceRGB,
                        bytesPerRow: 0,
                        bitsPerPixel: 0
                    ) {
                        outRep.size = snapshotSize
                        NSGraphicsContext.saveGraphicsState()
                        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: outRep)
                        srcRep.draw(in: NSRect(origin: .zero, size: snapshotSize))
                        if let webSnap = webSnap, let webFrame = webFrame {
                            webSnap.draw(in: webFrame, from: .zero, operation: .sourceOver, fraction: 1.0)
                            // Preserve SwiftUI floating theme switcher badge overlaid at top-right
                            let badgeRect = NSRect(x: webFrame.maxX - 210, y: webFrame.maxY - 42, width: 204, height: 38)
                            srcRep.draw(in: badgeRect, from: badgeRect, operation: .sourceOver, fraction: 1.0, respectFlipped: false, hints: nil)
                        }
                        NSGraphicsContext.restoreGraphicsState()
                        if let png = outRep.representation(using: .png, properties: [:]) {
                            try? png.write(to: dirURL.appendingPathComponent(filename))
                        }
                    }
                    captureNext(i + 1)
                }

                if isWebTheme, let webView = self.viewModel.activeNowPlayingWebView {
                    let frameInContent = webView.convert(webView.bounds, to: contentView)
                    webView.takeSnapshot(with: nil) { image, _ in
                        saveComposedImage(image, frameInContent)
                    }
                } else {
                    saveComposedImage(nil, nil)
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            captureNext(0)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            mainWindow?.makeKeyAndOrderFront(nil)
        }
        return true
    }

    private func setupMenuBarTray() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let btn = item.button {
            btn.image = NSImage(systemSymbolName: "waveform.circle", accessibilityDescription: "FurinaPlayer")
        }
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: Loc.t("显示主窗口", "Show Main Window"), action: #selector(showMainWindow), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: Loc.t("切换桌面宠物", "Toggle Desktop Pet"), action: #selector(togglePetWindow), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: Loc.t("播放 / 暂停", "Play / Pause"), action: #selector(togglePlayPause), keyEquivalent: " "))
        menu.addItem(NSMenuItem(title: Loc.t("下一曲", "Next Track"), action: #selector(nextTrack), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: Loc.t("上一曲", "Previous Track"), action: #selector(prevTrack), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: Loc.t("退出 FurinaPlayer", "Quit FurinaPlayer"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        self.statusItem = item
    }

    @objc private func showMainWindow() {
        mainWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func togglePlayPause() {
        viewModel.togglePlayPause()
    }

    @objc private func nextTrack() {
        viewModel.playNext()
    }

    @objc private func prevTrack() {
        viewModel.playPrevious()
    }

    @objc private func togglePetWindow() {
        petController.toggle(viewModel: viewModel)
    }
}
