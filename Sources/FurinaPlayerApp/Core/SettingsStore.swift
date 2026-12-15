import Foundation
import CryptoKit

final class SettingsStore {
    static let shared = SettingsStore()

    let appSupportFolder: URL
    let settingsFileURL: URL
    let databaseFileURL: URL
    let artworkCacheFolder: URL
    let lyricsCacheFolder: URL
    let streamsCacheFolder: URL?

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        self.appSupportFolder = base.appendingPathComponent("FurinaPlayer", isDirectory: true)
        self.artworkCacheFolder = appSupportFolder.appendingPathComponent("ArtworkCache", isDirectory: true)
        self.lyricsCacheFolder = appSupportFolder.appendingPathComponent("LyricsCache", isDirectory: true)
        self.streamsCacheFolder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("FurinaPlayer/streams", isDirectory: true)
        try? FileManager.default.createDirectory(at: appSupportFolder, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: artworkCacheFolder, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: lyricsCacheFolder, withIntermediateDirectories: true)
        self.settingsFileURL = appSupportFolder.appendingPathComponent("settings.json")
        self.databaseFileURL = appSupportFolder.appendingPathComponent("library.db")
    }

    func cacheKey(for identifier: String) -> String {
        let digest = SHA256.hash(data: Data(identifier.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    func cachedArtworkURL(for trackId: String) -> URL {
        artworkCacheFolder.appendingPathComponent("\(cacheKey(for: trackId)).img")
    }

    func cachedLyricsURL(for trackId: String) -> URL {
        lyricsCacheFolder.appendingPathComponent("\(cacheKey(for: trackId)).json")
    }

    func loadCachedArtwork(for trackId: String) -> Data? {
        let url = cachedArtworkURL(for: trackId)
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        return data
    }

    func saveCachedArtwork(_ data: Data, for trackId: String) {
        guard !data.isEmpty else { return }
        try? FileManager.default.createDirectory(at: artworkCacheFolder, withIntermediateDirectories: true)
        try? data.write(to: cachedArtworkURL(for: trackId), options: .atomic)
    }

    func loadCachedLyrics(for trackId: String) -> [LyricLineItem]? {
        let url = cachedLyricsURL(for: trackId)
        guard let data = try? Data(contentsOf: url),
              let items = try? JSONDecoder().decode([LyricLineItem].self, from: data),
              !items.isEmpty else { return nil }
        return items
    }

    func saveCachedLyrics(_ lines: [LyricLineItem], for trackId: String) {
        guard !lines.isEmpty else { return }
        try? FileManager.default.createDirectory(at: lyricsCacheFolder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(lines) {
            try? data.write(to: cachedLyricsURL(for: trackId), options: .atomic)
        }
    }

    func hasCachedArtwork(for trackId: String) -> Bool {
        FileManager.default.fileExists(atPath: cachedArtworkURL(for: trackId).path)
    }

    func hasCachedLyrics(for trackId: String) -> Bool {
        FileManager.default.fileExists(atPath: cachedLyricsURL(for: trackId).path)
    }

    func calculateCacheSizeBytes() -> Int64 {
        let fm = FileManager.default
        var total: Int64 = 0
        var dirs = [artworkCacheFolder, lyricsCacheFolder]
        if let streamsCacheFolder { dirs.append(streamsCacheFolder) }
        for dir in dirs {
            if let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) {
                for case let url as URL in enumerator {
                    if let sz = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                        total += Int64(sz)
                    }
                }
            }
        }
        return total
    }

    @discardableResult
    func clearCachesOnly() -> Int64 {
        let freed = calculateCacheSizeBytes()
        let fm = FileManager.default
        var dirs = [artworkCacheFolder, lyricsCacheFolder]
        if let streamsCacheFolder { dirs.append(streamsCacheFolder) }
        for dir in dirs {
            try? fm.removeItem(at: dir)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        URLCache.shared.removeAllCachedResponses()
        return freed
    }

    func load() -> AppSettingsModel {
        guard let data = try? Data(contentsOf: settingsFileURL),
              let decoded = try? JSONDecoder().decode(AppSettingsModel.self, from: data) else {
            return AppSettingsModel()
        }
        return decoded
    }

    func save(_ model: AppSettingsModel) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(model) {
            try? data.write(to: settingsFileURL, options: .atomic)
        }
    }

    func resetSettingsFile() {
        let fresh = AppSettingsModel()
        save(fresh)
    }
}
