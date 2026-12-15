import Foundation
import AVFoundation
import Combine

// MARK: - Tag Workbench Models

enum TagFieldKey: String, CaseIterable, Codable, Identifiable {
    case title
    case artist
    case album
    case albumArtist
    case year
    case genre
    case trackNumber
    case totalTracks
    case discNumber
    case totalDiscs
    case composer
    case lyricist
    case bpm
    case comment

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .title: return Loc.t("标题", "Title")
        case .artist: return Loc.t("艺术家", "Artist")
        case .album: return Loc.t("专辑", "Album")
        case .albumArtist: return Loc.t("专辑艺术家", "Album Artist")
        case .year: return Loc.t("年份", "Year")
        case .genre: return Loc.t("流派", "Genre")
        case .trackNumber: return Loc.t("音轨号", "Track #")
        case .totalTracks: return Loc.t("总音轨数", "Total Tracks")
        case .discNumber: return Loc.t("碟号", "Disc #")
        case .totalDiscs: return Loc.t("总碟数", "Total Discs")
        case .composer: return Loc.t("作曲", "Composer")
        case .lyricist: return Loc.t("作词", "Lyricist")
        case .bpm: return "BPM"
        case .comment: return Loc.t("备注", "Comment")
        }
    }

    func value(in draft: TrackTagDraft) -> String {
        switch self {
        case .title: return draft.title
        case .artist: return draft.artist
        case .album: return draft.album
        case .albumArtist: return draft.albumArtist
        case .year: return draft.year
        case .genre: return draft.genre
        case .trackNumber: return draft.trackNumber
        case .totalTracks: return draft.totalTracks
        case .discNumber: return draft.discNumber
        case .totalDiscs: return draft.totalDiscs
        case .composer: return draft.composer
        case .lyricist: return draft.lyricist
        case .bpm: return draft.bpm
        case .comment: return draft.comment
        }
    }

    func setValue(_ newValue: String, on draft: inout TrackTagDraft) {
        switch self {
        case .title: draft.title = newValue
        case .artist: draft.artist = newValue
        case .album: draft.album = newValue
        case .albumArtist: draft.albumArtist = newValue
        case .year: draft.year = newValue
        case .genre: draft.genre = newValue
        case .trackNumber: draft.trackNumber = newValue
        case .totalTracks: draft.totalTracks = newValue
        case .discNumber: draft.discNumber = newValue
        case .totalDiscs: draft.totalDiscs = newValue
        case .composer: draft.composer = newValue
        case .lyricist: draft.lyricist = newValue
        case .bpm: draft.bpm = newValue
        case .comment: draft.comment = newValue
        }
    }
}

struct ExtendedAudioTags: Equatable {
    var title: String = ""
    var artist: String = ""
    var album: String = ""
    var albumArtist: String = ""
    var year: String = ""
    var genre: String = ""
    var trackNumber: String = ""
    var totalTracks: String = ""
    var discNumber: String = ""
    var totalDiscs: String = ""
    var composer: String = ""
    var lyricist: String = ""
    var bpm: String = ""
    var comment: String = ""
    var lyricsText: String = ""
    var artworkData: Data? = nil
}

struct TrackTagDraft: Identifiable, Equatable {
    let id: String
    let filePath: String
    var title: String
    var artist: String
    var album: String
    var albumArtist: String
    var year: String
    var genre: String
    var trackNumber: String
    var totalTracks: String
    var discNumber: String
    var totalDiscs: String
    var composer: String
    var lyricist: String
    var bpm: String
    var comment: String
    var lyricsText: String
    var artworkData: Data?
    var artworkModified: Bool = false
    var lyricsModified: Bool = false
    var sampleRate: Int
    var format: String
    var durationSeconds: Double

    var fileURL: URL { URL(fileURLWithPath: filePath) }

    static func from(track: TrackItem, extended: ExtendedAudioTags = ExtendedAudioTags()) -> TrackTagDraft {
        TrackTagDraft(
            id: track.id,
            filePath: track.filePath,
            title: extended.title.isEmpty ? track.title : extended.title,
            artist: extended.artist.isEmpty ? track.artist : extended.artist,
            album: extended.album.isEmpty ? track.album : extended.album,
            albumArtist: extended.albumArtist,
            year: extended.year,
            genre: extended.genre,
            trackNumber: extended.trackNumber,
            totalTracks: extended.totalTracks,
            discNumber: extended.discNumber,
            totalDiscs: extended.totalDiscs,
            composer: extended.composer,
            lyricist: extended.lyricist,
            bpm: extended.bpm,
            comment: extended.comment,
            lyricsText: extended.lyricsText,
            artworkData: extended.artworkData ?? track.artworkData,
            artworkModified: false,
            lyricsModified: false,
            sampleRate: track.sampleRate,
            format: track.format,
            durationSeconds: track.durationSeconds
        )
    }

    func diffFields(against baseline: TrackTagDraft) -> [TagFieldKey] {
        TagFieldKey.allCases.filter { $0.value(in: self) != $0.value(in: baseline) }
    }

    func hasChanges(against baseline: TrackTagDraft) -> Bool {
        !diffFields(against: baseline).isEmpty || artworkModified || lyricsModified || lyricsText != baseline.lyricsText
    }
}

struct TagFieldDiffSummary: Identifiable, Equatable {
    let id: String
    let trackTitle: String
    let changedFields: [TagFieldKey]
    let artworkChanged: Bool
    let lyricsChanged: Bool
}

enum TagCaseMode: String, CaseIterable, Codable, Identifiable {
    case uppercase
    case lowercase
    case titleCase
    case sentenceCase

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .uppercase: return Loc.t("全大写 (UPPER)", "UPPERCASE")
        case .lowercase: return Loc.t("全小写 (lower)", "lowercase")
        case .titleCase: return Loc.t("词首大写 (Title Case)", "Title Case")
        case .sentenceCase: return Loc.t("句首大写 (Sentence)", "Sentence case")
        }
    }
}

enum WorkbenchActionRuleKind: String, Codable {
    case findReplace
    case caseTransform
    case trimWhitespace
    case convertChinese
    case setValue
}

struct WorkbenchActionRule: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var kind: WorkbenchActionRuleKind
    var field: TagFieldKey? = nil // nil means all text fields when applicable
    var findText: String = ""
    var replaceText: String = ""
    var caseSensitive: Bool = false
    var useRegex: Bool = false
    var caseMode: TagCaseMode = .titleCase
    var toTraditional: Bool = false
    var fixedValue: String = ""
}

struct WorkbenchActionGroup: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var name: String
    var rules: [WorkbenchActionRule]
}

struct FilenameRenamePreviewItem: Identifiable, Equatable {
    let id: String
    let originalPath: String
    let proposedFilename: String
    let proposedPath: String
    let conflict: Bool
}

struct AlbumConsistencyIssue: Identifiable, Equatable {
    enum IssueKind: String, Equatable {
        case albumArtistMismatch
        case yearMismatch
        case genreMismatch
        case totalTracksMismatch
        case duplicateTrackNumber
        case missingTrackNumber
    }

    let id: String
    let albumName: String
    let kind: IssueKind
    let description: String
    let affectedTrackIds: [String]
}

