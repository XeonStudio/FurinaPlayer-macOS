import AppKit
import ImageIO
import SwiftUI
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var mainWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var statusHostingView: NSHostingView<MenuBarStatusWidgetView>?
    private let menuBarState = MenuBarStatusState()
    private var trayMenu: NSMenu?
    private var statusCancellables: Set<AnyCancellable> = []
    private var windowSaveWorkItem: DispatchWorkItem?
    private let petController = FurinaPetPanelController()
    private let desktopLyricsController = DesktopLyricsPanelController()
    let viewModel = PlayerViewModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let isSnapshot = CommandLine.arguments.contains("--snapshot-ui")
        if let langIdx = CommandLine.arguments.firstIndex(of: "--snapshot-lang"),
           CommandLine.arguments.indices.contains(langIdx + 1) {
            let snapshotLang = CommandLine.arguments[langIdx + 1]
            Loc.language = snapshotLang
            viewModel.settings.language = snapshotLang
            menuBarState.language = snapshotLang
            viewModel.opraCatalog.refreshLocalizedStatusText()
        }
        NSApp.setActivationPolicy(.regular)
        viewModel.applyAppearanceMode(viewModel.settings.appearanceMode, persist: false)

        let rootView = RootSplitView(vm: viewModel, onTogglePet: { [weak self] in
            guard let self = self else { return }
            self.petController.toggle(viewModel: self.viewModel)
        })
        let hostingController = NSHostingController(rootView: rootView)
        if #available(macOS 13.0, *) {
            hostingController.sizingOptions = []
        }

        let defaultRect = NSRect(x: 0, y: 0, width: 1280, height: 820)
        var initialRect = isSnapshot ? NSRect(x: 0, y: 0, width: 2560, height: 1440) : defaultRect
        var restoredValidFrame = false
        var shouldZoom = false
        if !isSnapshot, viewModel.settings.rememberWindowState, let saved = viewModel.settings.savedWindowFrame {
            let candidate = NSRect(
                x: saved.x,
                y: saved.y,
                width: max(920, saved.width),
                height: max(600, saved.height)
            )
            let onScreen = NSScreen.screens.contains { $0.visibleFrame.intersects(candidate) }
            if onScreen {
                initialRect = candidate
                restoredValidFrame = true
                shouldZoom = saved.isZoomed
            }
        }
        let window = UnconstrainedSnapshotWindow(
            contentRect: initialRect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.appearance = NSApp.appearance
        window.minSize = NSSize(width: 920, height: 600)
        window.title = "FurinaPlayer"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentViewController = hostingController
        if restoredValidFrame {
            window.setFrame(initialRect, display: true)
            if shouldZoom {
                window.zoom(nil)
            }
        } else {
            window.center()
        }
        window.makeKeyAndOrderFront(nil)
        self.mainWindow = window

        NotificationCenter.default.addObserver(
            forName: NSNotification.Name("FurinaResetWindowFrame"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self, let win = self.mainWindow else { return }
            if win.isZoomed { win.zoom(nil) }
            win.setFrame(NSRect(x: 0, y: 0, width: 1280, height: 820), display: true)
            win.center()
            self.persistCurrentWindowFrame()
        }

        setupMenuBarTray()
        if !isSnapshot {
            desktopLyricsController.attach(viewModel: viewModel)
            petController.showIfNeeded(viewModel: viewModel)
        }
        NSApp.activate(ignoringOtherApps: true)

        if let idx = CommandLine.arguments.firstIndex(of: "--snapshot-ui"),
           CommandLine.arguments.indices.contains(idx + 1) {
            let outDir = CommandLine.arguments[idx + 1]
            captureAllTabsOffscreen(to: outDir)
        }
    }

    func windowDidMove(_ notification: Notification) {
        scheduleWindowFrameSave()
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        scheduleWindowFrameSave()
    }

    func windowWillClose(_ notification: Notification) {
        persistCurrentWindowFrame()
    }

    private func scheduleWindowFrameSave() {
        guard !CommandLine.arguments.contains("--snapshot-ui"),
              viewModel.settings.rememberWindowState else { return }
        windowSaveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.persistCurrentWindowFrame()
        }
        windowSaveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: item)
    }

    private func persistCurrentWindowFrame() {
        guard !CommandLine.arguments.contains("--snapshot-ui"),
              viewModel.settings.rememberWindowState,
              let win = mainWindow else { return }
        let f = win.frame
        let rec = WindowFrameRecord(
            x: f.origin.x,
            y: f.origin.y,
            width: f.size.width,
            height: f.size.height,
            isZoomed: win.isZoomed
        )
        if viewModel.settings.savedWindowFrame != rec {
            viewModel.settings.savedWindowFrame = rec
            SettingsStore.shared.save(viewModel.settings)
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
            (.streaming, nil, "songs", "06_streaming.png"),
            (.streaming, nil, "albums", "06b_streaming_albums.png"),
            (.streaming, nil, "albumDetail", "06c_streaming_album_detail.png"),
            (.streaming, nil, "artists", "06d_streaming_artists.png"),
            (.streaming, nil, "artistDetail", "06e_streaming_artist_detail.png"),
            (.dsp, nil, SoundGainSection.soundEffects.rawValue, "07a_dsp_effects.png"),
            (.dsp, nil, SoundGainSection.src.rawValue, "07b_dsp_src.png"),
            (.dsp, nil, SoundGainSection.sdm.rawValue, "07c_dsp_sdm.png"),
            (.dsp, nil, SoundGainSection.opra.rawValue, "07d_dsp_opra.png"),
            (.dsp, nil, SoundGainSection.opra.rawValue, "07d2_dsp_opra_apple.png"),
            (.dsp, nil, SoundGainSection.eq.rawValue, "07h_dsp_eq.png"),
            (.dsp, nil, SoundGainSection.eq.rawValue, "07h2_dsp_eq_10band.png"),
            (.dsp, nil, SoundGainSection.reverb.rawValue, "07i_dsp_neoverb.png"),
            (.dsp, nil, SoundGainSection.room.rawValue, "07e_dsp_room.png"),
            (.dsp, nil, SoundGainSection.virtualStage.rawValue, "07f_dsp_vstage.png"),
            (.dsp, nil, SoundGainSection.spatial.rawValue, "07g_dsp_spatial.png"),
            (.editor, nil, "waveform", "08_audio_editor.png"),
            (.editor, nil, "insight", "08b_audio_editor_insight.png"),
            (.converter, nil, "converter", "09_converter.png"),
            (.converter, nil, "hearing", "09b_toolbox_hearing.png"),
            (.converter, nil, "workbench", "09c_toolbox_workbench.png"),
            (.queue, nil, nil, "10_queue.png"),
            (.history, nil, nil, "11_history.png"),
            (.favorites, nil, nil, "12_favorites.png"),
            (.nowPlaying, .liquidGlass, nil, "13b_lyrics_apple_music_empty.png"),
            (.nowPlaying, .liquidGlass, nil, "13_lyrics_apple_music.png"),
            (.nowPlaying, .auditionDaw, nil, "14_lyrics_audition_daw.png"),
            (.nowPlaying, .pptSlide, nil, "15_lyrics_ppt.png"),
            (.settings, nil, "appearance", "16_settings.png"),
            (.settings, nil, "audio", "16b_settings_audio.png"),
            (.settings, nil, "desktopLyrics", "16c_settings_lyrics.png"),
            (.settings, nil, "storage", "16d_settings_storage.png"),
            (.settings, nil, "desktopPet", "16e_settings_pet.png"),
            (.settings, nil, "about", "16f_settings_about.png"),
            (.settings, nil, "appearance", "16g_settings_system_light.png"),
            (.home, nil, nil, "01b_home_light.png")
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
                if tab == .settings {
                    viewModel.snapshotSettingsCategory = dspSec
                } else if tab == .converter {
                    viewModel.snapshotSettingsCategory = nil
                    NotificationCenter.default.post(name: NSNotification.Name("FurinaSnapshotToolboxSection"), object: dspSec)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        NotificationCenter.default.post(name: NSNotification.Name("FurinaSnapshotToolboxSection"), object: dspSec)
                    }
                } else if tab == .editor {
                    viewModel.snapshotSettingsCategory = nil
                    NotificationCenter.default.post(name: NSNotification.Name("FurinaSnapshotEditorSection"), object: dspSec)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        NotificationCenter.default.post(name: NSNotification.Name("FurinaSnapshotEditorSection"), object: dspSec)
                    }
                } else if tab == .streaming {
                    viewModel.snapshotSettingsCategory = nil
                    NotificationCenter.default.post(name: NSNotification.Name("FurinaSnapshotStreamingState"), object: dspSec)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        NotificationCenter.default.post(name: NSNotification.Name("FurinaSnapshotStreamingState"), object: dspSec)
                    }
                } else {
                    viewModel.snapshotSettingsCategory = nil
                    viewModel.selectedDspSection = dspSec
                }
            } else {
                viewModel.snapshotSettingsCategory = nil
            }
            let desiredAppearance: AppAppearanceMode
            if filename == "01b_home_light.png" {
                desiredAppearance = .light
            } else if filename == "16g_settings_system_light.png" {
                desiredAppearance = .auto
            } else {
                desiredAppearance = .dark
            }
            if viewModel.settings.appearanceMode != desiredAppearance {
                viewModel.applyAppearanceMode(desiredAppearance, persist: false)
            }
            if filename == "07d2_dsp_opra_apple.png" {
                viewModel.snapshotOpraVendorId = "apple"
            } else {
                viewModel.snapshotOpraVendorId = nil
            }
            if filename == "07h2_dsp_eq_10band.png" {
                viewModel.settings.dsp.eqEnabled = true
                viewModel.settings.dsp.parametricEqAdvanced = false
                viewModel.settings.dsp.eqBands = [3.5, 2.2, 0.5, -1.8, -0.5, 1.5, 3.2, 4.5, 2.8, 1.2]
                viewModel.syncDspConfigToEngine()
            } else if filename == "07h_dsp_eq.png" {
                viewModel.settings.dsp.eqEnabled = true
                viewModel.settings.dsp.parametricEqAdvanced = true
                viewModel.syncDspConfigToEngine()
            }
            if filename == "13b_lyrics_apple_music_empty.png" {
                viewModel.currentLyrics = []
                viewModel.activeLyricIndex = nil
            } else if (filename == "13_lyrics_apple_music.png" || filename == "14_lyrics_audition_daw.png" || filename == "15_lyrics_ppt.png") && viewModel.currentLyrics.isEmpty {
                viewModel.currentLyrics = [
                    LyricLineItem(timeSeconds: 0.0, text: "Once upon a time", translation: "曾几何时"),
                    LyricLineItem(timeSeconds: 3.5, text: "Morning glow, scattered light", translation: "晨曦微光，碎影斑驳"),
                    LyricLineItem(timeSeconds: 7.5, text: "Shone on you and I", translation: "照亮你与我"),
                    LyricLineItem(timeSeconds: 11.2, text: "In fading poems, frozen rhymes", translation: "在褪色诗行与凝结韵律之中"),
                    LyricLineItem(timeSeconds: 15.8, text: "Our traces on the breeze", translation: "微风掠过我们的足迹"),
                    LyricLineItem(timeSeconds: 20.1, text: "Whispers of past revelry", translation: "往昔欢歌的低语")
                ]
                viewModel.currentTime = 8.2
                viewModel.activeLyricIndex = 2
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
                            let outY = contentView.isFlipped ? (bounds.height - webFrame.maxY) : webFrame.minY
                            let outWebFrame = NSRect(x: webFrame.minX, y: outY, width: webFrame.width, height: webFrame.height)
                            webSnap.draw(in: outWebFrame, from: .zero, operation: .sourceOver, fraction: 1.0)
                            // Preserve SwiftUI floating theme switcher + utility pill overlaid at top-right
                            let pillRect = NSRect(x: max(outWebFrame.minX, outWebFrame.maxX - 445), y: outWebFrame.maxY - 40, width: min(outWebFrame.width, 435), height: 36)
                            srcRep.draw(in: pillRect, from: pillRect, operation: .sourceOver, fraction: 1.0, respectFlipped: false, hints: nil)
                        }
                        NSGraphicsContext.restoreGraphicsState()
                        if let png = outRep.representation(using: .png, properties: [:]) {
                            try? png.write(to: dirURL.appendingPathComponent(filename))
                        }
                    }
                    if filename == "16e_settings_pet.png" {
                        self.capturePetScaleComparison(to: dirURL)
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

    private func capturePetScaleComparison(to dirURL: URL) {
        let savedScale = viewModel.settings.desktopPet.petScale
        let savedBubble = viewModel.settings.desktopPet.showLyricsBubble
        viewModel.settings.desktopPet.showLyricsBubble = true
        defer {
            viewModel.settings.desktopPet.petScale = savedScale
            viewModel.settings.desktopPet.showLyricsBubble = savedBubble
        }

        let scales: [Double] = [0.10, 1.00, 1.55, 2.00]
        var rendered: [(scale: Double, size: NSSize, rep: NSBitmapImageRep)] = []
        for sc in scales {
            viewModel.settings.desktopPet.petScale = sc
            let sz = FurinaPetPanelController.panelSize(for: viewModel.settings.desktopPet)
            let host = NSHostingView(rootView: FurinaPetView(vm: viewModel).frame(width: sz.width, height: sz.height))
            host.frame = NSRect(origin: .zero, size: sz)
            host.layoutSubtreeIfNeeded()
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                rendered.append((sc, sz, rep))
            }
        }
        guard !rendered.isEmpty else { return }
        let canvasW = Int(rendered.reduce(40.0) { $0 + $1.size.width + 24.0 })
        let canvasH = Int((rendered.map(\.size.height).max() ?? 500.0) + 80.0)
        guard let outRep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: canvasW,
            pixelsHigh: canvasH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: outRep)
        NSColor(calibratedRed: 0.08, green: 0.10, blue: 0.16, alpha: 1.0).setFill()
        NSRect(x: 0, y: 0, width: canvasW, height: canvasH).fill()
        var curX: CGFloat = 20
        for item in rendered {
            let panelRect = NSRect(x: curX, y: 20, width: item.size.width, height: item.size.height)
            NSColor.white.withAlphaComponent(0.08).setStroke()
            NSBezierPath(roundedRect: panelRect, xRadius: 10, yRadius: 10).stroke()
            item.rep.draw(in: panelRect)
            let label = "\(Int((item.scale * 100).rounded()))% (\(Int(item.size.width))x\(Int(item.size.height)))"
            (label as NSString).draw(
                at: NSPoint(x: curX + 6, y: item.size.height + 28),
                withAttributes: [.foregroundColor: NSColor.white, .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .semibold)]
            )
            curX += item.size.width + 24
        }
        NSGraphicsContext.restoreGraphicsState()
        if let png = outRep.representation(using: .png, properties: [:]) {
            try? png.write(to: dirURL.appendingPathComponent("16e_pet_scale_compare.png"))
        }
        capturePetBubbleComparison(to: dirURL)
    }

    private func capturePetBubbleComparison(to dirURL: URL) {
        let savedLyrics = viewModel.currentLyrics
        let savedIdx = viewModel.activeLyricIndex
        let savedPlaying = viewModel.isPlaying
        let savedTrack = viewModel.currentTrack
        let savedScale = viewModel.settings.desktopPet.petScale
        let savedBubble = viewModel.settings.desktopPet.showLyricsBubble
        let savedBubbleSize = viewModel.settings.desktopPet.bubbleSize
        let savedPreset = viewModel.settings.desktopPet.petPreset
        defer {
            viewModel.currentLyrics = savedLyrics
            viewModel.activeLyricIndex = savedIdx
            viewModel.isPlaying = savedPlaying
            viewModel.currentTrack = savedTrack
            viewModel.settings.desktopPet.petScale = savedScale
            viewModel.settings.desktopPet.showLyricsBubble = savedBubble
            viewModel.settings.desktopPet.bubbleSize = savedBubbleSize
            viewModel.settings.desktopPet.petPreset = savedPreset
        }

        viewModel.settings.desktopPet.petScale = 1.0
        viewModel.settings.desktopPet.showLyricsBubble = true
        viewModel.settings.desktopPet.bubbleSize = 1.0
        viewModel.settings.desktopPet.petPreset = "furina_preview"
        let sz = FurinaPetPanelController.panelSize(for: viewModel.settings.desktopPet)

        // Frame 1: Standby ("芙宁娜正在休息") using live FurinaPetView
        viewModel.currentLyrics = []
        viewModel.activeLyricIndex = nil
        viewModel.currentTrack = nil
        viewModel.isPlaying = false
        let liveHost = NSHostingView(rootView: FurinaPetView(vm: viewModel).frame(width: sz.width, height: sz.height))
        liveHost.frame = NSRect(origin: .zero, size: sz)
        liveHost.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        let repStandby = liveHost.bitmapImageRepForCachingDisplay(in: liveHost.bounds)
        if let rep = repStandby { liveHost.cacheDisplay(in: liveHost.bounds, to: rep) }

        // Frame 2: Switch preset dynamically on the SAME host ("style4" -> "流萤正在休息")
        viewModel.settings.desktopPet.petPreset = "style4"
        viewModel.objectWillChange.send()
        RunLoop.main.run(until: Date().addingTimeInterval(0.45))
        liveHost.layoutSubtreeIfNeeded()
        let repSwitched = liveHost.bitmapImageRepForCachingDisplay(in: liveHost.bounds)
        if let rep = repSwitched { liveHost.cacheDisplay(in: liveHost.bounds, to: rep) }

        // Frame 3: Playing 3-line stacked bubbles ("furina_preview" groove)
        viewModel.settings.desktopPet.petPreset = "furina_preview"
        viewModel.currentLyrics = [
            LyricLineItem(timeSeconds: 0.0, text: Loc.t("甚至能看到影子的呼吸", "Even shadows seem to breathe"), translation: nil),
            LyricLineItem(timeSeconds: 3.0, text: Loc.t("那些未曾说出口的愿望，如同谜一般", "Unspoken wishes linger like a riddle"), translation: nil),
            LyricLineItem(timeSeconds: 6.0, text: Loc.t("每一步都仿佛飘摇欲坠", "Every step feels fragile on the edge"), translation: nil)
        ]
        viewModel.activeLyricIndex = 2
        viewModel.isPlaying = true
        viewModel.objectWillChange.send()
        RunLoop.main.run(until: Date().addingTimeInterval(0.45))
        liveHost.layoutSubtreeIfNeeded()
        let repPlaying = liveHost.bitmapImageRepForCachingDisplay(in: liveHost.bounds)
        if let rep = repPlaying { liveHost.cacheDisplay(in: liveHost.bounds, to: rep) }

        guard let r1 = repStandby, let r2 = repSwitched, let r3 = repPlaying else { return }
        let canvasW = Int(sz.width * 3 + 88)
        let canvasH = Int(sz.height + 64)
        guard let outRep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: canvasW,
            pixelsHigh: canvasH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: outRep)
        NSColor(calibratedRed: 0.12, green: 0.22, blue: 0.30, alpha: 1.0).setFill()
        NSRect(x: 0, y: 0, width: canvasW, height: canvasH).fill()
        let r1Rect = NSRect(x: 20, y: 20, width: sz.width, height: sz.height)
        let r2Rect = NSRect(x: 44 + sz.width, y: 20, width: sz.width, height: sz.height)
        let r3Rect = NSRect(x: 68 + sz.width * 2, y: 20, width: sz.width, height: sz.height)
        r1.draw(in: r1Rect)
        r2.draw(in: r2Rect)
        r3.draw(in: r3Rect)
        ("Standby Furina (Resting)" as NSString).draw(at: NSPoint(x: 24, y: sz.height + 28), withAttributes: [.foregroundColor: NSColor.white, .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .semibold)])
        ("Live Switch -> Style4 Resting" as NSString).draw(at: NSPoint(x: 48 + sz.width, y: sz.height + 28), withAttributes: [.foregroundColor: NSColor.white, .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .semibold)])
        ("Playing 3-Line Stack" as NSString).draw(at: NSPoint(x: 72 + sz.width * 2, y: sz.height + 28), withAttributes: [.foregroundColor: NSColor.white, .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .semibold)])
        NSGraphicsContext.restoreGraphicsState()
        if let png = outRep.representation(using: .png, properties: [:]) {
            try? png.write(to: dirURL.appendingPathComponent("16e_pet_bubble_compare.png"))
        }
        capturePetPresetsComparison(to: dirURL)
    }

    private func capturePetPresetsComparison(to dirURL: URL) {
        let presets = PetCharacterPreset.allPresets
        let cellW: CGFloat = 140
        let cellH: CGFloat = 130
        let labelW: CGFloat = 210
        let headerH: CGFloat = 44
        let canvasW = Int(labelW + cellW * 3 + 30)
        let canvasH = Int(headerH + CGFloat(presets.count) * (cellH + 14) + 20)
        guard let outRep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: canvasW,
            pixelsHigh: canvasH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: outRep)
        NSColor(calibratedRed: 0.09, green: 0.12, blue: 0.19, alpha: 1.0).setFill()
        NSRect(x: 0, y: 0, width: canvasW, height: canvasH).fill()

        let titles = ["Preset", "Idle (Standby)", "Groove (Playing)", "Click (Reaction)"]
        (titles[0] as NSString).draw(at: NSPoint(x: 16, y: CGFloat(canvasH) - 30), withAttributes: [.foregroundColor: NSColor.lightGray, .font: NSFont.boldSystemFont(ofSize: 13)])
        for c in 0..<3 {
            (titles[c + 1] as NSString).draw(at: NSPoint(x: labelW + CGFloat(c) * cellW + 18, y: CGFloat(canvasH) - 30), withAttributes: [.foregroundColor: NSColor.cyan, .font: NSFont.boldSystemFont(ofSize: 13)])
        }

        for (r, preset) in presets.enumerated() {
            let yBase = CGFloat(canvasH) - headerH - CGFloat(r + 1) * (cellH + 14)
            (preset.displayTitle as NSString).draw(at: NSPoint(x: 16, y: yBase + cellH * 0.56), withAttributes: [.foregroundColor: NSColor.white, .font: NSFont.boldSystemFont(ofSize: 13)])
            (preset.displaySubtitle as NSString).draw(at: NSPoint(x: 16, y: yBase + cellH * 0.36), withAttributes: [.foregroundColor: NSColor.lightGray, .font: NSFont.systemFont(ofSize: 11)])

            let resources = [preset.idleResource, preset.grooveResource, preset.clickResource]
            for (c, resName) in resources.enumerated() {
                let rect = NSRect(x: labelW + CGFloat(c) * cellW + 8, y: yBase + 6, width: cellW - 16, height: cellH - 12)
                NSColor.white.withAlphaComponent(0.05).setFill()
                NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10).fill()
                if let url = PetResourceLoader.url(for: resName, ext: "gif"),
                   let src = CGImageSourceCreateWithURL(url as CFURL, nil) {
                    let count = CGImageSourceGetCount(src)
                    // Pick representative frame for each state (idle=0, groove=mid, click=active reaction frame)
                    let idx = c == 0 ? 0 : (c == 1 ? min(max(0, count / 4), max(0, count - 1)) : min(max(0, count / 3), max(0, count - 1)))
                    if let cg = CGImageSourceCreateImageAtIndex(src, idx, nil) {
                        let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                        let scale = min((rect.width - 14) / max(1, img.size.width), (rect.height - 14) / max(1, img.size.height))
                        let dw = img.size.width * scale
                        let dh = img.size.height * scale
                        img.draw(in: NSRect(x: rect.midX - dw * 0.5, y: rect.midY - dh * 0.5, width: dw, height: dh))
                    }
                }
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        if let png = outRep.representation(using: .png, properties: [:]) {
            try? png.write(to: dirURL.appendingPathComponent("16e_pet_presets_compare.png"))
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

    private func buildTrayMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: Loc.t("显示主窗口", "Show Main Window"), action: #selector(showMainWindow), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: Loc.t("切换桌面歌词", "Toggle Desktop Lyrics"), action: #selector(toggleDesktopLyrics), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: Loc.t("解锁 / 锁定桌面歌词", "Lock / Unlock Desktop Lyrics"), action: #selector(toggleDesktopLyricsLock), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: Loc.t("切换桌面宠物", "Toggle Desktop Pet"), action: #selector(togglePetWindow), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: Loc.t("播放 / 暂停", "Play / Pause"), action: #selector(togglePlayPause), keyEquivalent: " "))
        menu.addItem(NSMenuItem(title: Loc.t("上一曲", "Previous Track"), action: #selector(prevTrack), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: Loc.t("下一曲", "Next Track"), action: #selector(nextTrack), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: Loc.t("退出 FurinaPlayer", "Quit FurinaPlayer"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    private func setupMenuBarTray() {
        self.trayMenu = buildTrayMenu()

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let widget = MenuBarStatusWidgetView(
            state: menuBarState,
            onPrev: { [weak self] in self?.viewModel.playPrevious() },
            onTogglePlay: { [weak self] in self?.viewModel.togglePlayPause() },
            onNext: { [weak self] in self?.viewModel.playNext() },
            onOpenMenu: { [weak self] in
                guard let self = self, let btn = self.statusItem?.button else { return }
                let menu = self.buildTrayMenu()
                self.trayMenu = menu
                menu.popUp(positioning: nil, at: NSPoint(x: 4, y: btn.bounds.height + 4), in: btn)
            }
        )
        let hosting = NSHostingView(rootView: widget)
        if #available(macOS 13.0, *) {
            hosting.sizingOptions = []
        }
        let barHeight = NSStatusBar.system.thickness
        let initWidth: CGFloat = 190
        hosting.frame = NSRect(x: 0, y: 0, width: initWidth, height: barHeight)

        if let btn = item.button {
            btn.title = ""
            btn.image = nil
            btn.frame = hosting.bounds
            btn.addSubview(hosting)
            item.length = initWidth
        }

        self.statusHostingView = hosting
        self.statusItem = item

        // Resize menu bar item width cleanly as track title, lyrics, or play state updates without invoking SwiftUI layout recursion
        Publishers.CombineLatest4(
            viewModel.$currentTrack,
            viewModel.$activeLyricIndex,
            viewModel.$isPlaying,
            viewModel.$currentLyrics
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _, _, _, _ in
            self?.syncMenuBarStateAndLayout()
        }
        .store(in: &statusCancellables)

        viewModel.$settings
            .map(\.language)
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] lang in
                self?.menuBarState.language = lang
                self?.viewModel.opraCatalog.refreshLocalizedStatusText()
            }
            .store(in: &statusCancellables)
    }

    private func syncMenuBarStateAndLayout() {
        let nextPlaying = viewModel.isPlaying
        let nextLabel: String
        if let track = viewModel.currentTrack {
            if nextPlaying,
               let idx = viewModel.activeLyricIndex,
               viewModel.currentLyrics.indices.contains(idx) {
                let line = viewModel.currentLyrics[idx].text.trimmingCharacters(in: .whitespacesAndNewlines)
                nextLabel = line.isEmpty ? track.title : line
            } else {
                nextLabel = track.title
            }
        } else {
            nextLabel = "FurinaPlayer"
        }

        let labelChanged = (menuBarState.label != nextLabel)
        if labelChanged {
            menuBarState.label = nextLabel
        }
        if menuBarState.isPlaying != nextPlaying {
            menuBarState.isPlaying = nextPlaying
        }

        guard labelChanged, let item = statusItem, let btn = item.button, let hosting = statusHostingView else { return }
        let maxTextViewport: CGFloat = 280
        let textWidth = MenuBarMarqueeText.measureWidth(nextLabel)
        let displayTextWidth = min(max(44, textWidth + 2), maxTextViewport)
        let targetWidth = max(160, displayTextWidth + 116)
        guard abs(item.length - targetWidth) > 1.0 else { return }
        DispatchQueue.main.async {
            let barHeight = NSStatusBar.system.thickness
            hosting.frame = NSRect(x: 0, y: 0, width: targetWidth, height: barHeight)
            btn.frame = hosting.bounds
            item.length = targetWidth
        }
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

    @objc private func toggleDesktopLyrics() {
        viewModel.toggleDesktopLyrics()
    }

    @objc private func toggleDesktopLyricsLock() {
        viewModel.toggleDesktopLyricsLock()
    }
}

