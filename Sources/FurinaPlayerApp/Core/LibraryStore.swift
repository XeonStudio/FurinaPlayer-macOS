import Foundation
import SQLite3
import AVFoundation

final class LibraryStore {
    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "com.furinaplayer.library.sqlite")
    private let supportedExtensions: Set<String> = ["flac", "mp3", "wav", "aiff", "aif", "m4a", "aac", "alac", "caf"]

    init(dbURL: URL = SettingsStore.shared.databaseFileURL) {
        queue.sync {
            if sqlite3_open(dbURL.path, &db) == SQLITE_OK {
                let createTracks = """
                CREATE TABLE IF NOT EXISTS tracks (
                    id TEXT PRIMARY KEY,
                    file_path TEXT UNIQUE NOT NULL,
                    title TEXT NOT NULL,
                    artist TEXT NOT NULL,
                    album TEXT NOT NULL,
                    duration REAL NOT NULL,
                    sample_rate INTEGER NOT NULL,
                    format TEXT NOT NULL,
                    is_favorite INTEGER NOT NULL DEFAULT 0,
                    play_count INTEGER NOT NULL DEFAULT 0,
                    added_at REAL NOT NULL DEFAULT 0
                );
                """
                sqlite3_exec(db, createTracks, nil, nil, nil)
                // Safe schema migrations for existing DBs
                sqlite3_exec(db, "ALTER TABLE tracks ADD COLUMN is_favorite INTEGER NOT NULL DEFAULT 0;", nil, nil, nil)
                sqlite3_exec(db, "ALTER TABLE tracks ADD COLUMN play_count INTEGER NOT NULL DEFAULT 0;", nil, nil, nil)
                sqlite3_exec(db, "ALTER TABLE tracks ADD COLUMN added_at REAL NOT NULL DEFAULT 0;", nil, nil, nil)

                let createHistory = """
                CREATE TABLE IF NOT EXISTS play_history (
                    id TEXT PRIMARY KEY,
                    track_id TEXT NOT NULL,
                    title TEXT NOT NULL,
                    artist TEXT NOT NULL,
                    album TEXT NOT NULL,
                    played_at REAL NOT NULL,
                    duration REAL NOT NULL
                );
                """
                sqlite3_exec(db, createHistory, nil, nil, nil)
            }
        }
    }

    deinit {
        if let db = db {
            sqlite3_close(db)
        }
    }

    func fetchAllTracks() -> [TrackItem] {
        queue.sync {
            guard let db = db else { return [] }
            var items: [TrackItem] = []
            var stmt: OpaquePointer?
            let sql = "SELECT id, file_path, title, artist, album, duration, sample_rate, format, is_favorite, play_count, added_at FROM tracks ORDER BY artist, album, title;"
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                while sqlite3_step(stmt) == SQLITE_ROW {
                    let id = String(cString: sqlite3_column_text(stmt, 0))
                    let path = String(cString: sqlite3_column_text(stmt, 1))
                    let title = String(cString: sqlite3_column_text(stmt, 2))
                    let artist = String(cString: sqlite3_column_text(stmt, 3))
                    let album = String(cString: sqlite3_column_text(stmt, 4))
                    let duration = sqlite3_column_double(stmt, 5)
                    let sr = Int(sqlite3_column_int(stmt, 6))
                    let fmt = String(cString: sqlite3_column_text(stmt, 7))
                    let fav = sqlite3_column_int(stmt, 8) != 0
                    let plays = Int(sqlite3_column_int(stmt, 9))
                    let addedAt = sqlite3_column_double(stmt, 10)
                    items.append(TrackItem(id: id, filePath: path, title: title, artist: artist, album: album, durationSeconds: duration, sampleRate: sr, format: fmt, artworkData: nil, isFavorite: fav, playCount: plays, addedAt: addedAt))
                }
            }
            sqlite3_finalize(stmt)
            return items
        }
    }

    func toggleFavorite(trackId: String) -> Bool {
        queue.sync {
            guard let db = db else { return false }
            var current = false
            var qStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "SELECT is_favorite FROM tracks WHERE id = ?;", -1, &qStmt, nil) == SQLITE_OK {
                let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                sqlite3_bind_text(qStmt, 1, trackId, -1, transient)
                if sqlite3_step(qStmt) == SQLITE_ROW {
                    current = sqlite3_column_int(qStmt, 0) != 0
                }
            }
            sqlite3_finalize(qStmt)

            let next = !current
            var uStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "UPDATE tracks SET is_favorite = ? WHERE id = ?;", -1, &uStmt, nil) == SQLITE_OK {
                let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                sqlite3_bind_int(uStmt, 1, next ? 1 : 0)
                sqlite3_bind_text(uStmt, 2, trackId, -1, transient)
                sqlite3_step(uStmt)
            }
            sqlite3_finalize(uStmt)
            return next
        }
    }

    func recordPlayback(track: TrackItem) {
        queue.sync {
            guard let db = db else { return }
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            var uStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "UPDATE tracks SET play_count = play_count + 1 WHERE id = ?;", -1, &uStmt, nil) == SQLITE_OK {
                sqlite3_bind_text(uStmt, 1, track.id, -1, transient)
                sqlite3_step(uStmt)
            }
            sqlite3_finalize(uStmt)

            var iStmt: OpaquePointer?
            let sql = "INSERT INTO play_history (id, track_id, title, artist, album, played_at, duration) VALUES (?, ?, ?, ?, ?, ?, ?);"
            if sqlite3_prepare_v2(db, sql, -1, &iStmt, nil) == SQLITE_OK {
                sqlite3_bind_text(iStmt, 1, UUID().uuidString, -1, transient)
                sqlite3_bind_text(iStmt, 2, track.id, -1, transient)
                sqlite3_bind_text(iStmt, 3, track.title, -1, transient)
                sqlite3_bind_text(iStmt, 4, track.artist, -1, transient)
                sqlite3_bind_text(iStmt, 5, track.album, -1, transient)
                sqlite3_bind_double(iStmt, 6, Date().timeIntervalSince1970)
                sqlite3_bind_double(iStmt, 7, track.durationSeconds)
                sqlite3_step(iStmt)
            }
            sqlite3_finalize(iStmt)
        }
    }

    func fetchHistory(limit: Int = 100) -> [PlayHistoryEntry] {
        queue.sync {
            guard let db = db else { return [] }
            var list: [PlayHistoryEntry] = []
            var stmt: OpaquePointer?
            let sql = "SELECT id, track_id, title, artist, album, played_at, duration FROM play_history ORDER BY played_at DESC LIMIT ?;"
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_int(stmt, 1, Int32(limit))
                while sqlite3_step(stmt) == SQLITE_ROW {
                    let id = String(cString: sqlite3_column_text(stmt, 0))
                    let tid = String(cString: sqlite3_column_text(stmt, 1))
                    let title = String(cString: sqlite3_column_text(stmt, 2))
                    let artist = String(cString: sqlite3_column_text(stmt, 3))
                    let album = String(cString: sqlite3_column_text(stmt, 4))
                    let ts = sqlite3_column_double(stmt, 5)
                    let dur = sqlite3_column_double(stmt, 6)
                    list.append(PlayHistoryEntry(id: id, trackId: tid, title: title, artist: artist, album: album, playedAt: Date(timeIntervalSince1970: ts), durationSeconds: dur))
                }
            }
            sqlite3_finalize(stmt)
            return list
        }
    }

    func computeWeeklyEchoStats() -> WeeklyEchoStats {
        let history = fetchHistory(limit: 1000)
        var stats = WeeklyEchoStats()
        let now = Date()
        let sevenDaysAgo = now.addingTimeInterval(-7 * 86400)
        let recentWeek = history.filter { $0.playedAt >= sevenDaysAgo }
        stats.trackPlaysCount = recentWeek.count
        let totalSecs = recentWeek.reduce(0.0) { $0 + max(0.0, $1.durationSeconds) }
        stats.totalMinutes = Int(totalSecs / 60.0)

        // Build 12 weeks x 7 days heatmap (84-day window ending today)
        var counts = Array(repeating: Array(repeating: 0, count: 7), count: 12)
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)
        for item in history {
            let itemDay = cal.startOfDay(for: item.playedAt)
            let daysAgo = cal.dateComponents([.day], from: itemDay, to: todayStart).day ?? 999
            if daysAgo >= 0 && daysAgo < 84 {
                let dayIdx = 83 - daysAgo
                let col = dayIdx / 7
                let row = dayIdx % 7
                counts[col][row] += 1
            }
        }
        let maxCount = max(1, counts.flatMap { $0 }.max() ?? 1)
        for c in 0..<12 {
            for r in 0..<7 {
                let v = counts[c][r]
                if v == 0 {
                    stats.heatmap[c][r] = 0
                } else {
                    let ratio = Double(v) / Double(maxCount)
                    stats.heatmap[c][r] = ratio > 0.75 ? 4 : (ratio > 0.5 ? 3 : (ratio > 0.25 ? 2 : 1))
                }
            }
        }
        return stats
    }

    static func canonicalPath(for path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
    }

    static func normalizedSignature(title: String, artist: String, durationSeconds: Double) -> String? {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let a = artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !t.isEmpty,
              !a.isEmpty,
              a != "unknown artist",
              a != "未知艺术家",
              durationSeconds >= 5.0 else {
            return nil
        }
        let durBucket = Int((durationSeconds / 2.0).rounded()) * 2
        return "\(t)|\(a)|\(durBucket)"
    }

    func scanFolders(
        _ folderPaths: [String],
        deduplicate: Bool = true,
        onProgress: (@Sendable (Int, Int) -> Void)? = nil
    ) async -> (tracks: [TrackItem], summary: LibraryImportSummary) {
        let discoveredURLs = collectAudioURLs(in: folderPaths)
        return await importURLsOptimized(discoveredURLs, deduplicate: deduplicate, updateExistingPaths: true, onProgress: onProgress)
    }

    private func collectAudioURLs(in folderPaths: [String]) -> [URL] {
        var discoveredURLs: [URL] = []
        var seenCanonicalPaths = Set<String>()
        let fm = FileManager.default
        for folder in folderPaths {
            let url = URL(fileURLWithPath: Self.canonicalPath(for: folder))
            if let enumerator = fm.enumerator(
                at: url,
                includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) {
                for case let fileURL as URL in enumerator {
                    guard supportedExtensions.contains(fileURL.pathExtension.lowercased()) else { continue }
                    let canon = Self.canonicalPath(for: fileURL.path)
                    if seenCanonicalPaths.insert(canon).inserted {
                        discoveredURLs.append(URL(fileURLWithPath: canon))
                    }
                }
            }
        }
        return discoveredURLs
    }

    func importSingleFiles(
        _ urls: [URL],
        deduplicate: Bool = true,
        onProgress: (@Sendable (Int, Int) -> Void)? = nil
    ) async -> (tracks: [TrackItem], summary: LibraryImportSummary) {
        var filtered: [URL] = []
        var seen = Set<String>()
        for url in urls where supportedExtensions.contains(url.pathExtension.lowercased()) {
            let canon = Self.canonicalPath(for: url.path)
            if seen.insert(canon).inserted {
                filtered.append(URL(fileURLWithPath: canon))
            }
        }
        return await importURLsOptimized(filtered, deduplicate: deduplicate, updateExistingPaths: false, onProgress: onProgress)
    }

    private func importURLsOptimized(
        _ urls: [URL],
        deduplicate: Bool,
        updateExistingPaths: Bool,
        onProgress: (@Sendable (Int, Int) -> Void)?
    ) async -> (tracks: [TrackItem], summary: LibraryImportSummary) {
        let start = Date()
        let existing = fetchAllTracks()
        var existingByPath: [String: TrackItem] = [:]
        var existingSignatures = Set<String>()
        for item in existing {
            let canon = Self.canonicalPath(for: item.filePath)
            existingByPath[canon] = item
            if let sig = Self.normalizedSignature(title: item.title, artist: item.artist, durationSeconds: item.durationSeconds) {
                existingSignatures.insert(sig)
            }
        }

        // Filter URLs already present when not explicitly rescanning folders
        var candidateURLs: [URL] = []
        var skippedPathDuplicates = 0
        for url in urls {
            let canon = Self.canonicalPath(for: url.path)
            if existingByPath[canon] != nil && !updateExistingPaths {
                skippedPathDuplicates += 1
            } else {
                candidateURLs.append(URL(fileURLWithPath: canon))
            }
        }

        let totalCount = candidateURLs.count
        var parsedItems: [TrackItem] = []
        parsedItems.reserveCapacity(totalCount)
        let batchSize = 48
        let maxConcurrency = min(6, max(2, ProcessInfo.processInfo.activeProcessorCount))
        var processed = 0

        for chunkStart in stride(from: 0, to: candidateURLs.count, by: batchSize) {
            let chunkEnd = min(chunkStart + batchSize, candidateURLs.count)
            let slice = Array(candidateURLs[chunkStart..<chunkEnd])

            let chunkResults = await withTaskGroup(of: TrackItem?.self) { group -> [TrackItem] in
                var iterator = slice.makeIterator()
                for _ in 0..<maxConcurrency {
                    if let nextURL = iterator.next() {
                        group.addTask { await self.extractTrackMetadata(url: nextURL) }
                    }
                }
                var out: [TrackItem] = []
                out.reserveCapacity(slice.count)
                while let result = await group.next() {
                    if let item = result {
                        out.append(item)
                    }
                    if let nextURL = iterator.next() {
                        group.addTask { await self.extractTrackMetadata(url: nextURL) }
                    }
                }
                return out
            }

            var batchToWrite: [TrackItem] = []
            batchToWrite.reserveCapacity(chunkResults.count)
            for item in chunkResults {
                let canon = Self.canonicalPath(for: item.filePath)
                let isPathUpdate = existingByPath[canon] != nil
                if !isPathUpdate, deduplicate,
                   let sig = Self.normalizedSignature(title: item.title, artist: item.artist, durationSeconds: item.durationSeconds) {
                    if existingSignatures.contains(sig) {
                        skippedPathDuplicates += 1
                        continue
                    }
                    existingSignatures.insert(sig)
                }
                if !isPathUpdate {
                    existingByPath[canon] = item
                }
                batchToWrite.append(item)
                parsedItems.append(item)
            }

            upsertTracksBatch(batchToWrite)
            processed += slice.count
            onProgress?(processed, totalCount)
        }

        let newCount = parsedItems.filter { item in
            let canon = Self.canonicalPath(for: item.filePath)
            return existing.allSatisfy { Self.canonicalPath(for: $0.filePath) != canon }
        }.count
        let updatedCount = max(0, parsedItems.count - newCount)

        let summary = LibraryImportSummary(
            totalDiscovered: urls.count,
            importedCount: newCount,
            updatedCount: updatedCount,
            duplicateSkippedCount: skippedPathDuplicates,
            elapsedSeconds: Date().timeIntervalSince(start),
            completedAt: Date()
        )
        return (fetchAllTracks(), summary)
    }

    func loadArtwork(for filePath: String) async -> Data? {
        return await AudioMetadataReader.extractArtwork(url: URL(fileURLWithPath: filePath))
    }

    func updateTrackMetadata(trackId: String, title: String, artist: String, album: String) {
        queue.sync {
            guard let db = db else { return }
            let sql = "UPDATE tracks SET title = ?, artist = ?, album = ? WHERE id = ?;"
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                sqlite3_bind_text(stmt, 1, title, -1, transient)
                sqlite3_bind_text(stmt, 2, artist, -1, transient)
                sqlite3_bind_text(stmt, 3, album, -1, transient)
                sqlite3_bind_text(stmt, 4, trackId, -1, transient)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
    }

    func inspectIntegrity() async -> LibraryIntegrityReport {
        let all = fetchAllTracks()
        let fm = FileManager.default
        var missingFiles: [TrackItem] = []
        var duplicates: [TrackItem] = []
        var seenPaths = Set<String>()
        var seenSignatures = Set<String>()
        var missingMeta = 0
        var missingArt = 0
        var missingLyrics = 0

        for track in all {
            let canon = Self.canonicalPath(for: track.filePath)
            let exists = fm.fileExists(atPath: canon)
            if !exists {
                missingFiles.append(track)
            } else {
                var isDup = !seenPaths.insert(canon).inserted
                if !isDup, let sig = Self.normalizedSignature(title: track.title, artist: track.artist, durationSeconds: track.durationSeconds) {
                    if !seenSignatures.insert(sig).inserted {
                        isDup = true
                    }
                }
                if isDup {
                    duplicates.append(track)
                }
            }

            if track.artist == "Unknown Artist" || track.artist == "未知艺术家" || track.artist.isEmpty || track.album == "Unknown Album" || track.album == "未知专辑" || track.album.isEmpty {
                missingMeta += 1
            }

            let hasArtCache = SettingsStore.shared.hasCachedArtwork(for: track.id)
            if !hasArtCache {
                if exists, await AudioMetadataReader.extractArtwork(url: URL(fileURLWithPath: canon)) == nil {
                    missingArt += 1
                } else if !exists {
                    missingArt += 1
                }
            }

            let hasLrcCache = SettingsStore.shared.hasCachedLyrics(for: track.id)
            if !hasLrcCache {
                if !exists || LyricParser.loadLyrics(for: URL(fileURLWithPath: canon)).isEmpty {
                    missingLyrics += 1
                }
            }
        }

        let healthy = max(0, all.count - missingFiles.count - duplicates.count)
        return LibraryIntegrityReport(
            totalTracks: all.count,
            healthyCount: healthy,
            missingFiles: missingFiles,
            duplicateTracks: duplicates,
            missingMetadataCount: missingMeta,
            missingArtworkCount: missingArt,
            missingLyricsCount: missingLyrics,
            checkedAt: Date()
        )
    }

    func removeTracks(ids: [String]) -> [TrackItem] {
        guard !ids.isEmpty else { return fetchAllTracks() }
        queue.sync {
            guard let db = db else { return }
            sqlite3_exec(db, "BEGIN IMMEDIATE TRANSACTION;", nil, nil, nil)
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "DELETE FROM tracks WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK {
                for id in ids {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    sqlite3_bind_text(stmt, 1, id, -1, transient)
                    sqlite3_step(stmt)
                }
            }
            sqlite3_finalize(stmt)
            sqlite3_exec(db, "COMMIT;", nil, nil, nil)
        }
        return fetchAllTracks()
    }

    func rebuildLibrary(
        folderPaths: [String],
        existingTracks: [TrackItem],
        deduplicate: Bool,
        onProgress: (@Sendable (Int, Int) -> Void)? = nil
    ) async -> (tracks: [TrackItem], summary: LibraryImportSummary) {
        // Snapshot user engagement stats before wiping
        var preservedStats: [String: (isFav: Bool, plays: Int, addedAt: Double)] = [:]
        for t in existingTracks {
            preservedStats[Self.canonicalPath(for: t.filePath)] = (t.isFavorite, t.playCount, t.addedAt)
        }

        // Gather URLs from watched folders plus standalone existing local files
        var urlSet = collectAudioURLs(in: folderPaths)
        var canonSeen = Set(urlSet.map { Self.canonicalPath(for: $0.path) })
        let fm = FileManager.default
        for t in existingTracks where !t.isStreaming {
            let canon = Self.canonicalPath(for: t.filePath)
            if fm.fileExists(atPath: canon), canonSeen.insert(canon).inserted {
                urlSet.append(URL(fileURLWithPath: canon))
            }
        }

        queue.sync {
            guard let db = db else { return }
            sqlite3_exec(db, "DELETE FROM tracks;", nil, nil, nil)
        }

        let (rebuilt, summary) = await importURLsOptimized(urlSet, deduplicate: deduplicate, updateExistingPaths: true, onProgress: onProgress)

        // Restore favorite & play counts in one transaction
        queue.sync {
            guard let db = db else { return }
            sqlite3_exec(db, "BEGIN IMMEDIATE TRANSACTION;", nil, nil, nil)
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "UPDATE tracks SET is_favorite = ?, play_count = ?, added_at = ? WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK {
                for t in rebuilt {
                    if let saved = preservedStats[Self.canonicalPath(for: t.filePath)] {
                        sqlite3_reset(stmt)
                        sqlite3_clear_bindings(stmt)
                        sqlite3_bind_int(stmt, 1, saved.isFav ? 1 : 0)
                        sqlite3_bind_int(stmt, 2, Int32(saved.plays))
                        sqlite3_bind_double(stmt, 3, saved.addedAt > 0 ? saved.addedAt : t.addedAt)
                        sqlite3_bind_text(stmt, 4, t.id, -1, transient)
                        sqlite3_step(stmt)
                    }
                }
            }
            sqlite3_finalize(stmt)
            sqlite3_exec(db, "COMMIT;", nil, nil, nil)
        }

        return (fetchAllTracks(), summary)
    }

    func wipeAllDatabaseData() {
        queue.sync {
            guard let db = db else { return }
            sqlite3_exec(db, "DELETE FROM tracks;", nil, nil, nil)
            sqlite3_exec(db, "DELETE FROM play_history;", nil, nil, nil)
            sqlite3_exec(db, "VACUUM;", nil, nil, nil)
        }
    }

    func reparseMissingMetadata(for tracks: [TrackItem]) async -> [TrackItem] {
        var missingBatch: [TrackItem] = []
        for track in tracks {
            if track.artist == "Unknown Artist" || track.artist == "未知艺术家" || track.album == "Unknown Album" || track.album == "未知专辑" || track.durationSeconds <= 0.1 {
                let url = track.fileURL
                if FileManager.default.fileExists(atPath: url.path) {
                    let item = await extractTrackMetadata(url: url)
                    missingBatch.append(item)
                }
            }
        }
        guard !missingBatch.isEmpty else { return tracks }
        upsertTracksBatch(missingBatch)
        return fetchAllTracks()
    }

    private func extractTrackMetadata(url: URL) async -> TrackItem {
        let canon = Self.canonicalPath(for: url.path)
        let canonURL = URL(fileURLWithPath: canon)
        let meta = await AudioMetadataReader.parseMetadata(url: canonURL, includeArtwork: false)
        return TrackItem(
            id: canon,
            filePath: canon,
            title: meta.title,
            artist: meta.artist,
            album: meta.album,
            durationSeconds: meta.durationSeconds,
            sampleRate: meta.sampleRate,
            format: canonURL.pathExtension.uppercased(),
            artworkData: nil,
            isFavorite: false,
            playCount: 0,
            addedAt: Date().timeIntervalSince1970
        )
    }

    private func upsertTracksBatch(_ items: [TrackItem]) {
        guard !items.isEmpty else { return }
        queue.sync {
            guard let db = db else { return }
            sqlite3_exec(db, "BEGIN IMMEDIATE TRANSACTION;", nil, nil, nil)
            let sql = """
            INSERT INTO tracks (id, file_path, title, artist, album, duration, sample_rate, format, is_favorite, play_count, added_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0, 0, ?)
            ON CONFLICT(file_path) DO UPDATE SET
                title = excluded.title,
                artist = excluded.artist,
                album = excluded.album,
                duration = excluded.duration,
                sample_rate = excluded.sample_rate,
                format = excluded.format;
            """
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                for item in items {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    sqlite3_bind_text(stmt, 1, item.id, -1, transient)
                    sqlite3_bind_text(stmt, 2, item.filePath, -1, transient)
                    sqlite3_bind_text(stmt, 3, item.title, -1, transient)
                    sqlite3_bind_text(stmt, 4, item.artist, -1, transient)
                    sqlite3_bind_text(stmt, 5, item.album, -1, transient)
                    sqlite3_bind_double(stmt, 6, item.durationSeconds)
                    sqlite3_bind_int(stmt, 7, Int32(item.sampleRate))
                    sqlite3_bind_text(stmt, 8, item.format, -1, transient)
                    sqlite3_bind_double(stmt, 9, item.addedAt)
                    sqlite3_step(stmt)
                }
            }
            sqlite3_finalize(stmt)
            sqlite3_exec(db, "COMMIT;", nil, nil, nil)
        }
    }
}
