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

    func scanFolders(_ folderPaths: [String]) async -> [TrackItem] {
        let discoveredURLs = collectAudioURLs(in: folderPaths)
        for url in discoveredURLs {
            let item = await extractTrackMetadata(url: url)
            upsertTrack(item)
        }
        return fetchAllTracks()
    }

    private func collectAudioURLs(in folderPaths: [String]) -> [URL] {
        var discoveredURLs: [URL] = []
        let fm = FileManager.default
        for folder in folderPaths {
            let url = URL(fileURLWithPath: folder)
            if let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) {
                for case let fileURL as URL in enumerator {
                    if supportedExtensions.contains(fileURL.pathExtension.lowercased()) {
                        discoveredURLs.append(fileURL)
                    }
                }
            }
        }
        return discoveredURLs
    }

    func importSingleFiles(_ urls: [URL]) async -> [TrackItem] {
        for url in urls where supportedExtensions.contains(url.pathExtension.lowercased()) {
            let item = await extractTrackMetadata(url: url)
            upsertTrack(item)
        }
        return fetchAllTracks()
    }

    func loadArtwork(for filePath: String) async -> Data? {
        return await AudioMetadataReader.extractArtwork(url: URL(fileURLWithPath: filePath))
    }

    func reparseMissingMetadata(for tracks: [TrackItem]) async -> [TrackItem] {
        var updated = false
        for track in tracks {
            if track.artist == "Unknown Artist" || track.album == "Unknown Album" || track.durationSeconds <= 0.1 {
                let url = track.fileURL
                if FileManager.default.fileExists(atPath: url.path) {
                    let item = await extractTrackMetadata(url: url)
                    upsertTrack(item)
                    updated = true
                }
            }
        }
        return updated ? fetchAllTracks() : tracks
    }

    private func extractTrackMetadata(url: URL) async -> TrackItem {
        let meta = await AudioMetadataReader.parseMetadata(url: url, includeArtwork: false)
        return TrackItem(
            id: url.path,
            filePath: url.path,
            title: meta.title,
            artist: meta.artist,
            album: meta.album,
            durationSeconds: meta.durationSeconds,
            sampleRate: meta.sampleRate,
            format: url.pathExtension.uppercased(),
            artworkData: nil,
            isFavorite: false,
            playCount: 0,
            addedAt: Date().timeIntervalSince1970
        )
    }

    private func upsertTrack(_ item: TrackItem) {
        queue.sync {
            guard let db = db else { return }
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
            sqlite3_finalize(stmt)
        }
    }
}