final class MenuBarStatusState: ObservableObject {
    @Published var label: String = "FurinaPlayer"
    @Published var isPlaying: Bool = false
    @Published var language: String = Loc.language
}

struct MenuBarStatusWidgetView: View {
    @ObservedObject var state: MenuBarStatusState
    let onPrev: () -> Void
    let onTogglePlay: () -> Void
    let onNext: () -> Void
    let onOpenMenu: () -> Void

    var body: some View {
        let _ = state.language
        HStack(spacing: 6) {
            Button(action: onOpenMenu) {
                HStack(spacing: 5) {
                    Image(systemName: state.isPlaying ? "waveform" : "waveform.circle")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(.primary)
                    MenuBarMarqueeText(text: state.label, maxViewportWidth: 280)
                        .id(state.label)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 5) {
                Button(action: onPrev) {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(.primary)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Loc.t("上一曲", "Previous Track"))

                Button(action: onTogglePlay) {
                    Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.primary)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Loc.t("播放 / 暂停", "Play / Pause"))

                Button(action: onNext) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(.primary)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Loc.t("下一曲", "Next Track"))

                Button(action: onOpenMenu) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundColor(.secondary)
                        .frame(width: 14, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Loc.t("菜单", "Menu"))
            }
        }
        .padding(.horizontal, 6)
        .frame(height: NSStatusBar.system.thickness)
    }
}

