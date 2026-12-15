import SwiftUI
import AVFoundation
import AppKit
import UniformTypeIdentifiers

struct ConverterView: View {
    @ObservedObject var vm: PlayerViewModel
    @StateObject private var converter = FormatConverterService()

    @State private var selectedSection = 0 // 0 = Converter, 1 = Pure-Tone Audiometry, 2 = ECHO Tag Workbench
    @AppStorage("converter_target_format") private var targetFormatRaw: String = ConversionTargetFormat.auto.rawValue
    @AppStorage("converter_auto_enrich") private var autoEnrichTags: Bool = true
    @AppStorage("converter_output_dir") private var outputDirectory: String = ""
    @State private var isDropTargeted: Bool = false

    private var selectedTargetFormat: Binding<ConversionTargetFormat> {
        Binding(
            get: { ConversionTargetFormat(rawValue: targetFormatRaw) ?? .auto },
            set: { targetFormatRaw = $0.rawValue }
        )
    }

    private var cardBackground: Color {
        vm.isLightAppearance
            ? Color.white.opacity(0.68)
            : Color(red: 0.07, green: 0.10, blue: 0.18).opacity(0.62)
    }

    private var cardBorder: Color {
        vm.isLightAppearance
            ? Color.black.opacity(0.10)
            : Color.white.opacity(0.14)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Loc.t("工具箱", "Toolbox"))
                        .font(.system(size: 20, weight: .bold))
                    Text(Loc.t("格式转换 · 纯音测听 · 元数据工作台", "Format Converter · Pure-Tone Audiometry · Metadata Workbench"))
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }

                Spacer()

                Picker("", selection: $selectedSection) {
                    Text(Loc.t("格式转换", "Format Converter")).tag(0)
                    Text(Loc.t("9 频点纯音测听", "Pure-Tone Audiometry")).tag(1)
                    Text(Loc.t("工作台 (批量整理)", "Tag Workbench")).tag(2)
                }
                .pickerStyle(.segmented)
                .frame(width: 420)
            }

            if selectedSection == 0 {
                converterSection
            } else if selectedSection == 1 {
                PureToneAudiometryView(vm: vm)
            } else {
                TagWorkbenchView(vm: vm, service: vm.workbenchService)
            }
        }
        .padding(24)
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("FurinaSnapshotToolboxSection"))) { note in
            if let key = note.object as? String {
                switch key {
                case "hearing": selectedSection = 1
                case "workbench": selectedSection = 2
                default: selectedSection = 0
                }
            }
        }
    }

    // MARK: - Main Format Converter Section

    private var converterSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerCard
            optionsCard
            if converter.isConverting || (!converter.items.isEmpty && converter.completedCount > 0) {
                overallProgressCard
            }
            taskQueueCard
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Header Card

    private var headerCard: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.14, green: 0.56, blue: 0.98),
                                Color(red: 0.05, green: 0.72, blue: 0.92)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 46, height: 46)
                    .shadow(color: Color(red: 0.08, green: 0.62, blue: 0.96).opacity(0.35), radius: 8, y: 3)

                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.white)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(Loc.t("音频格式转换与标签补全", "Audio Format Converter & Tag Enrichment"))
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.primary)

                Text(Loc.t(
                    "支持网易云 (.ncm)、QQ 音乐 (.mgg / .mflac)、酷狗 (.kgm / .vpr)、酷我 (.kwm) 解密转换为通用 MP3 / FLAC，并自动检查补齐元数据、内嵌歌词与专辑封面。",
                    "Decrypt NetEase (.ncm), QQ Music (.mgg/.mflac), KuGou (.kgm/.vpr), and KuWo (.kwm) into MP3 / FLAC, and automatically enrich metadata, lyrics, and cover art."
                ))
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)

            HStack(spacing: 8) {
                actionButton(
                    title: Loc.t("添加文件", "Add Files"),
                    systemImage: "doc.badge.plus",
                    tint: Color(red: 0.22, green: 0.68, blue: 0.98)
                ) {
                    pickFiles()
                }
                .disabled(converter.isConverting)

                actionButton(
                    title: Loc.t("添加文件夹", "Add Folder"),
                    systemImage: "folder.badge.plus",
                    tint: Color(red: 0.96, green: 0.72, blue: 0.24)
                ) {
                    pickInputFolder()
                }
                .disabled(converter.isConverting)

                if converter.isConverting {
                    Button {
                        converter.cancelConversion()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 11, weight: .bold))
                            Text(Loc.t("停止转换", "Stop"))
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(red: 0.88, green: 0.28, blue: 0.28))
                        )
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        converter.startConversion(
                            targetFormat: selectedTargetFormat.wrappedValue,
                            outputDirectory: outputDirectory,
                            autoEnrichTags: autoEnrichTags,
                            vm: vm
                        )
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 11, weight: .bold))
                            Text(Loc.t("开始转换", "Start"))
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 15)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(
                                    converter.items.isEmpty
                                        ? Color(red: 0.14, green: 0.56, blue: 0.98).opacity(0.45)
                                        : Color(red: 0.14, green: 0.56, blue: 0.98)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(converter.items.isEmpty)
                }

                actionButton(
                    title: Loc.t("清空列表", "Clear"),
                    systemImage: "trash",
                    tint: Color(red: 0.95, green: 0.42, blue: 0.36)
                ) {
                    converter.clearList()
                }
                .disabled(converter.isConverting || converter.items.isEmpty)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 15)
        .background(cardBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(cardBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func actionButton(
        title: String,
        systemImage: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(tint)
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(.primary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(vm.isLightAppearance ? Color.black.opacity(0.05) : Color.white.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(vm.isLightAppearance ? Color.black.opacity(0.08) : Color.white.opacity(0.12), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Options Card

    private var optionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Text(Loc.t("目标格式", "Target Format"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.secondary)
                    .frame(width: 96, alignment: .leading)

                Picker("", selection: selectedTargetFormat) {
                    ForEach(ConversionTargetFormat.allCases) { fmt in
                        Text(fmt.displayName).tag(fmt)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 210, alignment: .leading)
                .disabled(converter.isConverting)

                Toggle(isOn: $autoEnrichTags) {
                    Text(Loc.t("自动检查并补齐音乐元数据、内嵌歌词与专辑封面", "Auto-check & enrich metadata, embedded lyrics, and album cover"))
                        .font(.system(size: 13))
                        .foregroundColor(.primary)
                }
                .toggleStyle(.checkbox)
                .disabled(converter.isConverting)
                .padding(.leading, 8)

                Spacer()
            }

            HStack(spacing: 14) {
                Text(Loc.t("保存路径", "Output Path"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.secondary)
                    .frame(width: 96, alignment: .leading)

                TextField(
                    Loc.t("与源文件同目录（可在右侧自定义路径）", "Same folder as source file (or browse custom folder)"),
                    text: $outputDirectory
                )
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(vm.isLightAppearance ? Color.black.opacity(0.05) : Color.white.opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(vm.isLightAppearance ? Color.black.opacity(0.08) : Color.white.opacity(0.10), lineWidth: 1)
                )
                .disabled(converter.isConverting)

                secondaryButton(Loc.t("浏览文件夹...", "Browse...")) {
                    pickOutputFolder()
                }
                .disabled(converter.isConverting)

                secondaryButton(Loc.t("打开输出目录", "Open Output")) {
                    openOutputDirectory()
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(cardBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(cardBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func secondaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(vm.isLightAppearance ? Color.black.opacity(0.05) : Color.white.opacity(0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(vm.isLightAppearance ? Color.black.opacity(0.08) : Color.white.opacity(0.12), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Overall Progress Strip

    private var overallProgressCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(converter.overallStatusText.isEmpty ? Loc.t("转换队列进度", "Queue Progress") : converter.overallStatusText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.primary)
                Spacer()
                Text("\(Int(converter.overallProgress.rounded()))%")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundColor(Color(red: 0.14, green: 0.72, blue: 0.98))
            }
            ProgressView(value: converter.overallProgress, total: 100)
                .progressViewStyle(.linear)
                .tint(Color(red: 0.14, green: 0.65, blue: 0.98))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(cardBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(cardBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Task List / Dropzone Card

    private var taskQueueCard: some View {
        ZStack {
            if converter.items.isEmpty {
                emptyDropzoneView
            } else {
                VStack(spacing: 0) {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(converter.items) { item in
                                ConverterTaskRowView(
                                    item: item,
                                    isLight: vm.isLightAppearance,
                                    onReveal: { revealInFinder(item.outputURL) },
                                    onRemove: { converter.removeItem(item.id) }
                                )
                            }
                        }
                        .padding(14)
                    }

                    Divider()
                        .opacity(0.25)

                    HStack {
                        Image(systemName: "arrow.down.doc")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                        Text(Loc.t(
                            "支持继续拖拽文件或文件夹到此区域 · 共 \(converter.items.count) 首，已完成 \(converter.completedCount) 首",
                            "Drop more files or folders here · \(converter.items.count) total, \(converter.completedCount) completed"
                        ))
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(cardBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                    isDropTargeted ? Color(red: 0.14, green: 0.68, blue: 0.98) : cardBorder,
                    lineWidth: isDropTargeted ? 2 : 1
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleDrop)
    }

    private var emptyDropzoneView: some View {
        VStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.14, green: 0.56, blue: 0.98),
                                Color(red: 0.05, green: 0.72, blue: 0.92)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 40, height: 40)

                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.white)
            }

            Text(Loc.t(
                "拖拽 .ncm / .mgg / .kgm / .kwm 文件或文件夹到此处，或点击上方按钮添加",
                "Drag & drop .ncm / .mgg / .kgm / .kwm files or folders here, or use the buttons above"
            ))
            .font(.system(size: 13))
            .foregroundColor(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 26)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(vm.isLightAppearance ? Color.black.opacity(0.025) : Color.white.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isDropTargeted
                        ? Color(red: 0.14, green: 0.68, blue: 0.98)
                        : (vm.isLightAppearance ? Color.black.opacity(0.14) : Color.white.opacity(0.16)),
                    style: StrokeStyle(lineWidth: 1.2, dash: [6, 5])
                )
        )
        .padding(24)
    }

    // MARK: - Actions & File Panels

    private func pickFiles() {
        let panel = NSOpenPanel()
        panel.title = Loc.t("选择要解密或转换的音频文件", "Select Audio Files")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            converter.addFiles(panel.urls)
        }
    }

    private func pickInputFolder() {
        let panel = NSOpenPanel()
        panel.title = Loc.t("选择要批量扫描的文件夹", "Select Input Folder")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            for folder in panel.urls {
                converter.addFolder(folder)
            }
        }
    }

    private func pickOutputFolder() {
        let panel = NSOpenPanel()
        panel.title = Loc.t("选择自定义输出目录", "Select Output Folder")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            outputDirectory = url.path
        }
    }

    private func openOutputDirectory() {
        let trimmed = outputDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetDir: URL?
        if !trimmed.isEmpty, FileManager.default.fileExists(atPath: trimmed) {
            targetDir = URL(fileURLWithPath: trimmed, isDirectory: true)
        } else if let completedOut = converter.items.first(where: { $0.outputURL != nil })?.outputURL {
            targetDir = completedOut.deletingLastPathComponent()
        } else if let firstSrc = converter.items.first?.sourceURL {
            targetDir = firstSrc.deletingLastPathComponent()
        } else {
            targetDir = nil
        }

        if let dir = targetDir {
            NSWorkspace.shared.open(dir)
        }
    }

    private func revealInFinder(_ url: URL?) {
        guard let url else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let urlProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !urlProviders.isEmpty else { return false }

        let group = DispatchGroup()
        var droppedURLs: [URL] = []
        let lock = NSLock()

        for provider in urlProviders {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                if let data = item as? Data,
                   let url = URL(dataRepresentation: data, relativeTo: nil) {
                    lock.lock()
                    droppedURLs.append(url)
                    lock.unlock()
                } else if let url = item as? URL {
                    lock.lock()
                    droppedURLs.append(url)
                    lock.unlock()
                } else if let pathStr = item as? String,
                          let url = URL(string: pathStr) {
                    lock.lock()
                    droppedURLs.append(url)
                    lock.unlock()
                }
            }
        }

        group.notify(queue: .main) {
            if !droppedURLs.isEmpty {
                converter.addURLs(droppedURLs)
            }
        }
        return true
    }
}

// MARK: - Task Row Component

private struct ConverterTaskRowView: View {
    let item: ConversionTaskItem
    let isLight: Bool
    let onReveal: () -> Void
    let onRemove: () -> Void

    private var formatBadgeColor: Color {
        let ext = item.sourceFormatLabel.uppercased()
        if ext == "NCM" {
            return Color(red: 0.90, green: 0.24, blue: 0.34)
        }
        if ext.hasPrefix("QMC") || ext.hasPrefix("MGG") || ext.hasPrefix("MFLAC") || ext == "TKM" || ext.hasPrefix("BKC") {
            return Color(red: 0.12, green: 0.72, blue: 0.45)
        }
        if ext.hasPrefix("KGM") || ext == "VPR" {
            return Color(red: 0.16, green: 0.52, blue: 0.96)
        }
        if ext == "KWM" {
            return Color(red: 0.92, green: 0.56, blue: 0.14)
        }
        return Color(red: 0.38, green: 0.46, blue: 0.62)
    }

    private var statusColor: Color {
        switch item.status {
        case .pending: return .secondary
        case .processing: return Color(red: 0.14, green: 0.70, blue: 0.98)
        case .completed: return Color(red: 0.22, green: 0.80, blue: 0.50)
        case .failed: return Color(red: 0.95, green: 0.36, blue: 0.36)
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            // Left container format badge
            Text(item.sourceFormatLabel)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .frame(minWidth: 54)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(formatBadgeColor)
                )

            // Center metadata + status + progress
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(item.fileName)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Text(item.fileSizeText)
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)

                    if !item.targetFormatLabel.isEmpty {
                        Text("-> \(item.targetFormatLabel)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(Color(red: 0.06, green: 0.65, blue: 0.92))
                    }
                }

                HStack(spacing: 8) {
                    Text(item.statusText)
                        .font(.system(size: 11.5))
                        .foregroundColor(statusColor)
                        .lineLimit(1)

                    if item.status == .completed && item.enrichmentEvaluated {
                        HStack(spacing: 5) {
                            enrichmentChip(
                                ok: item.hasMetadata,
                                title: item.metadataCompleted
                                    ? Loc.t("元数据(已补齐)", "Metadata (Enriched)")
                                    : (item.hasMetadata ? Loc.t("元数据 OK", "Metadata OK") : Loc.t("元数据缺失", "No Metadata"))
                            )
                            enrichmentChip(
                                ok: item.hasLyrics,
                                title: item.lyricsCompleted
                                    ? Loc.t("歌词(已补齐)", "Lyrics (Enriched)")
                                    : (item.hasLyrics ? Loc.t("内嵌歌词 OK", "Lyrics OK") : Loc.t("无内嵌歌词", "No Lyrics"))
                            )
                            enrichmentChip(
                                ok: item.hasCover,
                                title: item.coverCompleted
                                    ? Loc.t("封面(已补齐)", "Cover (Enriched)")
                                    : (item.hasCover ? Loc.t("封面 OK", "Cover OK") : Loc.t("无封面", "No Cover"))
                            )
                        }
                    }
                }

                ProgressView(value: item.progress, total: 100)
                    .progressViewStyle(.linear)
                    .tint(item.status == .failed ? Color.red : Color(red: 0.14, green: 0.65, blue: 0.98))
            }

            Spacer(minLength: 8)

            // Right actions
            HStack(spacing: 6) {
                if item.outputURL != nil {
                    Button(action: onReveal) {
                        Text(Loc.t("在访达中显示", "Show in Finder"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(.primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isLight ? Color.black.opacity(0.06) : Color.white.opacity(0.09))
                            )
                    }
                    .buttonStyle(.plain)
                }

                Button(action: onRemove) {
                    Text(Loc.t("移除", "Remove"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isLight ? Color.black.opacity(0.04) : Color.white.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)
                .disabled(item.status == .processing)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isLight ? Color.black.opacity(0.03) : Color.white.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(isLight ? Color.black.opacity(0.08) : Color.white.opacity(0.10), lineWidth: 1)
        )
    }

    private func enrichmentChip(ok: Bool, title: String) -> some View {
        Text(title)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundColor(ok ? Color(red: 0.22, green: 0.80, blue: 0.50) : Color(red: 0.94, green: 0.65, blue: 0.22))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(ok ? Color.green.opacity(0.12) : Color.orange.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(ok ? Color.green.opacity(0.32) : Color.orange.opacity(0.32), lineWidth: 1)
            )
    }
}
