import Foundation

struct LyricWordToken: Identifiable, Hashable, Codable {
    var id = UUID()
    let timeSeconds: Double
    let durationSeconds: Double
    let text: String
}

struct LyricLineItem: Identifiable, Hashable, Codable {
    var id = UUID()
    let timeSeconds: Double
    let text: String
    var translation: String? = nil
    var romaji: String? = nil
    var words: [LyricWordToken] = []
}

enum JapaneseRomajiConverter {
    /// Generates Romaji phonetics using Foundation's ICU CFStringTransform when Japanese Kana is detected.
    static func toRomaji(_ text: String) -> String? {
        let hasKana = text.unicodeScalars.contains { scalar in
            let v = scalar.value
            return (v >= 0x3040 && v <= 0x309F) || (v >= 0x30A0 && v <= 0x30FF)
        }
        guard hasKana else { return nil }
        let mutable = NSMutableString(string: text)
        CFStringTransform(mutable, nil, kCFStringTransformHiraganaKatakana, true)
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripCombiningMarks, false)
        let res = (mutable as String)
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return res.isEmpty ? nil : res
    }
}

enum LyricParser {
    static func loadSidecarLyrics(for audioURL: URL) -> [LyricLineItem] {
        return loadLyrics(for: audioURL)
    }