private struct MenuBarMarqueeText: View {
    let text: String
    let maxViewportWidth: CGFloat

    private static let measureFont = NSFont.systemFont(ofSize: 11.5, weight: .medium)

    static func measureWidth(_ text: String) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: measureFont]).width)
    }

    @State private var anchorDate = Date()

    var body: some View {
        let measured = Self.measureWidth(text)
        if measured <= maxViewportWidth {
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(.primary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(width: max(44, measured + 2), alignment: .leading)
        } else {
            let gap: CGFloat = 36
            let cycleDistance = measured + gap
            let speed: Double = 28.0
            let pauseSec: Double = 1.4
            let travelSec = Double(cycleDistance) / speed

            Color.clear
                .frame(width: maxViewportWidth, height: 18)
                .overlay(alignment: .leading) {
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                        let elapsed = max(0.0, context.date.timeIntervalSince(anchorDate) - pauseSec)
                        let loopTime = pauseSec + travelSec
                        let phase = elapsed.truncatingRemainder(dividingBy: loopTime)
                        let activeSec = min(phase, travelSec)
                        let offset = -CGFloat(activeSec * speed)

                        HStack(spacing: gap) {
                            Text(text)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundColor(.primary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                            Text(text)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundColor(.primary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .offset(x: offset)
                    }
                }
                .clipped()
                .mask(
                    HStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 8)
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 10)
                    }
                )
                .onAppear { anchorDate = Date() }
        }
    }
}
