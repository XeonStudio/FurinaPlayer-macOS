import Foundation

struct LyricLineItem: Identifiable, Hashable {
    let id = UUID()
    let timeSeconds: Double
    let text: String
    var translation: String?
}

enum LyricParser {
    static func loadSidecarLyrics(for audioURL: URL) -> [LyricLineItem] {
        let lrcURL = audioURL.deletingPathExtension().appendingPathExtension("lrc")
        guard let content = try? String(contentsOf: lrcURL, encoding: .utf8) else {
            return []
        }
        return parse(lrcContent: content)
    }

    static func parse(lrcContent: String) -> [LyricLineItem] {
        var rawPairs: [(Double, String)] = []
        let lines = lrcContent.components(separatedBy: .newlines)
        let pattern = #"\[(\d{1,2}):(\d{2})(?:[\.:](\d{1,3}))?\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

        for line in lines {
            let nsLine = line as NSString
            let matches = regex.matches(in: line, range: NSRange(location: 0, length: nsLine.length))
            guard let lastMatch = matches.last else { continue }
            let lyricText = nsLine.substring(from: lastMatch.range.location + lastMatch.range.length)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if lyricText.isEmpty { continue }

            for m in matches {
                let minStr = nsLine.substring(with: m.range(at: 1))
                let secStr = nsLine.substring(with: m.range(at: 2))
                var frac = 0.0
                if m.range(at: 3).location != NSNotFound {
                    let fracStr = nsLine.substring(with: m.range(at: 3))
                    let val = Double(fracStr) ?? 0.0
                    frac = fracStr.count == 3 ? val / 1000.0 : val / 100.0
                }
                let time = (Double(minStr) ?? 0.0) * 60.0 + (Double(secStr) ?? 0.0) + frac
                rawPairs.append((time, lyricText))
            }
        }

        let sorted = rawPairs.sorted { $0.0 < $1.0 }
        var merged: [LyricLineItem] = []
        for (time, text) in sorted {
            if let last = merged.last, abs(last.timeSeconds - time) < 0.05 {
                var updated = merged.removeLast()
                updated.translation = text
                merged.append(updated)
            } else {
                merged.append(LyricLineItem(timeSeconds: time, text: text, translation: nil))
            }
        }
        return merged
    }

    static func activeIndex(in lyrics: [LyricLineItem], at time: Double) -> Int? {
        guard !lyrics.isEmpty else { return nil }
        var idx: Int?
        for (i, item) in lyrics.enumerated() {
            if item.timeSeconds <= time + 0.15 {
                idx = i
            } else {
                break
            }
        }
        return idx
    }
}
