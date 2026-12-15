import Foundation
import AVFoundation
import SwiftUI
import FurinaCoreDSP
import FurinaAudioBridge

// MARK: - Conversion Target & Task Models

enum ConversionTargetFormat: String, CaseIterable, Identifiable {
    case auto
    case mp3
    case flac
    case wav
    case dsf
    case dop

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return Loc.t("自动匹配 (.mp3 / .flac)", "Auto Match (.mp3 / .flac)")
        case .mp3: return "MP3 (.mp3)"
        case .flac: return "FLAC (.flac)"
        case .wav: return "WAV (.wav)"
        case .dsf: return "DSF (SDM 1-bit)"
        case .dop: return "DoP WAV (24-bit)"
        }
    }

    var shortLabel: String {
        switch self {
        case .auto: return "AUTO"
        case .mp3: return "MP3"
        case .flac: return "FLAC"
        case .wav: return "WAV"
        case .dsf: return "DSF"
        case .dop: return "DoP"
        }
    }
}

enum ConversionTaskState: Equatable {
    case pending
    case processing
    case completed
    case failed
}

struct ConversionTaskItem: Identifiable, Equatable {
    let id: UUID
    let sourceURL: URL
    let fileName: String
    let fileSizeText: String
    let sourceFormatLabel: String
    var targetFormatLabel: String
    var status: ConversionTaskState
    var progress: Double // 0 ... 100
    var statusText: String
    var outputURL: URL?

    var enrichmentEvaluated: Bool = false
    var hasMetadata: Bool = false
    var metadataCompleted: Bool = false
    var hasLyrics: Bool = false
    var lyricsCompleted: Bool = false
    var hasCover: Bool = false
    var coverCompleted: Bool = false
    var enrichedSummary: String = ""
}

// MARK: - Format Converter Service

enum FormatConverterError: LocalizedError {
    case ffmpegMissing(String)
    case unrecognizedDecryptedStream
    case transcodeFailed(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .ffmpegMissing(let msg): return msg
        case .unrecognizedDecryptedStream:
            return Loc.t("解密后的音频流格式无法识别，请确认原文件未损坏", "Unrecognized decrypted audio stream. Please verify the source file is not corrupted.")
        case .transcodeFailed(let msg): return msg
        case .cancelled: return Loc.t("已取消转换", "Conversion cancelled")
        }
    }
}

@MainActor
final class FormatConverterService: ObservableObject {
    @Published var items: [ConversionTaskItem] = []
    @Published var isConverting: Bool = false
    @Published var overallProgress: Double = 0.0
    @Published var overallStatusText: String = ""

    private final class ActiveProcessBox: @unchecked Sendable {
        let lock = NSLock()
        var current: Process?
        func set(_ proc: Process?) {
            lock.lock()
            current = proc
            lock.unlock()
        }
        func clearIfMatching(_ proc: Process) {
            lock.lock()
            if current === proc { current = nil }
            lock.unlock()
        }
        func terminateIfRunning() {
            lock.lock()
            let p = current
            lock.unlock()
            if let p, p.isRunning { p.terminate() }
        }
    }

    private var activeTask: Task<Void, Never>?
    nonisolated private let activeProcessBox = ActiveProcessBox()
    private let outputPathLock = NSLock()

    static let standardAudioExtensions: Set<String> = [
        "mp3", "flac", "wav", "m4a", "aac", "ogg", "opus",
        "aiff", "aif", "alac", "wma", "ape", "wv", "dsf", "dff"
    ]

    static var supportedExtensions: Set<String> {
        standardAudioExtensions.union(EncryptedAudioDecryptor.encryptedExtensions)
    }

    static func isSupportedExtension(_ ext: String) -> Bool {
        let cleaned = ext.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        return supportedExtensions.contains(cleaned)
    }

    var completedCount: Int {
        items.filter { $0.status == .completed }.count
    }

    // MARK: - Queue Management