    /// Loads lyrics from sidecar `.lrc`/`.txt` files (UTF-8 / UTF-16 / GB18030) or embedded FLAC/ID3/M4A tags.
    static func loadLyrics(for audioURL: URL) -> [LyricLineItem] {
        if audioURL.isFileURL && FileManager.default.fileExists(atPath: audioURL.path) {
            let candidates = [
                audioURL.deletingPathExtension().appendingPathExtension("lrc"),
                audioURL.deletingPathExtension().appendingPathExtension("txt")
            ]
            let gbEncoding = String.Encoding(
                rawValue: CFStringConvertEncodingToNSStringEncoding(
                    CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
                )
            )
            let encodings: [String.Encoding] = [.utf8, .utf16, gbEncoding, .isoLatin1]

            for fileURL in candidates {
                if let data = try? Data(contentsOf: fileURL), !data.isEmpty {
                    for enc in encodings {
                        if let content = String(data: data, encoding: enc),
                           !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            let parsed = parseAny(content: content)
                            if !parsed.isEmpty { return parsed }
                        }
                    }
                }
            }

            if let embedded = AudioMetadataReader.extractEmbeddedLyrics(url: audioURL), !embedded.isEmpty {
                let parsed = parseAny(content: embedded)
                if !parsed.isEmpty { return parsed }
            }
        }
        return []
    }

    static func parseAny(content: String) -> [LyricLineItem] {
        let yrc = parseYrc(yrcContent: content)
        if !yrc.isEmpty { return yrc }
        let synced = parse(lrcContent: content)
        if !synced.isEmpty { return synced }
        let plainLines = content
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !($0.hasPrefix("[") && $0.hasSuffix("]")) }
        return plainLines.enumerated().map { idx, line in
            LyricLineItem(
                timeSeconds: Double(idx) * 0.001,
                text: line,
                translation: nil,
                romaji: JapaneseRomajiConverter.toRomaji(line),
                words: []
            )
        }
    }

    static func parse(lrcContent: String) -> [LyricLineItem] {
        var rawPairs: [(Double, String, [LyricWordToken])] = []
        let lines = lrcContent.components(separatedBy: .newlines)
        let pattern = #"\[(\d{1,2}):(\d{2})(?:[\.:](\d{1,3}))?\]"#
        let wordPattern = #"<(\d{1,2}):(\d{2})(?:[\.:](\d{1,3}))?>([^<\r\n]*)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let wordRegex = try? NSRegularExpression(pattern: wordPattern)

        for line in lines {
            let nsLine = line as NSString
            let matches = regex.matches(in: line, range: NSRange(location: 0, length: nsLine.length))
            guard let lastMatch = matches.last else { continue }
            let rawAfterTag = nsLine.substring(from: lastMatch.range.location + lastMatch.range.length)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if rawAfterTag.isEmpty { continue }

            // Check for enhanced LRC word tags <mm:ss.xxx>token
            var parsedWords: [LyricWordToken] = []
            var cleanText = rawAfterTag
            if let wr = wordRegex {
                let nsAfter = rawAfterTag as NSString
                let wMatches = wr.matches(in: rawAfterTag, range: NSRange(location: 0, length: nsAfter.length))
                if !wMatches.isEmpty {
                    var builtText = ""
                    var startsAndTexts: [(Double, String)] = []
                    for wm in wMatches {
                        let minVal = Double(nsAfter.substring(with: wm.range(at: 1))) ?? 0
                        let secVal = Double(nsAfter.substring(with: wm.range(at: 2))) ?? 0
                        var frac = 0.0
                        if wm.range(at: 3).location != NSNotFound {
                            let fs = nsAfter.substring(with: wm.range(at: 3))
                            let v = Double(fs) ?? 0
                            frac = fs.count == 3 ? v / 1000.0 : v / 100.0
                        }
                        let wTime = minVal * 60.0 + secVal + frac
                        let wText = nsAfter.substring(with: wm.range(at: 4))
                        builtText += wText
                        startsAndTexts.append((wTime, wText))
                    }
                    cleanText = builtText.trimmingCharacters(in: .whitespacesAndNewlines)
                    for i in startsAndTexts.indices {
                        let t0 = startsAndTexts[i].0
                        let t1 = (i + 1 < startsAndTexts.count) ? startsAndTexts[i + 1].0 : (t0 + 0.35)
                        parsedWords.append(LyricWordToken(timeSeconds: t0, durationSeconds: max(0.05, t1 - t0), text: startsAndTexts[i].1))
                    }
                }
            }
            if cleanText.isEmpty { continue }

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
                rawPairs.append((time, cleanText, parsedWords))
            }
        }

        let sorted = rawPairs.sorted { $0.0 < $1.0 }
        var merged: [LyricLineItem] = []
        for (time, text, words) in sorted {
            if let last = merged.last, abs(last.timeSeconds - time) < 0.05 {
                var updated = merged.removeLast()
                updated.translation = text
                merged.append(updated)
            } else {
                merged.append(LyricLineItem(
                    timeSeconds: time,
                    text: text,
                    translation: nil,
                    romaji: JapaneseRomajiConverter.toRomaji(text),
                    words: words
                ))
            }
        }
        return merged
    }

    /// Parses NetEase YRC verbatim karaoke format `[lineStartMs,lineDurMs](wordStartMs,wordDurMs,0)char`
    static func parseYrc(yrcContent: String) -> [LyricLineItem] {
        guard let lineRegex = try? NSRegularExpression(pattern: #"^\[(\d+),(\d+)\](.+)$"#),
              let wordRegex = try? NSRegularExpression(pattern: #"\((\d+),(\d+),\d+\)([^\(]*)"#) else { return [] }
        var out: [LyricLineItem] = []
        for rawLine in yrcContent.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed.hasPrefix("{") { continue }
            let nsLine = trimmed as NSString
            guard let lm = lineRegex.firstMatch(in: trimmed, range: NSRange(location: 0, length: nsLine.length)) else { continue }
            let startMs = Double(nsLine.substring(with: lm.range(at: 1))) ?? 0
            let body = nsLine.substring(with: lm.range(at: 3))
            let nsBody = body as NSString
            let wMatches = wordRegex.matches(in: body, range: NSRange(location: 0, length: nsBody.length))
            guard !wMatches.isEmpty else { continue }

            var fullText = ""
            var tokens: [LyricWordToken] = []
            for wm in wMatches {
                let wStart = (Double(nsBody.substring(with: wm.range(at: 1))) ?? 0) / 1000.0
                let wDur = max(0.04, (Double(nsBody.substring(with: wm.range(at: 2))) ?? 120) / 1000.0)
                let wTxt = nsBody.substring(with: wm.range(at: 3))
                fullText += wTxt
                tokens.append(LyricWordToken(timeSeconds: wStart, durationSeconds: wDur, text: wTxt))
            }
            let clean = fullText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { continue }
            out.append(LyricLineItem(
                timeSeconds: startMs / 1000.0,
                text: clean,
                translation: nil,
                romaji: JapaneseRomajiConverter.toRomaji(clean),
                words: tokens
            ))
        }
        return out.sorted { $0.timeSeconds < $1.timeSeconds }
    }

    static func parse(
        lrcContent: String,
        translationLrc: String?,
        romajiLrc: String? = nil,
        yrcContent: String? = nil
    ) -> [LyricLineItem] {
        var base: [LyricLineItem] = []
        if let yrc = yrcContent, !yrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            base = parseYrc(yrcContent: yrc)
        }
        if base.isEmpty {
            base = parse(lrcContent: lrcContent)
        }
        if let tLrc = translationLrc, !tLrc.isEmpty {
            let trans = parse(lrcContent: tLrc)
            if base.isEmpty {
                base = trans
            } else {
                for i in base.indices {
                    if let match = trans.min(by: { abs($0.timeSeconds - base[i].timeSeconds) < abs($1.timeSeconds - base[i].timeSeconds) }),
                       abs(match.timeSeconds - base[i].timeSeconds) < 0.45 {
                        base[i].translation = match.text
                    }
                }
            }
        }
        if let rLrc = romajiLrc, !rLrc.isEmpty {
            let roma = parse(lrcContent: rLrc)
            for i in base.indices {
                if let match = roma.min(by: { abs($0.timeSeconds - base[i].timeSeconds) < abs($1.timeSeconds - base[i].timeSeconds) }),
                   abs(match.timeSeconds - base[i].timeSeconds) < 0.45 {
                    base[i].romaji = match.text
                }
            }
        }
        return base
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

    /// Computes normalized 0...1 karaoke fill progress along a lyric line for desktop lyrics sweep.
    static func lineFillProgress(for line: LyricLineItem, nextLineTime: Double?, at time: Double) -> Double {
        if time < line.timeSeconds { return 0.0 }
        if !line.words.isEmpty {
            let totalChars = max(1, line.words.reduce(0) { $0 + max(1, $1.text.count) })
            var doneChars: Double = 0
            for token in line.words {
                let len = Double(max(1, token.text.count))
                let endT = token.timeSeconds + token.durationSeconds
                if time >= endT {
                    doneChars += len
                } else if time > token.timeSeconds {
                    let frac = (time - token.timeSeconds) / max(0.02, token.durationSeconds)
                    doneChars += len * min(max(frac, 0), 1)
                    break
                } else {
                    break
                }
            }
            return min(max(doneChars / Double(totalChars), 0.0), 1.0)
        }
        let nextT = nextLineTime ?? (line.timeSeconds + 4.5)
        let dur = max(0.4, min(nextT - line.timeSeconds, 12.0))
        return min(max((time - line.timeSeconds) / dur, 0.0), 1.0)
    }
}