enum MissingMetadataFilter: String, CaseIterable, Identifiable {
    case missingCover
    case missingLyrics
    case missingGenre
    case missingAlbum
    case missingArtist
    case missingYear
    case missingTrackNumber

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .missingCover: return Loc.t("缺少封面", "Missing Cover")
        case .missingLyrics: return Loc.t("缺少歌词", "Missing Lyrics")
        case .missingGenre: return Loc.t("缺少流派", "Missing Genre")
        case .missingAlbum: return Loc.t("缺少专辑", "Missing Album")
        case .missingArtist: return Loc.t("缺少艺术家", "Missing Artist")
        case .missingYear: return Loc.t("缺少年份", "Missing Year")
        case .missingTrackNumber: return Loc.t("缺少音轨号", "Missing Track #")
        }
    }
}

struct MissingMetadataReport: Equatable {
    var buckets: [MissingMetadataFilter: [String]] = [:]

    func count(for filter: MissingMetadataFilter) -> Int {
        buckets[filter]?.count ?? 0
    }
}

enum LyricsExportFormat: String, CaseIterable, Identifiable {
    case lrc
    case srt
    case ttml
    case txt

    var id: String { rawValue }
}

struct WorkbenchSaveResult: Equatable {
    var savedTrackIds: [String] = []
    var failedTrackIds: [String] = []
    var skippedPlayingTrackIds: [String] = []
    var updatedTracks: [TrackItem] = []
    var statusMessage: String = ""
}

// MARK: - Lyrics Workbench Helper