    @discardableResult
    func addURLs(_ urls: [URL]) -> Int {
        var expandedFiles: [URL] = []
        let fm = FileManager.default

        for url in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                expandedFiles.append(contentsOf: enumerateSupportedFiles(in: url))
            } else if Self.isSupportedExtension(url.pathExtension) {
                expandedFiles.append(url)
            }
        }

        return addFiles(expandedFiles)
    }

    @discardableResult
    func addFiles(_ fileURLs: [URL]) -> Int {
        var existingPaths = Set(items.map { $0.sourceURL.standardizedFileURL.path.lowercased() })
        var added = 0
        let fm = FileManager.default

        for url in fileURLs {
            let stdURL = url.standardizedFileURL
            let key = stdURL.path.lowercased()
            guard !existingPaths.contains(key),
                  Self.isSupportedExtension(stdURL.pathExtension),
                  fm.fileExists(atPath: stdURL.path) else {
                continue
            }
            existingPaths.insert(key)

            let sizeBytes: Int64
            if let attrs = try? fm.attributesOfItem(atPath: stdURL.path),
               let num = attrs[.size] as? NSNumber {
                sizeBytes = num.int64Value
            } else {
                sizeBytes = 0
            }

            let extLabel = stdURL.pathExtension.uppercased()
            let task = ConversionTaskItem(
                id: UUID(),
                sourceURL: stdURL,
                fileName: stdURL.lastPathComponent,
                fileSizeText: Self.formatSize(sizeBytes),
                sourceFormatLabel: extLabel.isEmpty ? "AUDIO" : extLabel,
                targetFormatLabel: "",
                status: .pending,
                progress: 0,
                statusText: Loc.t("等待转换", "Waiting"),
                outputURL: nil
            )
            items.append(task)
            added += 1
        }

        updateOverallCounters()
        return added
    }

    @discardableResult
    func addFolder(_ folderURL: URL) -> Int {
        let files = enumerateSupportedFiles(in: folderURL)
        return addFiles(files)
    }

    func removeItem(_ id: UUID) {
        if let item = items.first(where: { $0.id == id }), item.status == .processing {
            return
        }
        items.removeAll { $0.id == id }
        updateOverallCounters()
    }

    func clearList() {
        guard !isConverting else { return }
        items.removeAll()
        updateOverallCounters()
    }

    func cancelConversion() {
        activeTask?.cancel()
        activeProcessBox.terminateIfRunning()
    }

    private func enumerateSupportedFiles(in folderURL: URL) -> [URL] {
        var result: [URL] = []
        guard let enumerator = FileManager.default.enumerator(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return result
        }

        for case let fileURL as URL in enumerator {
            if let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey]),
               values.isRegularFile == true,
               Self.isSupportedExtension(fileURL.pathExtension) {
                result.append(fileURL)
            }
        }
        return result.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    private func updateOverallCounters() {
        let total = items.count
        if total == 0 {
            overallProgress = 0
            overallStatusText = ""
            return
        }
        let done = completedCount
        overallProgress = (Double(done) / Double(total)) * 100.0
        overallStatusText = Loc.t("已完成 \(done) / \(total) 首", "Completed \(done) / \(total)")
    }

    static func formatSize(_ bytes: Int64) -> String {
        if bytes <= 0 { return "0 KB" }
        if bytes < 1_048_576 {
            return "\(max(1, bytes / 1024)) KB"
        }
        return String(format: "%.2f MB", Double(bytes) / 1_048_576.0)
    }

    // MARK: - Batch Conversion Execution

    func startConversion(
        targetFormat: ConversionTargetFormat,
        outputDirectory: String,
        autoEnrichTags: Bool,
        vm: PlayerViewModel
    ) {
        guard !isConverting, !items.isEmpty else { return }

        // Reset failed/pending items if re-running, or skip already-completed unless all are completed
        let hasIncomplete = items.contains { $0.status != .completed }
        if !hasIncomplete {
            for idx in items.indices {
                items[idx].status = .pending
                items[idx].progress = 0
                items[idx].statusText = Loc.t("等待转换", "Waiting")
                items[idx].outputURL = nil
                items[idx].enrichmentEvaluated = false
                items[idx].enrichedSummary = ""
            }
        } else {
            for idx in items.indices where items[idx].status == .failed {
                items[idx].status = .pending
                items[idx].progress = 0
                items[idx].statusText = Loc.t("等待转换", "Waiting")
                items[idx].enrichmentEvaluated = false
                items[idx].enrichedSummary = ""
            }
        }

        isConverting = true
        updateOverallCounters()

        let audioBridge = vm.audioBridge
        let dspConfig = vm.buildCurrentDspConfig()
        let settingsSnapshot = vm.settings
        let itemIDs = items.filter { $0.status == .pending }.map(\.id)

        activeTask = Task { [weak self] in
            guard let self else { return }
            defer {
                Task { @MainActor [weak self] in
                    self?.isConverting = false
                    self?.activeTask = nil
                    self?.updateOverallCounters()
                }
            }

            let totalCount = max(1, self.items.count)
            for itemID in itemIDs {
                if Task.isCancelled { break }
                guard let idx = self.items.firstIndex(where: { $0.id == itemID }) else { continue }
                let sourceURL = self.items[idx].sourceURL

                self.items[idx].status = .processing
                self.items[idx].progress = 5
                self.items[idx].statusText = Loc.t("准备处理...", "Preparing...")

                do {
                    let result = try await self.convertSingleFile(
                        sourceURL: sourceURL,
                        targetFormat: targetFormat,
                        outputDirectory: outputDirectory,
                        autoEnrichTags: autoEnrichTags,
                        audioBridge: audioBridge,
                        dspConfig: dspConfig,
                        settings: settingsSnapshot
                    ) { [weak self] pct, msg, targetLabel in
                        Task { @MainActor [weak self] in
                            guard let self,
                                  let rowIdx = self.items.firstIndex(where: { $0.id == itemID }) else { return }
                            self.items[rowIdx].progress = pct
                            self.items[rowIdx].statusText = msg
                            if let tl = targetLabel, !tl.isEmpty {
                                self.items[rowIdx].targetFormatLabel = tl
                            }
                            let finished = Double(self.completedCount)
                            self.overallProgress = min(100.0, ((finished + pct / 100.0) / Double(totalCount)) * 100.0)
                            self.overallStatusText = Loc.t(
                                "正在处理: \(sourceURL.lastPathComponent) (\(self.completedCount) / \(totalCount))",
                                "Processing: \(sourceURL.lastPathComponent) (\(self.completedCount) / \(totalCount))"
                            )
                        }
                    }

                    if let rowIdx = self.items.firstIndex(where: { $0.id == itemID }) {
                        self.items[rowIdx].status = .completed
                        self.items[rowIdx].progress = 100
                        self.items[rowIdx].statusText = Loc.t("转换完成", "Completed")
                        self.items[rowIdx].outputURL = result.outputURL
                        self.items[rowIdx].targetFormatLabel = result.targetLabel
                        self.items[rowIdx].enrichmentEvaluated = result.enrichmentEvaluated
                        self.items[rowIdx].hasMetadata = result.hasMetadata
                        self.items[rowIdx].metadataCompleted = result.metadataCompleted
                        self.items[rowIdx].hasLyrics = result.hasLyrics
                        self.items[rowIdx].lyricsCompleted = result.lyricsCompleted
                        self.items[rowIdx].hasCover = result.hasCover
                        self.items[rowIdx].coverCompleted = result.coverCompleted
                        self.items[rowIdx].enrichedSummary = result.enrichedSummary
                    }
                    self.updateOverallCounters()
                } catch is CancellationError {
                    if let rowIdx = self.items.firstIndex(where: { $0.id == itemID }) {
                        self.items[rowIdx].status = .pending
                        self.items[rowIdx].progress = 0
                        self.items[rowIdx].statusText = Loc.t("已取消", "Cancelled")
                    }
                    break
                } catch {
                    if let rowIdx = self.items.firstIndex(where: { $0.id == itemID }) {
                        self.items[rowIdx].status = .failed
                        self.items[rowIdx].progress = 0
                        self.items[rowIdx].statusText = error.localizedDescription
                    }
                    self.updateOverallCounters()
                }
            }
        }
    }

    // MARK: - Single File Pipeline

    private struct SingleConversionResult {
        let outputURL: URL
        let targetLabel: String
        let enrichmentEvaluated: Bool
        let hasMetadata: Bool
        let metadataCompleted: Bool
        let hasLyrics: Bool
        let lyricsCompleted: Bool
        let hasCover: Bool
        let coverCompleted: Bool
        let enrichedSummary: String
    }

    private struct DecodedTagSeed {
        let title: String?
        let artist: String?
        let album: String?
        let coverBytes: Data?
    }

    private func convertSingleFile(
        sourceURL: URL,
        targetFormat: ConversionTargetFormat,
        outputDirectory: String,
        autoEnrichTags: Bool,
        audioBridge: FurinaAudioEngineBridge,
        dspConfig: FurinaDspConfig,
        settings: AppSettingsModel,
        onProgress: @escaping @Sendable (Double, String, String?) -> Void
    ) async throws -> SingleConversionResult {
        try Task.checkCancellation()

        var workingInputURL = sourceURL
        var tempDecryptedURL: URL? = nil
        var tempIntermediateWavURL: URL? = nil
        var tagSeed: DecodedTagSeed? = nil

        defer {
            if let tmp = tempDecryptedURL { try? FileManager.default.removeItem(at: tmp) }
            if let wav = tempIntermediateWavURL { try? FileManager.default.removeItem(at: wav) }
        }

        let sourceExt = sourceURL.pathExtension.lowercased()
        var currentContainer = sourceExt

        // Step 1: Decrypt encrypted container if needed
        if EncryptedAudioDecryptor.isEncryptedExtension(sourceExt) {
            onProgress(15, Loc.t("正在解密私有音频容器...", "Decrypting protected audio container..."), nil)
            let decoded: DecodedAudioPayload = try await Task.detached(priority: .userInitiated) {
                try EncryptedAudioDecryptor.decrypt(fileURL: sourceURL)
            }.value

            try Task.checkCancellation()

            let sniffed = decoded.container
            if sniffed == "bin" || decoded.audioBytes.isEmpty {
                throw FormatConverterError.unrecognizedDecryptedStream
            }
            currentContainer = sniffed

            let tmpFile = FileManager.default.temporaryDirectory
                .appendingPathComponent("furina_dec_\(UUID().uuidString)")
                .appendingPathExtension(sniffed)
            try decoded.audioBytes.write(to: tmpFile, options: .atomic)
            tempDecryptedURL = tmpFile
            workingInputURL = tmpFile

            tagSeed = DecodedTagSeed(
                title: decoded.title,
                artist: decoded.artist,
                album: decoded.album,
                coverBytes: decoded.coverBytes
            )
        }

        try Task.checkCancellation()

        // Step 2: Determine target extension and reserve unique destination path
        let resolvedExt = resolveOutputExtension(sourceContainer: currentContainer, targetFormat: targetFormat)
        let targetLabel = targetFormat == .dop ? "DoP WAV" : resolvedExt.uppercased()

        let destDir: URL
        let trimmedOut = outputDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedOut.isEmpty {
            let dirURL = URL(fileURLWithPath: trimmedOut, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            destDir = dirURL
        } else {
            destDir = sourceURL.deletingLastPathComponent()
        }

        let baseStem = sourceURL.deletingPathExtension().lastPathComponent
        let preferredStem = targetFormat == .dop ? "\(baseStem)_dop_dsd" : baseStem
        let destURL = reserveUniqueOutputPath(directory: destDir, stem: preferredStem, ext: resolvedExt)
        var didKeepOutput = false
        defer {
            if !didKeepOutput {
                try? FileManager.default.removeItem(at: destURL)
            }
        }

        // Step 3: Transcode or copy
        onProgress(45, Loc.t("正在转码为 \(targetLabel)...", "Transcoding to \(targetLabel)..."), targetLabel)

        let ffmpegPath = NcmDecryptor.locateFfmpeg()

        switch targetFormat {
        case .dsf:
            let bridgeInput = try await prepareCoreAudioReadableInput(
                inputURL: workingInputURL,
                container: currentContainer,
                ffmpegPath: ffmpegPath,
                tempWavOut: &tempIntermediateWavURL
            )
            try await runBridgeExport {
                var cfg = dspConfig
                try audioBridge.exportDsf(from: bridgeInput, to: destURL, configPtr: &cfg)
            }

        case .dop:
            let bridgeInput = try await prepareCoreAudioReadableInput(
                inputURL: workingInputURL,
                container: currentContainer,
                ffmpegPath: ffmpegPath,
                tempWavOut: &tempIntermediateWavURL
            )
            try await runBridgeExport {
                var cfg = dspConfig
                try audioBridge.exportDopWav(from: bridgeInput, to: destURL, configPtr: &cfg)
            }

        case .wav:
            let bridgeInput = try await prepareCoreAudioReadableInput(
                inputURL: workingInputURL,
                container: currentContainer,
                ffmpegPath: ffmpegPath,
                tempWavOut: &tempIntermediateWavURL
            )
            try await runBridgeExport {
                try audioBridge.exportWav(
                    from: bridgeInput,
                    to: destURL,
                    startSeconds: 0,
                    endSeconds: 0,
                    fadeInSeconds: 0,
                    fadeOutSeconds: 0,
                    normalize: false,
                    applyDsp: false
                )
            }

        case .auto, .mp3, .flac:
            if currentContainer == resolvedExt {
                // Direct lossless container remux / copy without re-encoding
                if FileManager.default.fileExists(atPath: destURL.path) {
                    try FileManager.default.removeItem(at: destURL)
                }
                try FileManager.default.copyItem(at: workingInputURL, to: destURL)
            } else {
                guard let ffmpeg = ffmpegPath else {
                    throw FormatConverterError.ffmpegMissing(
                        Loc.t(
                            "未检测到 ffmpeg，无法转码为 \(resolvedExt.uppercased())（请安装 ffmpeg 或选择 WAV / DSF / DoP）",
                            "FFmpeg not found; cannot transcode to \(resolvedExt.uppercased()) (install ffmpeg or choose WAV / DSF / DoP)"
                        )
                    )
                }
                try await runFfmpegTranscode(
                    ffmpegPath: ffmpeg,
                    inputURL: workingInputURL,
                    outputURL: destURL,
                    targetExt: resolvedExt
                )
            }
        }

        try Task.checkCancellation()

        // Step 4: Check and enrich metadata, cover artwork, and embedded lyrics
        var enrichment = EnrichmentStatus()
        if autoEnrichTags {
            onProgress(75, Loc.t("正在检查并补齐元数据、内嵌歌词与封面...", "Checking & enriching metadata, lyrics, and cover..."), targetLabel)
            enrichment = await checkAndEnrichTags(
                outputURL: destURL,
                sourceURL: sourceURL,
                targetFormat: targetFormat,
                tagSeed: tagSeed,
                ffmpegPath: ffmpegPath,
                settings: settings
            )
        }

        didKeepOutput = true
        return SingleConversionResult(
            outputURL: destURL,
            targetLabel: targetLabel,
            enrichmentEvaluated: enrichment.evaluated,
            hasMetadata: enrichment.hasMetadata,
            metadataCompleted: enrichment.metadataCompleted,
            hasLyrics: enrichment.hasLyrics,
            lyricsCompleted: enrichment.lyricsCompleted,
            hasCover: enrichment.hasCover,
            coverCompleted: enrichment.coverCompleted,
            enrichedSummary: enrichment.summary
        )
    }

    private func resolveOutputExtension(sourceContainer: String, targetFormat: ConversionTargetFormat) -> String {
        switch targetFormat {
        case .auto:
            let losslessContainers: Set<String> = ["flac", "wav", "alac", "aiff", "aif", "ape", "wv"]
            return losslessContainers.contains(sourceContainer) ? "flac" : "mp3"
        case .mp3:
            return "mp3"
        case .flac:
            return "flac"
        case .wav, .dop:
            return "wav"
        case .dsf:
            return "dsf"
        }
    }

    private nonisolated func reserveUniqueOutputPath(directory: URL, stem: String, ext: String) -> URL {
        outputPathLock.lock()
        defer { outputPathLock.unlock() }

        let fm = FileManager.default
        let primary = directory.appendingPathComponent(stem).appendingPathExtension(ext)
        if !fm.fileExists(atPath: primary.path) {
            FileManager.default.createFile(atPath: primary.path, contents: nil)
            return primary
        }

        for idx in 1..<1000 {
            let candidate = directory.appendingPathComponent("\(stem) (\(idx))").appendingPathExtension(ext)
            if !fm.fileExists(atPath: candidate.path) {
                FileManager.default.createFile(atPath: candidate.path, contents: nil)
                return candidate
            }
        }

        let fallback = directory.appendingPathComponent("\(stem)_\(UUID().uuidString.prefix(8))").appendingPathExtension(ext)
        FileManager.default.createFile(atPath: fallback.path, contents: nil)
        return fallback
    }

    private func prepareCoreAudioReadableInput(
        inputURL: URL,
        container: String,
        ffmpegPath: String?,
        tempWavOut: inout URL?
    ) async throws -> URL {
        // AVAssetReader / CoreAudio on macOS does not natively decode Ogg Vorbis / Opus / APE / WV / WMA
        let needsFfmpegDecode: Set<String> = ["ogg", "opus", "ape", "wv", "wma", "dsf", "dff"]
        guard needsFfmpegDecode.contains(container.lowercased()) else {
            return inputURL
        }
        guard let ffmpeg = ffmpegPath else {
            throw FormatConverterError.ffmpegMissing(
                Loc.t("需要 ffmpeg 解码 \(container.uppercased()) 音频流", "FFmpeg is required to decode \(container.uppercased()) audio")
            )
        }
        let wavTmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("furina_pcm_\(UUID().uuidString).wav")
        try await runFfmpegTranscode(ffmpegPath: ffmpeg, inputURL: inputURL, outputURL: wavTmp, targetExt: "wav")
        tempWavOut = wavTmp
        return wavTmp
    }

    private func runBridgeExport(_ block: @escaping () throws -> Void) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try block()
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func runFfmpegTranscode(
        ffmpegPath: String,
        inputURL: URL,
        outputURL: URL,
        targetExt: String
    ) async throws {
        var args = ["-y", "-hide_banner", "-loglevel", "error", "-i", inputURL.path]

        switch targetExt.lowercased() {
        case "mp3":
            args += ["-vn", "-c:a", "libmp3lame", "-b:a", "320k", "-map_metadata", "0", "-id3v2_version", "3"]
        case "flac":
            args += ["-vn", "-c:a", "flac", "-compression_level", "5", "-map_metadata", "0"]
        case "wav":
            args += ["-vn", "-c:a", "pcm_s24le", "-map_metadata", "0"]
        default:
            args += ["-vn", "-map_metadata", "0"]
        }
        args.append(outputURL.path)

        let exitCode: Int32 = try await withCheckedThrowingContinuation { continuation in
            let box = self.activeProcessBox
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: ffmpegPath)
                proc.arguments = args
                let errPipe = Pipe()
                proc.standardOutput = Pipe()
                proc.standardError = errPipe

                box.set(proc)
                defer {
                    box.clearIfMatching(proc)
                }

                do {
                    try proc.run()
                    proc.waitUntilExit()
                    continuation.resume(returning: proc.terminationStatus)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }

        if Task.isCancelled { throw CancellationError() }
        guard exitCode == 0, FileManager.default.fileExists(atPath: outputURL.path) else {
            throw FormatConverterError.transcodeFailed(
                Loc.t("FFmpeg 转码失败 (退出码 \(exitCode))", "FFmpeg transcode failed (exit code \(exitCode))")
            )
        }
    }

    // MARK: - Tag Check & Online Enrichment

    private struct EnrichmentStatus {
        var evaluated: Bool = false
        var hasMetadata: Bool = false
        var metadataCompleted: Bool = false
        var hasLyrics: Bool = false
        var lyricsCompleted: Bool = false
        var hasCover: Bool = false
        var coverCompleted: Bool = false
        var summary: String = ""
    }

    private func checkAndEnrichTags(
        outputURL: URL,
        sourceURL: URL,
        targetFormat: ConversionTargetFormat,
        tagSeed: DecodedTagSeed?,
        ffmpegPath: String?,
        settings: AppSettingsModel
    ) async -> EnrichmentStatus {
        let outExt = outputURL.pathExtension.lowercased()
        let supportsMuxTags = ["mp3", "flac", "m4a", "mp4", "alac", "aac"].contains(outExt)

        // 1. Read existing tags from output file
        var tags = await Task.detached(priority: .userInitiated) {
            LocalTagMetadataService.readExtendedTagsSync(url: outputURL)
        }.value

        let parsedMeta = await AudioMetadataReader.parseMetadata(url: outputURL, includeArtwork: true)
        var durationSeconds = parsedMeta.durationSeconds

        // Merge any missing fields from decoded NCM container
        var seedFilledMeta = false
        var seedFilledCover = false
        var seedFilledLyrics = false
        if tags.title.isEmpty, let seedTitle = tagSeed?.title, !seedTitle.isEmpty {
            tags.title = seedTitle
            seedFilledMeta = true
        }
        if tags.artist.isEmpty, let seedArtist = tagSeed?.artist, !seedArtist.isEmpty {
            tags.artist = seedArtist
            seedFilledMeta = true
        }
        if tags.album.isEmpty, let seedAlbum = tagSeed?.album, !seedAlbum.isEmpty {
            tags.album = seedAlbum
            seedFilledMeta = true
        }
        if (tags.artworkData == nil || tags.artworkData?.isEmpty == true),
           let seedCover = tagSeed?.coverBytes, seedCover.count > 64 {
            tags.artworkData = seedCover
            seedFilledCover = true
        }

        // Check sidecar lyrics near source file if output lacks embedded lyrics
        if tags.lyricsText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let sidecarNearSource = readSidecarLyricsText(near: sourceURL)
            if !sidecarNearSource.isEmpty {
                tags.lyricsText = sidecarNearSource
                seedFilledLyrics = true
            }
        }

        // Parse "Artist - Title" from filename if still missing
        let fileStem = sourceURL.deletingPathExtension().lastPathComponent
        let (parsedArtist, parsedTitle) = parseArtistAndTitleFromFileName(fileStem)
        if tags.title.isEmpty && !parsedTitle.isEmpty {
            tags.title = parsedTitle
            seedFilledMeta = true
        }
        if tags.artist.isEmpty && !parsedArtist.isEmpty {
            tags.artist = parsedArtist
            seedFilledMeta = true
        }

        let modifiedBySeed = seedFilledMeta || seedFilledCover || seedFilledLyrics
        var metadataCompleted = seedFilledMeta && !tags.title.isEmpty && !tags.artist.isEmpty && tags.artist != "Unknown Artist"
        var lyricsCompleted = seedFilledLyrics
        var coverCompleted = seedFilledCover

        // 2. Query NetEase / LRCLIB if any field is still missing
        let needsMetadata = tags.title.isEmpty || tags.artist.isEmpty || tags.artist == "Unknown Artist" || tags.album.isEmpty
        let needsArtwork = (tags.artworkData == nil || tags.artworkData?.isEmpty == true) && supportsMuxTags
        let needsLyrics = tags.lyricsText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        var modifiedByOnline = false
        if needsMetadata || needsArtwork || needsLyrics {
            if durationSeconds <= 0 {
                let asset = AVURLAsset(url: outputURL)
                let d = CMTimeGetSeconds(asset.duration)
                if d.isFinite && d > 0 { durationSeconds = d }
            }

            let searchTitle = tags.title.isEmpty ? fileStem : tags.title
            if let enriched = await StreamingAccountClient.shared.enrichLocalTrackOnline(
                title: searchTitle,
                artist: tags.artist,
                album: tags.album,
                durationSeconds: durationSeconds,
                needsMetadata: needsMetadata,
                needsArtwork: needsArtwork,
                needsLyrics: needsLyrics,
                settings: settings
            ) {
                if let t = enriched.title, !t.isEmpty, tags.title.isEmpty || tags.title == fileStem {
                    tags.title = t
                    metadataCompleted = true
                    modifiedByOnline = true
                }
                if let a = enriched.artist, !a.isEmpty, tags.artist.isEmpty || tags.artist == "Unknown Artist" {
                    tags.artist = a
                    metadataCompleted = true
                    modifiedByOnline = true
                }
                if let alb = enriched.album, !alb.isEmpty, tags.album.isEmpty {
                    tags.album = alb
                    metadataCompleted = true
                    modifiedByOnline = true
                }
                if let art = enriched.artworkData, art.count > 64,
                   (tags.artworkData == nil || tags.artworkData?.isEmpty == true) {
                    tags.artworkData = art
                    coverCompleted = true
                    modifiedByOnline = true
                }
                if !enriched.lyrics.isEmpty, tags.lyricsText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    tags.lyricsText = formatLrcText(enriched.lyrics)
                    lyricsCompleted = true
                    modifiedByOnline = true
                }
            }
        }

        // 3. Embed metadata/cover/lyrics into output audio file & sidecar .lrc
        let trimmedLyrics = tags.lyricsText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedLyrics.isEmpty {
            let lrcURL = outputURL.deletingPathExtension().appendingPathExtension("lrc")
            if !FileManager.default.fileExists(atPath: lrcURL.path) {
                try? trimmedLyrics.write(to: lrcURL, atomically: true, encoding: .utf8)
            }
        }

        if (modifiedBySeed || modifiedByOnline), supportsMuxTags, let ffmpeg = ffmpegPath {
            let ok = await Task.detached(priority: .userInitiated) {
                Self.atomicFfmpegMuxTags(
                    fileURL: outputURL,
                    tags: tags,
                    embedArtwork: coverCompleted || (tagSeed?.coverBytes != nil),
                    ffmpegPath: ffmpeg
                )
            }.value
            if !ok && targetFormat == .dsf {
                // DSF intentionally skips FFmpeg tag muxing
            }
        }

        let finalHasMetadata = !tags.title.isEmpty && !tags.artist.isEmpty && tags.artist != "Unknown Artist"
        let finalHasArtwork = (tags.artworkData?.isEmpty == false)
        let finalHasLyrics = !trimmedLyrics.isEmpty

        var parts: [String] = []
        if metadataCompleted { parts.append(Loc.t("元数据", "Metadata")) }
        if lyricsCompleted { parts.append(Loc.t("歌词", "Lyrics")) }
        if coverCompleted { parts.append(Loc.t("封面", "Cover")) }
        let summary = parts.isEmpty ? "" : Loc.t("已补齐: ", "Enriched: ") + parts.joined(separator: " · ")

        return EnrichmentStatus(
            evaluated: true,
            hasMetadata: finalHasMetadata,
            metadataCompleted: metadataCompleted,
            hasLyrics: finalHasLyrics,
            lyricsCompleted: lyricsCompleted,
            hasCover: finalHasArtwork,
            coverCompleted: coverCompleted,
            summary: summary
        )
    }

    private func readSidecarLyricsText(near audioURL: URL) -> String {
        let candidates = [
            audioURL.deletingPathExtension().appendingPathExtension("lrc"),
            audioURL.deletingPathExtension().appendingPathExtension("txt")
        ]
        for url in candidates {
            if let data = try? Data(contentsOf: url), !data.isEmpty,
               let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return ""
    }

    private func parseArtistAndTitleFromFileName(_ fileStem: String) -> (artist: String, title: String) {
        if let range = fileStem.range(of: " - ") {
            let artist = String(fileStem[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            let title = String(fileStem[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !artist.isEmpty && !title.isEmpty {
                return (artist, title)
            }
        }
        return ("", fileStem.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func formatLrcText(_ lines: [LyricLineItem]) -> String {
        var out: [String] = []
        for line in lines {
            let totalMs = max(0, Int((line.timeSeconds * 1000.0).rounded()))
            let minutes = totalMs / 60000
            let seconds = (totalMs % 60000) / 1000
            let centis = (totalMs % 1000) / 10
            let stamp = String(format: "[%02d:%02d.%02d]", minutes, seconds, centis)
            out.append("\(stamp)\(line.text)")
            if let trans = line.translation?.trimmingCharacters(in: .whitespacesAndNewlines), !trans.isEmpty {
                out.append("\(stamp)\(trans)")
            }
        }
        return out.joined(separator: "\n")
    }

    private nonisolated static func atomicFfmpegMuxTags(
        fileURL: URL,
        tags: ExtendedAudioTags,
        embedArtwork: Bool,
        ffmpegPath: String
    ) -> Bool {
        let ext = fileURL.pathExtension.lowercased()
        let dir = fileURL.deletingLastPathComponent()
        let tempURL = dir.appendingPathComponent(".furina_conv_tag_\(UUID().uuidString).\(ext)")
        var tempArtURL: URL? = nil

        defer {
            try? FileManager.default.removeItem(at: tempURL)
            if let artURL = tempArtURL {
                try? FileManager.default.removeItem(at: artURL)
            }
        }

        var args = ["-y", "-hide_banner", "-loglevel", "error", "-i", fileURL.path]

        if embedArtwork, let artData = tags.artworkData, artData.count > 64 {
            let isPng = artData.starts(with: [0x89, 0x50, 0x4E, 0x47])
            let artExt = isPng ? "png" : "jpg"
            let artTmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("furina_conv_art_\(UUID().uuidString).\(artExt)")
            if (try? artData.write(to: artTmp, options: .atomic)) != nil {
                tempArtURL = artTmp
                args += ["-i", artTmp.path]
                args += ["-map", "0:a", "-map", "1:0", "-c", "copy", "-disposition:v:0", "attached_pic"]
            } else {
                args += ["-map", "0", "-c", "copy"]
            }
        } else {
            args += ["-map", "0", "-c", "copy"]
        }

        args += ["-map_metadata", "0"]
        if ext == "mp3" {
            args += ["-id3v2_version", "3"]
        }

        func appendTag(_ key: String, _ value: String) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            args += ["-metadata", "\(key)=\(trimmed)"]
        }

        appendTag("title", tags.title)
        appendTag("artist", tags.artist)
        appendTag("album", tags.album)
        appendTag("album_artist", tags.albumArtist)
        appendTag("date", tags.year)
        appendTag("genre", tags.genre)
        if !tags.lyricsText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            appendTag("lyrics", tags.lyricsText)
        }
        args.append(tempURL.path)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: ffmpegPath)
        proc.arguments = args
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()

        do {
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0,
                  FileManager.default.fileExists(atPath: tempURL.path) else {
                return false
            }
            _ = try FileManager.default.replaceItemAt(
                fileURL,
                withItemAt: tempURL,
                backupItemName: nil,
                options: [.usingNewMetadataOnly]
            )
            return true
        } catch {
            return false
        }
    }
}