enum LyricsWorkbenchHelper {
    private static let timestampRegex = try? NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{2})(?:[\.:](\d{1,3}))?\]"#)

    static func formatLrcTimestamp(_ seconds: Double) -> String {
        let clamped = max(0.0, seconds)
        let mins = Int(clamped) / 60
        let secs = clamped - Double(mins * 60)
        return String(format: "[%02d:%05.2f]", mins, secs)
    }

    static func stampTimestamp(in text: String, lineIndex: Int, timeSeconds: Double) -> String {
        var lines = text.components(separatedBy: .newlines)
        guard lines.indices.contains(lineIndex) else { return text }
        let stripped = stripTimestamps(in: lines[lineIndex]).trimmingCharacters(in: .whitespaces)
        lines[lineIndex] = "\(formatLrcTimestamp(timeSeconds))\(stripped)"
        return lines.joined(separator: "\n")
    }

    static func shiftAllTimestamps(in text: String, deltaSeconds: Double) -> String {
        guard let regex = timestampRegex else { return text }
        let lines = text.components(separatedBy: .newlines)
        let shifted = lines.map { line -> String in
            let ns = line as NSString
            let matches = regex.matches(in: line, range: NSRange(location: 0, length: ns.length))
            guard !matches.isEmpty else { return line }
            var mutable = line
            for m in matches.reversed() {
                let minVal = Double(ns.substring(with: m.range(at: 1))) ?? 0
                let secVal = Double(ns.substring(with: m.range(at: 2))) ?? 0
                var frac = 0.0
                if m.range(at: 3).location != NSNotFound {
                    let fs = ns.substring(with: m.range(at: 3))
                    let v = Double(fs) ?? 0
                    frac = fs.count == 3 ? v / 1000.0 : v / 100.0
                }
                let nextTime = max(0.0, minVal * 60.0 + secVal + frac + deltaSeconds)
                let replacement = formatLrcTimestamp(nextTime)
                if let range = Range(m.range, in: mutable) {
                    mutable.replaceSubrange(range, with: replacement)
                }
            }
            return mutable
        }
        return shifted.joined(separator: "\n")
    }

    static func sortLinesByTimestamp(in text: String) -> String {
        guard let regex = timestampRegex else { return text }
        var metaLines = [String]()
        var timedLines = [(Double, Int, String)]()
        var untimedLines = [String]()

        for (idx, raw) in text.components(separatedBy: .newlines).enumerated() {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            let ns = trimmed as NSString
            if let m = regex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)) {
                let minVal = Double(ns.substring(with: m.range(at: 1))) ?? 0
                let secVal = Double(ns.substring(with: m.range(at: 2))) ?? 0
                var frac = 0.0
                if m.range(at: 3).location != NSNotFound {
                    let fs = ns.substring(with: m.range(at: 3))
                    let v = Double(fs) ?? 0
                    frac = fs.count == 3 ? v / 1000.0 : v / 100.0
                }
                timedLines.append((minVal * 60.0 + secVal + frac, idx, trimmed))
            } else if trimmed.hasPrefix("[") && trimmed.hasSuffix("]") {
                metaLines.append(trimmed)
            } else {
                untimedLines.append(trimmed)
            }
        }

        let sortedTimed = timedLines.sorted {
            if abs($0.0 - $1.0) > 0.0001 { return $0.0 < $1.0 }
            return $0.1 < $1.1
        }.map { $0.2 }

        return (metaLines + sortedTimed + untimedLines).joined(separator: "\n")
    }

    static func stripTimestamps(in text: String) -> String {
        let strippedLrc = text.replacingOccurrences(
            of: #"\[\d{1,3}:\d{2}(?:[\.:]\d{1,3})?\]"#,
            with: "",
            options: .regularExpression
        )
        let strippedWord = strippedLrc.replacingOccurrences(
            of: #"<\d{1,3}:\d{2}(?:[\.:]\d{1,3})?>"#,
            with: "",
            options: .regularExpression
        )
        return strippedWord
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .joined(separator: "\n")
    }

    static func interpolateWordTiming(in lrc: String) -> String {
        let parsed = LyricParser.parse(lrcContent: lrc)
        guard !parsed.isEmpty else { return lrc }
        var outputLines = [String]()
        for i in parsed.indices {
            let line = parsed[i]
            let start = line.timeSeconds
            let nextStart = (i + 1 < parsed.count) ? max(start + 0.4, parsed[i + 1].timeSeconds) : (start + 3.5)
            let duration = min(max(nextStart - start, 0.4), 10.0)
            let cleanText = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanText.isEmpty else { continue }

            let tokens = tokenizeForKaraoke(cleanText)
            let count = max(1, tokens.count)
            let step = duration / Double(count)
            var wordString = ""
            for (tIdx, tok) in tokens.enumerated() {
                let wt = start + step * Double(tIdx)
                let mins = Int(wt) / 60
                let secs = wt - Double(mins * 60)
                wordString += String(format: "<%02d:%05.2f>%@", mins, secs, tok)
            }
            outputLines.append("\(formatLrcTimestamp(start))\(wordString)")
        }
        return outputLines.joined(separator: "\n")
    }

    private static func tokenizeForKaraoke(_ text: String) -> [String] {
        // Split English words with trailing space, or individual CJK characters
        var tokens = [String]()
        var asciiBuffer = ""
        for ch in text {
            if ch.isASCII && !ch.isWhitespace {
                asciiBuffer.append(ch)
            } else if ch.isWhitespace {
                if !asciiBuffer.isEmpty {
                    tokens.append(asciiBuffer + " ")
                    asciiBuffer = ""
                } else if let last = tokens.last {
                    tokens[tokens.count - 1] = last + " "
                }
            } else {
                if !asciiBuffer.isEmpty {
                    tokens.append(asciiBuffer)
                    asciiBuffer = ""
                }
                tokens.append(String(ch))
            }
        }
        if !asciiBuffer.isEmpty {
            tokens.append(asciiBuffer)
        }
        return tokens
    }

    static func convertChinese(_ text: String, toTraditional: Bool) -> String {
        guard !text.isEmpty else { return text }
        let mutable = NSMutableString(string: text)
        let transformId = (toTraditional ? "Hans-Hant" : "Hant-Hans") as CFString
        CFStringTransform(mutable, nil, transformId, false)
        return mutable as String
    }

    static func exportLyrics(_ lrc: String, format: LyricsExportFormat) -> String {
        switch format {
        case .lrc:
            return lrc
        case .txt:
            return stripTimestamps(in: lrc)
        case .srt:
            let items = LyricParser.parseAny(content: lrc)
            guard !items.isEmpty else { return stripTimestamps(in: lrc) }
            var blocks = [String]()
            for i in items.indices {
                let start = items[i].timeSeconds
                let end = (i + 1 < items.count) ? max(start + 0.3, items[i + 1].timeSeconds - 0.05) : (start + 4.0)
                var text = items[i].text
                if let tr = items[i].translation, !tr.isEmpty {
                    text += "\n" + tr
                }
                blocks.append("\(i + 1)\n\(formatSrtTime(start)) --> \(formatSrtTime(end))\n\(text)")
            }
            return blocks.joined(separator: "\n\n")
        case .ttml:
            let items = LyricParser.parseAny(content: lrc)
            var bodyLines = [String]()
            for i in items.indices {
                let begin = formatTtmlTime(items[i].timeSeconds)
                let endVal = (i + 1 < items.count) ? max(items[i].timeSeconds + 0.3, items[i + 1].timeSeconds) : (items[i].timeSeconds + 4.0)
                let end = formatTtmlTime(endVal)
                let escaped = escapeXml(items[i].text)
                bodyLines.append("      <p begin=\"\(begin)\" end=\"\(end)\">\(escaped)</p>")
            }
            return """
            <?xml version="1.0" encoding="UTF-8"?>
            <tt xmlns="http://www.w3.org/ns/ttml" xml:lang="zh-Hans">
              <body>
                <div>
            \(bodyLines.joined(separator: "\n"))
                </div>
              </body>
            </tt>
            """
        }
    }

    static func importLyrics(content: String, filenameExtension: String) -> String {
        let ext = filenameExtension.lowercased()
        if ext == "srt" {
            return convertSrtToLrc(content)
        } else if ext == "ttml" || ext == "xml" {
            return convertTtmlToLrc(content)
        }
        return content
    }

    private static func convertSrtToLrc(_ srt: String) -> String {
        let normalized = srt.replacingOccurrences(of: "\r\n", with: "\n")
        let blocks = normalized.components(separatedBy: "\n\n")
        let timeRegex = try? NSRegularExpression(pattern: #"(\d{2}):(\d{2}):(\d{2})[,\.](\d{3})\s*-->"#)
        var out = [String]()
        for block in blocks {
            let lines = block.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard lines.count >= 2 else { continue }
            var timeSec: Double?
            var textStartIdx = 0
            for (idx, line) in lines.enumerated() {
                let ns = line as NSString
                if let m = timeRegex?.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                    let h = Double(ns.substring(with: m.range(at: 1))) ?? 0
                    let minV = Double(ns.substring(with: m.range(at: 2))) ?? 0
                    let s = Double(ns.substring(with: m.range(at: 3))) ?? 0
                    let ms = Double(ns.substring(with: m.range(at: 4))) ?? 0
                    timeSec = h * 3600 + minV * 60 + s + ms / 1000.0
                    textStartIdx = idx + 1
                    break
                }
            }
            if let t = timeSec, textStartIdx < lines.count {
                let lyricText = lines[textStartIdx...].joined(separator: " ")
                out.append("\(formatLrcTimestamp(t))\(lyricText)")
            }
        }
        return out.isEmpty ? srt : out.joined(separator: "\n")
    }

    private static func convertTtmlToLrc(_ ttml: String) -> String {
        guard let pRegex = try? NSRegularExpression(pattern: #"<p[^>]*begin="([^"]+)"[^>]*>(.*?)</p>"#, options: [.dotMatchesLineSeparators]) else {
            return ttml
        }
        let ns = ttml as NSString
        let matches = pRegex.matches(in: ttml, range: NSRange(location: 0, length: ns.length))
        var out = [String]()
        for m in matches {
            let beginStr = ns.substring(with: m.range(at: 1))
            let rawInner = ns.substring(with: m.range(at: 2))
            let cleanInner = rawInner
                .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: "&amp;", with: "&")
                .replacingOccurrences(of: "&lt;", with: "<")
                .replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&quot;", with: "\"")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanInner.isEmpty {
                let sec = parseTtmlTimestamp(beginStr)
                out.append("\(formatLrcTimestamp(sec))\(cleanInner)")
            }
        }
        return out.isEmpty ? ttml : out.joined(separator: "\n")
    }

    private static func parseTtmlTimestamp(_ str: String) -> Double {
        if str.hasSuffix("s"), let v = Double(str.dropLast()) {
            return max(0, v)
        }
        let parts = str.split(separator: ":").compactMap { Double($0) }
        if parts.count == 3 {
            return parts[0] * 3600 + parts[1] * 60 + parts[2]
        } else if parts.count == 2 {
            return parts[0] * 60 + parts[1]
        }
        return Double(str) ?? 0
    }

    private static func formatSrtTime(_ seconds: Double) -> String {
        let clamped = max(0, seconds)
        let totalMs = Int((clamped * 1000.0).rounded())
        let h = totalMs / 3_600_000
        let m = (totalMs % 3_600_000) / 60_000
        let s = (totalMs % 60_000) / 1000
        let ms = totalMs % 1000
        return String(format: "%02d:%02d:%02d,%03d", h, m, s, ms)
    }

    private static func formatTtmlTime(_ seconds: Double) -> String {
        let clamped = max(0, seconds)
        let h = Int(clamped) / 3600
        let m = (Int(clamped) % 3600) / 60
        let s = clamped - Double(h * 3600 + m * 60)
        return String(format: "%02d:%02d:%06.3f", h, m, s)
    }

    private static func escapeXml(_ str: String) -> String {
        str.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

// MARK: - Local Tag Metadata Service

@MainActor
final class LocalTagMetadataService: ObservableObject {
    @Published var drafts: [TrackTagDraft] = []
    @Published private(set) var baselines: [String: TrackTagDraft] = [:]
    @Published private(set) var undoCount: Int = 0
    @Published private(set) var redoCount: Int = 0
    @Published var savedActionGroups: [WorkbenchActionGroup] = []
    @Published var isBusy: Bool = false
    @Published var lastStatusMessage: String = ""

    private var undoStack: [[TrackTagDraft]] = []
    private var redoStack: [[TrackTagDraft]] = []
    private let maxUndoSteps = 20
    private let actionGroupsDefaultsKey = "com.furinaplayer.workbench.actionGroups.v1"

    init() {
        loadSavedActionGroups()
    }

    // MARK: - Loading & Undo/Redo History

    func loadTracks(_ tracks: [TrackItem]) async {
        isBusy = true
        defer { isBusy = false }

        let loaded = await Task.detached(priority: .userInitiated) {
            tracks.map { track -> TrackTagDraft in
                let ext = Self.readExtendedTagsSync(url: track.fileURL)
                var draft = TrackTagDraft.from(track: track, extended: ext)
                if draft.artworkData == nil {
                    draft.artworkData = SettingsStore.shared.loadCachedArtwork(for: track.id)
                }
                if draft.lyricsText.isEmpty {
                    let sidecar = Self.readSidecarLyricsText(near: track.fileURL)
                    if !sidecar.isEmpty {
                        draft.lyricsText = sidecar
                    } else if let cached = SettingsStore.shared.loadCachedLyrics(for: track.id), !cached.isEmpty {
                        draft.lyricsText = cached.map {
                            "\(LyricsWorkbenchHelper.formatLrcTimestamp($0.timeSeconds))\($0.text)"
                        }.joined(separator: "\n")
                    }
                }
                return draft
            }
        }.value

        drafts = loaded
        baselines = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
        undoStack.removeAll()
        redoStack.removeAll()
        syncHistoryCounts()
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    func recordSnapshotForUndo() {
        undoStack.append(drafts)
        if undoStack.count > maxUndoSteps {
            undoStack.removeFirst(undoStack.count - maxUndoSteps)
        }
        redoStack.removeAll()
        syncHistoryCounts()
    }

    func undo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(drafts)
        drafts = prev
        syncHistoryCounts()
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(drafts)
        drafts = next
        syncHistoryCounts()
    }

    func discardAllChanges() {
        recordSnapshotForUndo()
        drafts = drafts.map { baselines[$0.id] ?? $0 }
    }

    private func syncHistoryCounts() {
        undoCount = undoStack.count
        redoCount = redoStack.count
    }

    // MARK: - Inline & Batch Editing + Diffing

    func updateField(trackId: String, field: TagFieldKey, value: String) {
        guard let idx = drafts.firstIndex(where: { $0.id == trackId }) else { return }
        if field.value(in: drafts[idx]) == value { return }
        recordSnapshotForUndo()
        field.setValue(value, on: &drafts[idx])
    }

    func batchSetField(trackIds: Set<String>, field: TagFieldKey, value: String) {
        guard !trackIds.isEmpty else { return }
        recordSnapshotForUndo()
        for idx in drafts.indices where trackIds.contains(drafts[idx].id) {
            field.setValue(value, on: &drafts[idx])
        }
    }

    func updateLyrics(trackId: String, lrcText: String) {
        guard let idx = drafts.firstIndex(where: { $0.id == trackId }) else { return }
        if drafts[idx].lyricsText == lrcText { return }
        recordSnapshotForUndo()
        drafts[idx].lyricsText = lrcText
        drafts[idx].lyricsModified = true
    }

    func updateArtwork(trackId: String, artworkData: Data?) {
        guard let idx = drafts.firstIndex(where: { $0.id == trackId }) else { return }
        recordSnapshotForUndo()
        drafts[idx].artworkData = artworkData
        drafts[idx].artworkModified = true
    }

    func batchUpdateArtwork(trackIds: Set<String>, artworkData: Data?) {
        guard !trackIds.isEmpty else { return }
        recordSnapshotForUndo()
        for idx in drafts.indices where trackIds.contains(drafts[idx].id) {
            drafts[idx].artworkData = artworkData
            drafts[idx].artworkModified = true
        }
    }

    func computeDiffs() -> [TagFieldDiffSummary] {
        drafts.compactMap { draft in
            guard let base = baselines[draft.id] else { return nil }
            let changed = draft.diffFields(against: base)
            let lyricsChanged = draft.lyricsModified || draft.lyricsText != base.lyricsText
            let artChanged = draft.artworkModified
            guard !changed.isEmpty || lyricsChanged || artChanged else { return nil }
            return TagFieldDiffSummary(
                id: draft.id,
                trackTitle: draft.title,
                changedFields: changed,
                artworkChanged: artChanged,
                lyricsChanged: lyricsChanged
            )
        }
    }

    var dirtyDrafts: [TrackTagDraft] {
        drafts.filter { draft in
            guard let base = baselines[draft.id] else { return true }
            return draft.hasChanges(against: base)
        }
    }

    // MARK: - Batch Tools (Auto Numbering, Find/Replace, Case, Trim, Chinese, Action Groups)

    func autoNumberTracks(
        trackIds: [String],
        startAt: Int = 1,
        zeroPadDigits: Int = 2,
        writeTotalTracks: Bool = true
    ) {
        let idOrder = trackIds.filter { id in drafts.contains(where: { $0.id == id }) }
        guard !idOrder.isEmpty else { return }
        recordSnapshotForUndo()
        let total = idOrder.count
        for (offset, id) in idOrder.enumerated() {
            guard let idx = drafts.firstIndex(where: { $0.id == id }) else { continue }
            let num = startAt + offset
            let formatted = zeroPadDigits > 1 ? String(format: "%0\(zeroPadDigits)d", num) : "\(num)"
            drafts[idx].trackNumber = formatted
            if writeTotalTracks {
                drafts[idx].totalTracks = "\(total)"
            }
        }
    }

    func applyActionRule(_ rule: WorkbenchActionRule, to trackIds: Set<String>) {
        guard !trackIds.isEmpty else { return }
        recordSnapshotForUndo()
        let targetFields: [TagFieldKey] = rule.field.map { [$0] } ?? [
            .title, .artist, .album, .albumArtist, .genre, .composer, .lyricist, .comment
        ]
        for idx in drafts.indices where trackIds.contains(drafts[idx].id) {
            for field in targetFields {
                let current = field.value(in: drafts[idx])
                let updated = applyRuleToString(current, rule: rule)
                if updated != current {
                    field.setValue(updated, on: &drafts[idx])
                }
            }
        }
    }

    func applyActionGroup(_ group: WorkbenchActionGroup, to trackIds: Set<String>) {
        guard !trackIds.isEmpty, !group.rules.isEmpty else { return }
        recordSnapshotForUndo()
        for rule in group.rules {
            let targetFields: [TagFieldKey] = rule.field.map { [$0] } ?? [
                .title, .artist, .album, .albumArtist, .genre, .composer, .lyricist, .comment
            ]
            for idx in drafts.indices where trackIds.contains(drafts[idx].id) {
                for field in targetFields {
                    let current = field.value(in: drafts[idx])
                    let updated = applyRuleToString(current, rule: rule)
                    if updated != current {
                        field.setValue(updated, on: &drafts[idx])
                    }
                }
            }
        }
    }

    func saveActionGroup(_ group: WorkbenchActionGroup) {
        if let idx = savedActionGroups.firstIndex(where: { $0.id == group.id }) {
            savedActionGroups[idx] = group
        } else {
            savedActionGroups.append(group)
        }
        persistSavedActionGroups()
    }

    func deleteActionGroup(id: String) {
        savedActionGroups.removeAll { $0.id == id }
        persistSavedActionGroups()
    }

    private func loadSavedActionGroups() {
        guard let data = UserDefaults.standard.data(forKey: actionGroupsDefaultsKey),
              let decoded = try? JSONDecoder().decode([WorkbenchActionGroup].self, from: data) else {
            savedActionGroups = []
            return
        }
        savedActionGroups = decoded
    }

    private func persistSavedActionGroups() {
        if let data = try? JSONEncoder().encode(savedActionGroups) {
            UserDefaults.standard.set(data, forKey: actionGroupsDefaultsKey)
        }
    }

    private func applyRuleToString(_ input: String, rule: WorkbenchActionRule) -> String {
        switch rule.kind {
        case .findReplace:
            guard !rule.findText.isEmpty else { return input }
            if rule.useRegex {
                let opts: NSRegularExpression.Options = rule.caseSensitive ? [] : [.caseInsensitive]
                guard let regex = try? NSRegularExpression(pattern: rule.findText, options: opts) else { return input }
                return regex.stringByReplacingMatches(
                    in: input,
                    range: NSRange(location: 0, length: (input as NSString).length),
                    withTemplate: rule.replaceText
                )
            } else {
                let opts: String.CompareOptions = rule.caseSensitive ? [] : [.caseInsensitive]
                return input.replacingOccurrences(of: rule.findText, with: rule.replaceText, options: opts)
            }

        case .caseTransform:
            switch rule.caseMode {
            case .uppercase: return input.uppercased()
            case .lowercase: return input.lowercased()
            case .titleCase: return input.localizedCapitalized
            case .sentenceCase:
                let lower = input.lowercased()
                guard let first = lower.first else { return lower }
                return String(first).uppercased() + lower.dropFirst()
            }

        case .trimWhitespace:
            let collapsed = input.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            return collapsed.trimmingCharacters(in: .whitespacesAndNewlines)

        case .convertChinese:
            return LyricsWorkbenchHelper.convertChinese(input, toTraditional: rule.toTraditional)

        case .setValue:
            return rule.fixedValue
        }
    }

    // MARK: - Filename <-> Tag Extraction & Rename Preview

    static func extractTagsFromFilename(fileURL: URL, pattern: String) -> [TagFieldKey: String] {
        let stem = fileURL.deletingPathExtension().lastPathComponent
        let tokenMap: [(String, TagFieldKey)] = [
            ("%track%", .trackNumber),
            ("%disc%", .discNumber),
            ("%artist%", .artist),
            ("%albumartist%", .albumArtist),
            ("%album%", .album),
            ("%title%", .title),
            ("%year%", .year),
            ("%genre%", .genre)
        ]

        var regexPattern = NSRegularExpression.escapedPattern(for: pattern)
        var capturedKeys = [TagFieldKey]()

        // Replace escaped tokens in order of occurrence in pattern
        var tokenPositions: [(Range<String.Index>, String, TagFieldKey)] = []
        for (token, key) in tokenMap {
            var cur = pattern.startIndex
            while cur < pattern.endIndex, let found = pattern.range(of: token, range: cur..<pattern.endIndex) {
                tokenPositions.append((found, token, key))
                cur = found.upperBound
            }
        }
        tokenPositions.sort { $0.0.lowerBound < $1.0.lowerBound }
        for item in tokenPositions {
            capturedKeys.append(item.2)
        }

        for (token, key) in tokenMap {
            let escapedToken = NSRegularExpression.escapedPattern(for: token)
            let captureGroup = (key == .trackNumber || key == .discNumber || key == .year) ? "([0-9]+)" : "(.+?)"
            regexPattern = regexPattern.replacingOccurrences(of: escapedToken, with: captureGroup)
        }
        regexPattern = "^" + regexPattern + "$"

        guard let regex = try? NSRegularExpression(pattern: regexPattern),
              let match = regex.firstMatch(in: stem, range: NSRange(location: 0, length: (stem as NSString).length)) else {
            return [:]
        }

        var result = [TagFieldKey: String]()
        let nsStem = stem as NSString
        for (idx, key) in capturedKeys.enumerated() {
            let groupIdx = idx + 1
            guard groupIdx < match.numberOfRanges else { continue }
            let range = match.range(at: groupIdx)
            if range.location != NSNotFound {
                let val = nsStem.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
                if !val.isEmpty {
                    result[key] = val
                }
            }
        }
        return result
    }

    func applyFilenameToTags(trackIds: Set<String>, pattern: String) {
        guard !trackIds.isEmpty else { return }
        recordSnapshotForUndo()
        for idx in drafts.indices where trackIds.contains(drafts[idx].id) {
            let extracted = Self.extractTagsFromFilename(fileURL: drafts[idx].fileURL, pattern: pattern)
            for (field, val) in extracted {
                field.setValue(val, on: &drafts[idx])
            }
        }
    }

    func previewRenameFilenames(trackIds: Set<String>, pattern: String) -> [FilenameRenamePreviewItem] {
        var usedPaths = Set<String>()
        var items = [FilenameRenamePreviewItem]()
        for draft in drafts where trackIds.contains(draft.id) {
            let ext = draft.fileURL.pathExtension
            let dir = draft.fileURL.deletingLastPathComponent()
            let renderedStem = renderPattern(pattern, with: draft)
            let safeStem = sanitizeFilename(renderedStem.isEmpty ? draft.title : renderedStem)
            let filename = ext.isEmpty ? safeStem : "\(safeStem).\(ext)"
            let targetURL = dir.appendingPathComponent(filename)
            let isConflict = usedPaths.contains(targetURL.path.lowercased()) ||
                (targetURL.path != draft.filePath && FileManager.default.fileExists(atPath: targetURL.path))
            usedPaths.insert(targetURL.path.lowercased())
            items.append(FilenameRenamePreviewItem(
                id: draft.id,
                originalPath: draft.filePath,
                proposedFilename: filename,
                proposedPath: targetURL.path,
                conflict: isConflict
            ))
        }
        return items
    }

    func executeFilenameRenames(_ previews: [FilenameRenamePreviewItem]) -> [String: String] {
        var renamedPaths = [String: String]()
        for item in previews where !item.conflict && item.originalPath != item.proposedPath {
            let src = URL(fileURLWithPath: item.originalPath)
            let dst = URL(fileURLWithPath: item.proposedPath)
            do {
                try FileManager.default.moveItem(at: src, to: dst)
                renamedPaths[item.id] = item.proposedPath
            } catch {
                continue
            }
        }
        return renamedPaths
    }

    private func renderPattern(_ pattern: String, with draft: TrackTagDraft) -> String {
        var out = pattern
        let replacements: [(String, String)] = [
            ("%track%", draft.trackNumber.isEmpty ? "00" : draft.trackNumber),
            ("%disc%", draft.discNumber.isEmpty ? "1" : draft.discNumber),
            ("%artist%", draft.artist),
            ("%albumartist%", draft.albumArtist.isEmpty ? draft.artist : draft.albumArtist),
            ("%album%", draft.album),
            ("%title%", draft.title),
            ("%year%", draft.year),
            ("%genre%", draft.genre)
        ]
        for (tok, val) in replacements {
            out = out.replacingOccurrences(of: tok, with: val)
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func sanitizeFilename(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let parts = name.components(separatedBy: invalid)
        let joined = parts.joined(separator: "_").trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? "Untitled" : joined
    }

    // MARK: - Album Consistency & Missing Metadata Scanner

    func checkAlbumConsistency() -> [AlbumConsistencyIssue] {
        let grouped = Dictionary(grouping: drafts) {
            $0.album.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var issues = [AlbumConsistencyIssue]()

        for (albumName, tracks) in grouped {
            guard !albumName.isEmpty,
                  albumName != "Unknown Album",
                  albumName != "未知专辑",
                  tracks.count > 1 else { continue }

            let albumArtists = Set(tracks.map { $0.albumArtist.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
            if albumArtists.count > 1 {
                let joined = albumArtists.sorted().joined(separator: " / ")
                issues.append(AlbumConsistencyIssue(
                    id: "\(albumName)_aa",
                    albumName: albumName,
                    kind: .albumArtistMismatch,
                    description: Loc.t("专辑艺术家不一致: \(joined)", "Album artist mismatch: \(joined)"),
                    affectedTrackIds: tracks.map(\.id)
                ))
            }

            let years = Set(tracks.map { $0.year.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
            if years.count > 1 {
                let joined = years.sorted().joined(separator: ", ")
                issues.append(AlbumConsistencyIssue(
                    id: "\(albumName)_yr",
                    albumName: albumName,
                    kind: .yearMismatch,
                    description: Loc.t("发行年份不一致: \(joined)", "Release year mismatch: \(joined)"),
                    affectedTrackIds: tracks.map(\.id)
                ))
            }

            let genres = Set(tracks.map { $0.genre.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
            if genres.count > 1 {
                let joined = genres.sorted().joined(separator: ", ")
                issues.append(AlbumConsistencyIssue(
                    id: "\(albumName)_gn",
                    albumName: albumName,
                    kind: .genreMismatch,
                    description: Loc.t("流派标签不一致: \(joined)", "Genre mismatch: \(joined)"),
                    affectedTrackIds: tracks.map(\.id)
                ))
            }

            let totals = Set(tracks.map { $0.totalTracks.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
            if totals.count > 1 {
                let joined = totals.sorted().joined(separator: ", ")
                issues.append(AlbumConsistencyIssue(
                    id: "\(albumName)_tt",
                    albumName: albumName,
                    kind: .totalTracksMismatch,
                    description: Loc.t("总音轨数不一致: \(joined)", "Total tracks mismatch: \(joined)"),
                    affectedTrackIds: tracks.map(\.id)
                ))
            }

            var seenTrackKeys = [String: [String]]()
            var missingNums = [String]()
            for t in tracks {
                let rawNum = t.trackNumber.trimmingCharacters(in: .whitespacesAndNewlines)
                if rawNum.isEmpty {
                    missingNums.append(t.id)
                } else {
                    let disc = t.discNumber.trimmingCharacters(in: .whitespacesAndNewlines)
                    let key = "\(disc.isEmpty ? "1" : disc)-\(Int(rawNum) ?? 0)-\(rawNum)"
                    seenTrackKeys[key, default: []].append(t.id)
                }
            }
            let dupIds = seenTrackKeys.values.filter { $0.count > 1 }.flatMap { $0 }
            if !dupIds.isEmpty {
                issues.append(AlbumConsistencyIssue(
                    id: "\(albumName)_dup",
                    albumName: albumName,
                    kind: .duplicateTrackNumber,
                    description: Loc.t("存在重复的音轨编号（\(dupIds.count) 首）", "Duplicate track numbers (\(dupIds.count) tracks)"),
                    affectedTrackIds: dupIds
                ))
            }
            if !missingNums.isEmpty {
                issues.append(AlbumConsistencyIssue(
                    id: "\(albumName)_miss",
                    albumName: albumName,
                    kind: .missingTrackNumber,
                    description: Loc.t("缺少音轨编号（\(missingNums.count) 首）", "Missing track numbers (\(missingNums.count) tracks)"),
                    affectedTrackIds: missingNums
                ))
            }
        }
        return issues.sorted { $0.albumName < $1.albumName }
    }

    func scanMissingMetadata() -> MissingMetadataReport {
        var report = MissingMetadataReport()
        for draft in drafts {
            if draft.artworkData == nil {
                report.buckets[.missingCover, default: []].append(draft.id)
            }
            if draft.lyricsText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                report.buckets[.missingLyrics, default: []].append(draft.id)
            }
            if draft.genre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                report.buckets[.missingGenre, default: []].append(draft.id)
            }
            let alb = draft.album.trimmingCharacters(in: .whitespacesAndNewlines)
            if alb.isEmpty || alb == "Unknown Album" || alb == "未知专辑" {
                report.buckets[.missingAlbum, default: []].append(draft.id)
            }
            let art = draft.artist.trimmingCharacters(in: .whitespacesAndNewlines)
            if art.isEmpty || art == "Unknown Artist" || art == "未知艺术家" {
                report.buckets[.missingArtist, default: []].append(draft.id)
            }
            if draft.year.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                report.buckets[.missingYear, default: []].append(draft.id)
            }
            if draft.trackNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                report.buckets[.missingTrackNumber, default: []].append(draft.id)
            }
        }
        return report
    }

    // MARK: - CSV / TSV Import

    static func parseDelimitedMetadata(content: String, delimiter: Character? = nil) -> [[String: String]] {
        let lines = content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard lines.count >= 2 else { return [] }

        let chosenDelimiter: Character
        if let d = delimiter {
            chosenDelimiter = d
        } else {
            let tabCount = lines[0].filter { $0 == "\t" }.count
            let commaCount = lines[0].filter { $0 == "," }.count
            chosenDelimiter = tabCount >= commaCount && tabCount > 0 ? "\t" : ","
        }

        let headers = parseDelimitedRow(lines[0], delimiter: chosenDelimiter)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        var rows = [[String: String]]()
        for line in lines.dropFirst() {
            let cols = parseDelimitedRow(line, delimiter: chosenDelimiter)
            var dict = [String: String]()
            for (idx, header) in headers.enumerated() where idx < cols.count && !header.isEmpty {
                dict[header] = cols[idx].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if !dict.isEmpty {
                rows.append(dict)
            }
        }
        return rows
    }

    func applyCsvRows(_ rows: [[String: String]]) -> Int {
        guard !rows.isEmpty else { return 0 }
        recordSnapshotForUndo()
        var matchedCount = 0

        for row in rows {
            let targetIndex: Int?
            if let path = row["filepath"] ?? row["file_path"] ?? row["path"], !path.isEmpty {
                targetIndex = drafts.firstIndex { $0.filePath == path || $0.fileURL.lastPathComponent == URL(fileURLWithPath: path).lastPathComponent }
            } else if let filename = row["filename"], !filename.isEmpty {
                targetIndex = drafts.firstIndex { $0.fileURL.lastPathComponent == filename || $0.fileURL.deletingPathExtension().lastPathComponent == filename }
            } else if let title = row["title"], !title.isEmpty {
                targetIndex = drafts.firstIndex { $0.title.caseInsensitiveCompare(title) == .orderedSame }
            } else {
                targetIndex = nil
            }
            guard let idx = targetIndex else { continue }
            matchedCount += 1

            let headerMapping: [(String, TagFieldKey)] = [
                ("title", .title),
                ("artist", .artist),
                ("album", .album),
                ("albumartist", .albumArtist),
                ("album_artist", .albumArtist),
                ("year", .year),
                ("genre", .genre),
                ("track", .trackNumber),
                ("tracknumber", .trackNumber),
                ("totaltracks", .totalTracks),
                ("disc", .discNumber),
                ("discnumber", .discNumber),
                ("totaldiscs", .totalDiscs),
                ("composer", .composer),
                ("lyricist", .lyricist),
                ("bpm", .bpm),
                ("comment", .comment)
            ]
            for (colKey, field) in headerMapping {
                if let val = row[colKey], !val.isEmpty {
                    field.setValue(val, on: &drafts[idx])
                }
            }
        }
        return matchedCount
    }

    private static func parseDelimitedRow(_ line: String, delimiter: Character) -> [String] {
        var result = [String]()
        var current = ""
        var inQuotes = false
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "\"" {
                if inQuotes && i + 1 < chars.count && chars[i + 1] == "\"" {
                    current.append("\"")
                    i += 1
                } else {
                    inQuotes.toggle()
                }
            } else if ch == delimiter && !inQuotes {
                result.append(current)
                current = ""
            } else {
                current.append(ch)
            }
            i += 1
        }
        result.append(current)
        return result
    }

    // MARK: - Atomic Disk Save (FFmpeg Lossless Mux + Sidecar/Cache Fallback)

    func saveDirtyDraftsToDisk(playingTrackIds: Set<String> = []) async -> WorkbenchSaveResult {
        let targets = dirtyDrafts
        guard !targets.isEmpty else {
            return WorkbenchSaveResult(statusMessage: Loc.t("没有待保存的标签修改。", "No pending tag changes to save."))
        }

        isBusy = true
        defer { isBusy = false }

        let baselineCopy = baselines
        let ffmpegPath = NcmDecryptor.locateFfmpeg()

        let result: WorkbenchSaveResult = await Task.detached(priority: .userInitiated) {
            var out = WorkbenchSaveResult()
            for draft in targets {
                let isPlaying = playingTrackIds.contains(draft.id)
                let base = baselineCopy[draft.id]
                let lyricsChanged = draft.lyricsModified || (base?.lyricsText != draft.lyricsText)

                // Always allow safe sidecar .lrc / artwork cache updates even if track is playing
                if lyricsChanged {
                    Self.writeSidecarAndCacheLyrics(draft: draft)
                }
                if draft.artworkModified, let art = draft.artworkData, !art.isEmpty {
                    SettingsStore.shared.saveCachedArtwork(art, for: draft.id)
                }

                if isPlaying {
                    out.skippedPlayingTrackIds.append(draft.id)
                    out.updatedTracks.append(Self.toTrackItem(draft))
                    continue
                }

                if let ffmpeg = ffmpegPath, FileManager.default.fileExists(atPath: draft.filePath) {
                    let ok = Self.atomicFfmpegMux(draft: draft, ffmpegPath: ffmpeg)
                    if ok {
                        out.savedTrackIds.append(draft.id)
                        out.updatedTracks.append(Self.toTrackItem(draft))
                    } else {
                        out.failedTrackIds.append(draft.id)
                    }
                } else {
                    // No ffmpeg installed: lyrics sidecar & cache updated; record metadata in returned TrackItem
                    if lyricsChanged || draft.artworkModified {
                        out.savedTrackIds.append(draft.id)
                        out.updatedTracks.append(Self.toTrackItem(draft))
                    } else {
                        out.failedTrackIds.append(draft.id)
                    }
                }
            }

            if ffmpegPath == nil && !out.failedTrackIds.isEmpty {
                out.statusMessage = Loc.t(
                    "未检测到 ffmpeg，无法内嵌写入音频文件标签（已更新歌词与缓存）。",
                    "ffmpeg not found; unable to embed tags into audio files (lyrics and cache updated)."
                )
            } else if !out.skippedPlayingTrackIds.isEmpty {
                out.statusMessage = Loc.t(
                    "已保存 \(out.savedTrackIds.count) 首，跳过 \(out.skippedPlayingTrackIds.count) 首正在播放的曲目。",
                    "Saved \(out.savedTrackIds.count) tracks; skipped \(out.skippedPlayingTrackIds.count) currently playing tracks."
                )
            } else {
                out.statusMessage = Loc.t(
                    "已写入磁盘 \(out.savedTrackIds.count) 首曲目，失败 \(out.failedTrackIds.count) 首。",
                    "Wrote \(out.savedTrackIds.count) tracks to disk; \(out.failedTrackIds.count) failed."
                )
            }
            return out
        }.value

        // Refresh baselines for saved items
        for idx in drafts.indices {
            if result.savedTrackIds.contains(drafts[idx].id) {
                drafts[idx].artworkModified = false
                drafts[idx].lyricsModified = false
                baselines[drafts[idx].id] = drafts[idx]
            }
        }
        lastStatusMessage = result.statusMessage
        return result
    }

    private nonisolated static func toTrackItem(_ draft: TrackTagDraft) -> TrackItem {
        TrackItem(
            id: draft.id,
            filePath: draft.filePath,
            title: draft.title.isEmpty ? draft.fileURL.deletingPathExtension().lastPathComponent : draft.title,
            artist: draft.artist.isEmpty ? "Unknown Artist" : draft.artist,
            album: draft.album.isEmpty ? "Unknown Album" : draft.album,
            durationSeconds: draft.durationSeconds,
            sampleRate: draft.sampleRate,
            format: draft.format,
            artworkData: draft.artworkData
        )
    }

    private nonisolated static func writeSidecarAndCacheLyrics(draft: TrackTagDraft) {
        let trimmed = draft.lyricsText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let lrcURL = draft.fileURL.deletingPathExtension().appendingPathExtension("lrc")
        try? trimmed.write(to: lrcURL, atomically: true, encoding: .utf8)
        let parsed = LyricParser.parseAny(content: trimmed)
        if !parsed.isEmpty {
            SettingsStore.shared.saveCachedLyrics(parsed, for: draft.id)
        }
    }

    private nonisolated static func atomicFfmpegMux(draft: TrackTagDraft, ffmpegPath: String) -> Bool {
        let srcURL = draft.fileURL
        let ext = srcURL.pathExtension.lowercased()
        let dir = srcURL.deletingLastPathComponent()
        let tempURL = dir.appendingPathComponent(".furina_tag_tmp_\(UUID().uuidString).\(ext)")
        var tempArtURL: URL?

        defer {
            try? FileManager.default.removeItem(at: tempURL)
            if let artURL = tempArtURL {
                try? FileManager.default.removeItem(at: artURL)
            }
        }

        let supportsEmbeddedArtwork = ["mp3", "flac", "m4a", "mp4", "alac", "aac"].contains(ext)
        var args = ["-y", "-hide_banner", "-loglevel", "error", "-i", srcURL.path]

        if draft.artworkModified, supportsEmbeddedArtwork, let artData = draft.artworkData, !artData.isEmpty {
            let isPng = artData.starts(with: [0x89, 0x50, 0x4E, 0x47])
            let artExt = isPng ? "png" : "jpg"
            let artTmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("furina_art_\(UUID().uuidString).\(artExt)")
            if (try? artData.write(to: artTmp, options: .atomic)) != nil {
                tempArtURL = artTmp
                args += ["-i", artTmp.path]
                args += ["-map", "0:a", "-map", "1:0", "-c", "copy", "-disposition:v:0", "attached_pic"]
            } else {
                args += ["-map", "0", "-c", "copy"]
            }
        } else if draft.artworkModified, draft.artworkData == nil {
            // Strip existing video/artwork stream
            args += ["-map", "0:a", "-c", "copy"]
        } else {
            args += ["-map", "0", "-c", "copy"]
        }

        // Preserve stream copy and replace container metadata cleanly
        args += ["-map_metadata", "-1"]
        if ext == "mp3" {
            args += ["-id3v2_version", "3"]
        }

        func appendTag(_ key: String, _ value: String) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            args += ["-metadata", "\(key)=\(trimmed)"]
        }

        appendTag("title", draft.title)
        appendTag("artist", draft.artist)
        appendTag("album", draft.album)
        appendTag("album_artist", draft.albumArtist)
        appendTag("date", draft.year)
        appendTag("genre", draft.genre)
        if !draft.trackNumber.isEmpty {
            let trackTag = draft.totalTracks.isEmpty ? draft.trackNumber : "\(draft.trackNumber)/\(draft.totalTracks)"
            appendTag("track", trackTag)
        }
        if !draft.discNumber.isEmpty {
            let discTag = draft.totalDiscs.isEmpty ? draft.discNumber : "\(draft.discNumber)/\(draft.totalDiscs)"
            appendTag("disc", discTag)
        }
        appendTag("composer", draft.composer)
        appendTag("lyricist", draft.lyricist)
        appendTag("TBPM", draft.bpm)
        appendTag("comment", draft.comment)
        if !draft.lyricsText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            appendTag("lyrics", draft.lyricsText)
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
                srcURL,
                withItemAt: tempURL,
                backupItemName: nil,
                options: [.usingNewMetadataOnly]
            )
            return true
        } catch {
            return false
        }
    }

    // MARK: - Extended Tag Reading

    private nonisolated static func readSidecarLyricsText(near audioURL: URL) -> String {
        let candidates = [
            audioURL.deletingPathExtension().appendingPathExtension("lrc"),
            audioURL.deletingPathExtension().appendingPathExtension("txt")
        ]
        for url in candidates {
            if let data = try? Data(contentsOf: url), !data.isEmpty,
               let str = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) {
                return str
            }
        }
        return ""
    }

    nonisolated static func readExtendedTagsSync(url: URL) -> ExtendedAudioTags {
        var tags = ExtendedAudioTags()
        guard FileManager.default.fileExists(atPath: url.path) else { return tags }

        let ext = url.pathExtension.lowercased()
        if ext == "flac" {
            readFlacVorbisTags(url: url, into: &tags)
        }

        let asset = AVURLAsset(url: url)
        var allItems = asset.commonMetadata
        for fmt in [AVMetadataFormat.id3Metadata, AVMetadataFormat.iTunesMetadata] {
            allItems.append(contentsOf: asset.metadata(forFormat: fmt))
        }

        for item in allItems {
            let keyStr = (item.key as? String)?.lowercased() ?? ""
            let idStr = item.identifier?.rawValue.lowercased() ?? ""
            let val = item.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            if tags.artworkData == nil,
               item.commonKey == .commonKeyArtwork || idStr.contains("apic") || idStr.contains("covr") {
                if let d = item.dataValue, !d.isEmpty {
                    tags.artworkData = d
                } else if let dict = item.value as? [String: Any], let d = dict["data"] as? Data, !d.isEmpty {
                    tags.artworkData = d
                }
                continue
            }

            guard !val.isEmpty else { continue }
            if tags.title.isEmpty && (item.commonKey == .commonKeyTitle || idStr.contains("tit2")) {
                tags.title = val
            } else if tags.artist.isEmpty && (item.commonKey == .commonKeyArtist || idStr.contains("tpe1")) {
                tags.artist = val
            } else if tags.album.isEmpty && (item.commonKey == .commonKeyAlbumName || idStr.contains("talb")) {
                tags.album = val
            } else if tags.albumArtist.isEmpty && (idStr.contains("tpe2") || idStr.contains("aart") || keyStr == "tpe2" || keyStr == "aart") {
                tags.albumArtist = val
            } else if tags.year.isEmpty && (idStr.contains("tdrc") || idStr.contains("tyer") || idStr.contains("day") || keyStr == "tyer" || keyStr == "tdrc") {
                tags.year = String(val.prefix(4))
            } else if tags.genre.isEmpty && (idStr.contains("tcon") || idStr.contains("gen") || keyStr == "tcon") {
                tags.genre = val
            } else if tags.trackNumber.isEmpty && (idStr.contains("trck") || idStr.contains("trkn") || keyStr == "trck") {
                let parts = val.split(separator: "/")
                if let first = parts.first { tags.trackNumber = String(first) }
                if parts.count > 1, tags.totalTracks.isEmpty { tags.totalTracks = String(parts[1]) }
            } else if tags.discNumber.isEmpty && (idStr.contains("tpos") || idStr.contains("disk") || keyStr == "tpos") {
                let parts = val.split(separator: "/")
                if let first = parts.first { tags.discNumber = String(first) }
                if parts.count > 1, tags.totalDiscs.isEmpty { tags.totalDiscs = String(parts[1]) }
            } else if tags.composer.isEmpty && (idStr.contains("tcom") || idStr.contains("wrt") || keyStr == "tcom") {
                tags.composer = val
            } else if tags.lyricist.isEmpty && (idStr.contains("text") || keyStr == "text" || keyStr == "lyricist") {
                tags.lyricist = val
            } else if tags.bpm.isEmpty && (idStr.contains("tbpm") || idStr.contains("tmpo") || keyStr == "tbpm") {
                tags.bpm = val
            } else if tags.comment.isEmpty && (idStr.contains("comm") || idStr.contains("cmt") || keyStr == "comm") {
                tags.comment = val
            } else if tags.lyricsText.isEmpty && (idStr.contains("uslt") || idStr.contains("lyr") || keyStr == "uslt") {
                tags.lyricsText = val
            }
        }

        if tags.lyricsText.isEmpty, let embedded = AudioMetadataReader.extractEmbeddedLyrics(url: url) {
            tags.lyricsText = embedded
        }
        return tags
    }

    private nonisolated static func readFlacVorbisTags(url: URL, into tags: inout ExtendedAudioTags) {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? fh.close() }
        guard let magic = try? fh.read(upToCount: 4), magic == Data("fLaC".utf8) else { return }

        while true {
            guard let hdr = try? fh.read(upToCount: 4), hdr.count == 4 else { break }
            let isLast = (hdr[0] & 0x80) != 0
            let bType = hdr[0] & 0x7F
            let length = (Int(hdr[1]) << 16) | (Int(hdr[2]) << 8) | Int(hdr[3])
            if length < 0 || length > 32 * 1024 * 1024 { break }

            if bType == 4, let block = try? fh.read(upToCount: length) {
                var off = 0
                func readLE32() -> Int? {
                    guard off + 4 <= block.count else { return nil }
                    let v = Int(block[off]) | (Int(block[off + 1]) << 8) | (Int(block[off + 2]) << 16) | (Int(block[off + 3]) << 24)
                    off += 4
                    return v
                }
                if let vendorLen = readLE32(), vendorLen >= 0, off + vendorLen <= block.count {
                    off += vendorLen
                    if let count = readLE32(), count >= 0, count < 4096 {
                        for _ in 0..<count {
                            guard let slen = readLE32(), slen >= 0, off + slen <= block.count else { break }
                            let sdata = block.subdata(in: off..<(off + slen))
                            off += slen
                            if let str = String(data: sdata, encoding: .utf8),
                               let eq = str.firstIndex(of: "=") {
                                let key = str[..<eq].uppercased()
                                let val = String(str[str.index(after: eq)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !val.isEmpty else { continue }
                                switch key {
                                case "TITLE": if tags.title.isEmpty { tags.title = val }
                                case "ARTIST": tags.artist = tags.artist.isEmpty ? val : "\(tags.artist) / \(val)"
                                case "ALBUM": if tags.album.isEmpty { tags.album = val }
                                case "ALBUMARTIST", "ALBUM ARTIST": if tags.albumArtist.isEmpty { tags.albumArtist = val }
                                case "DATE", "YEAR": if tags.year.isEmpty { tags.year = String(val.prefix(4)) }
                                case "GENRE": if tags.genre.isEmpty { tags.genre = val }
                                case "TRACKNUMBER": if tags.trackNumber.isEmpty { tags.trackNumber = val }
                                case "TRACKTOTAL", "TOTALTRACKS": if tags.totalTracks.isEmpty { tags.totalTracks = val }
                                case "DISCNUMBER": if tags.discNumber.isEmpty { tags.discNumber = val }
                                case "DISCTOTAL", "TOTALDISCS": if tags.totalDiscs.isEmpty { tags.totalDiscs = val }
                                case "COMPOSER": if tags.composer.isEmpty { tags.composer = val }
                                case "LYRICIST": if tags.lyricist.isEmpty { tags.lyricist = val }
                                case "BPM", "TEMPO": if tags.bpm.isEmpty { tags.bpm = val }
                                case "COMMENT", "DESCRIPTION": if tags.comment.isEmpty { tags.comment = val }
                                case "LYRICS", "UNSYNCEDLYRICS": if tags.lyricsText.isEmpty { tags.lyricsText = val }
                                default: break
                                }
                            }
                        }
                    }
                }
            } else {
                let cur = fh.offsetInFile
                try? fh.seek(toOffset: cur + UInt64(length))
            }
            if isLast { break }
        }
    }
}
