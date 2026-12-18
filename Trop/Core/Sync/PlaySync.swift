//
//  PlaySync.swift
//  Trop
//

import CryptoKit
import Foundation
import GRDB
import Observation
import UIKit

/// Keeps each account's plays the same on every device with the sync code, for History, Recap and the badges.
/// `docs/play-sync.md` explains the rules, which the desktop app follows too.
@MainActor
@Observable
final class PlaySync {
    static let shared = PlaySync()

    private(set) var state = SettingsSync.State.idle
    private(set) var lastSync: Date?
    /// Goes up when a sync changed this iPhone's plays, so what shows them loads again.
    private(set) var changes = 0

    /// The code and the account that a sync is for.
    private struct Session: Equatable {
        let code: String
        let epoch: Int

        @MainActor var isCurrent: Bool {
            code == SyncAccount.shared.code && AccountState.shared.isInSession(epoch)
        }
    }

    @ObservationIgnored private var task: Task<Void, Never>?
    /// The last session that synced, or that's syncing now.
    @ObservationIgnored private var session: Session?
    @ObservationIgnored private var lastStart: ContinuousClock.Instant?
    @ObservationIgnored private var runsAgain = false
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var backgroundTime = UIBackgroundTaskIdentifier.invalid

    /// The least time between two syncs.
    private static let pause = Duration.seconds(60)
    private static let interval = Duration.seconds(15 * 60)

    private init() {}

    /// Syncs now, or as soon as a minute has passed since the last sync. Only Sync Now doesn't wait.
    func start(isAsked: Bool = false) {
        SyncAccount.shared.reload()
        guard let code = SyncAccount.shared.code, isAsked || !SyncAccount.shared.isLost else {
            stop()
            return
        }
        let new = Session(code: code, epoch: AccountState.shared.sessionEpoch)
        if new == session {
            if task != nil {
                // It may already be past the play that was just saved.
                runsAgain = true
                return
            }
            if !isAsked, let lastStart {
                let wait = Self.pause - lastStart.duration(to: .now)
                if wait > .zero {
                    start(after: wait)
                    return
                }
            }
        } else {
            lastSync = nil
        }
        begin(new)
    }

    private func start(after wait: Duration) {
        timer?.cancel()
        timer = Task {
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled else { return }
            start()
        }
    }

    private func begin(_ new: Session) {
        task?.cancel()
        timer?.cancel()
        session = new
        lastStart = .now
        runsAgain = false
        if backgroundTime == .invalid {
            backgroundTime = UIApplication.shared.beginBackgroundTask {
                MainActor.assumeIsolated { PlaySync.shared.stop() }
            }
        }
        task = Task {
            let run = await makeRun(for: new)
            guard !Task.isCancelled else { return }
            guard let run else {
                stop()
                return
            }
            state = .syncing
            let result = await run.sync()
            if result.changed {
                changes += 1
                WidgetSync.shared.syncAll()
            }
            // A newer sync took over.
            guard !Task.isCancelled else { return }
            if new.isCurrent { finish(new, result.problem) } else { stop() }
        }
    }

    private func finish(_ session: Session, _ problem: Error?) {
        task = nil
        if let problem {
            let error = problem as? SyncError ?? (problem is DatabaseError ? .storage : .unreadable)
            state = .failed(error.localizedDescription)
            Log.settings.error("Play sync: \(error.localizedDescription)")
            if error == .unknownCode { SyncAccount.shared.markLost(true, code: session.code) }
        } else {
            state = .idle
            lastSync = .now
            SyncAccount.shared.markLost(false, code: session.code)
        }
        start(after: runsAgain ? .zero : Self.interval)
        endBackgroundTime()
    }

    /// Also runs when iOS gives the app no more time. The next sync picks up from here.
    private func stop() {
        task?.cancel()
        task = nil
        timer?.cancel()
        session = nil
        lastStart = nil
        lastSync = nil
        state = .idle
        endBackgroundTime()
    }

    /// iOS closes an app that keeps this time too long.
    private func endBackgroundTime() {
        guard backgroundTime != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTime)
        backgroundTime = .invalid
    }

    /// Nil when signed out, or while the account changes. A session that's still current at the end
    /// was current all along, so everything read in between is from its account.
    private func makeRun(for session: Session) async -> PlaySyncRun? {
        guard session.isCurrent, let id = await AccountState.shared.playSyncId() else { return nil }
        let pool = await DatabaseService.shared.dbPool
        guard session.isCurrent, !DatabaseService.usesTemporaryStorage else { return nil }
        return PlaySyncRun(
            code: session.code,
            account: SyncBox.accountName(id, code: session.code),
            pool: pool,
            defaults: ProfileStorage.defaults,
            isCurrent: { session.isCurrent }
        )
    }
}

/// One sync. It keeps its account's own database and saved state, so it can't write to another account's.
private struct PlaySyncRun {
    let code: String
    /// The account's name in the blob keys. It's made from the code too.
    let account: String
    let pool: DatabasePool
    let defaults: UserDefaults
    let isCurrent: @MainActor @Sendable () -> Bool

    private static let savedKey = "playSync.state"

    /// A week's blob version, and this iPhone's content, after the last sync.
    private struct SavedWeek: Codable, Equatable {
        let version: Int
        let digest: String
    }

    private struct Saved: Codable {
        let account: String
        var weeks: [Int: SavedWeek] = [:]
    }

    private struct List: Decodable {
        struct Blob: Decodable {
            let key: String
            let version: Int
        }

        let blobs: [Blob]
    }

    /// `changed` can be true even if there was a problem. `@concurrent`: the merging isn't work for the main actor.
    @concurrent
    func sync() async -> (changed: Bool, problem: Error?) {
        var changed = false
        do {
            try await syncWeeks(&changed)
            return (changed, nil)
        } catch {
            return (changed, error)
        }
    }

    private func syncWeeks(_ changed: inout Bool) async throws {
        let prefix = "woofmusic.plays.\(account)."
        let versions = try await blobVersions(prefix: prefix)
        let local = try await pool.read { db in try PlayWeek.read(db) }

        var saved = load()
        var problem: SyncError?
        for week in Set(versions.keys).union(local.keys).sorted(by: >) {
            let before = local[week] ?? PlayWeek()
            let last = SavedWeek(version: versions[week] ?? 0, digest: try before.digest())
            if saved.weeks[week] == last { continue }
            do {
                let key = "\(prefix)\(week)"
                if try await syncWeek(week, key: key, exists: versions[week] != nil, before: before, saved: &saved) {
                    changed = true
                }
            } catch SyncError.unreadable {
                // It stays as it is, and the other weeks still sync.
                problem = .unreadable
            }
        }
        if let problem { throw problem }
    }

    /// Each week's blob version on the server. Keys that aren't exactly a week's are left out.
    private func blobVersions(prefix: String) async throws -> [Int: Int] {
        let answer = try await SyncAccount.shared.send("blobs", code: code)
        var versions: [Int: Int] = [:]
        for blob in try JSONDecoder().decode(List.self, from: answer.data).blobs where blob.key.hasPrefix(prefix) {
            guard let week = Int(blob.key.dropFirst(prefix.count)), (0...PlayWeek.last).contains(week),
                  blob.key == "\(prefix)\(week)" else { continue }
            versions[week] = blob.version
        }
        return versions
    }

    /// Merges one week with its blob, then applies the result to this iPhone's plays.
    /// True when the plays here changed.
    private func syncWeek(
        _ week: Int, key: String, exists: Bool, before: PlayWeek, saved: inout Saved
    ) async throws -> Bool {
        let (merged, version) = try await SyncBlob.update(
            key, code: code, exists: exists, isCurrent: isCurrent,
            merge: { try before.merged(intoSaved: $0) }
        )
        try Task.checkCancellation()
        guard await isCurrent() else { throw CancellationError() }
        let applied = try await pool.write { db in try merged.apply(db, week: week, before: before) }
        saved.weeks[week] = applied.digest.map { SavedWeek(version: version, digest: $0) }
        save(saved)
        return applied.changed
    }

    /// Without saved state for this account and code, every week merges again, which changes nothing.
    private func load() -> Saved {
        if let data = defaults.data(forKey: Self.savedKey),
           let saved = try? JSONDecoder().decode(Saved.self, from: data),
           saved.account == account { return saved }
        return Saved(account: account)
    }

    private func save(_ saved: Saved) {
        guard let data = try? JSONEncoder().encode(saved) else { return }
        defaults.set(data, forKey: Self.savedKey)
    }
}

private extension PlayWeek {
    /// Merges this into a saved week, or into nothing. `save` is nil if that changes nothing.
    func merged(intoSaved data: Data?) throws -> (merged: PlayWeek, save: Data?) {
        let remote = try data.map { try Self.open($0) }
        var merged = self.merged(into: remote ?? PlayWeek())
        if remote == nil {
            // Another device deleted the blob, and there's nothing to save in its place.
            if merged.plays.isEmpty { return (merged, nil) }
            merged.rest["format"] = .number(Double(Self.format))
        }
        return (merged, merged == remote ? nil : try JSONEncoder().encode(merged.values))
    }

    private static func open(_ data: Data) throws -> PlayWeek {
        guard let values = try? JSONDecoder().decode(SyncValues.self, from: data),
              case .number(let format)? = values["format"] else { throw SyncError.unreadable }
        // The format first: a newer one may keep its plays another way.
        guard format <= Double(Self.format) else { throw SyncError.needsUpdate }
        guard format == Double(Self.format), let week = PlayWeek(values) else { throw SyncError.unreadable }
        return week
    }

    /// Short, to see later whether this changed.
    func digest() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return Data(SHA256.hash(data: try encoder.encode(values))).base64EncodedString()
    }

    // MARK: - Database

    /// This iPhone's plays, deleted plays and their songs, for one week or all of them.
    static func read(_ db: Database, only: Int? = nil) throws -> [Int: PlayWeek] {
        let range: StatementArguments = [
            "start": try timestamp(start(of: only ?? 0), db),
            "end": try timestamp(start(of: (only ?? last) + 1) - 1, db)
        ]
        var weeks: [Int: PlayWeek] = [:]
        let rows = try Row.fetchAll(db, sql: """
            SELECT song_id, \(timeSQL) AS time, play_time FROM event WHERE timestamp BETWEEN :start AND :end
            UNION ALL
            SELECT song_id, \(timeSQL) AS time, \(deleted) AS play_time FROM deleted_play WHERE timestamp BETWEEN :start AND :end
            """, arguments: range)
        for row in rows {
            let songId: String = row["song_id"]
            let time: Int? = row["time"]
            let played: Int = row["play_time"]
            guard let time, time >= 0 else { continue }
            weeks[week(of: time), default: PlayWeek()].plays.merge([key(time, songId): played]) { longer($0, $1) }
        }

        // Badges also count a song as an episode when it's saved as one.
        let episodes = Set(try String.fetchAll(db, sql: "SELECT id FROM episode"))
        let songs = try SongEntity.fetchAll(
            db,
            sql: "SELECT * FROM song WHERE id IN (SELECT song_id FROM event WHERE timestamp BETWEEN :start AND :end)",
            arguments: range
        )
        let details = Dictionary(uniqueKeysWithValues: songs.map { ($0.id, Self.details(of: $0, isEpisode: episodes.contains($0.id))) })
        return weeks.mapValues { week in
            var week = week
            for id in week.playedSongs { week.songs[id] = details[id] }
            return week
        }
    }

    private static func details(of song: SongEntity, isEpisode: Bool) -> SyncValues {
        [
            "title": .text(song.title),
            "artist": song.artistName.map { SyncValue.text($0) } ?? .null,
            "album": song.albumName.map { SyncValue.text($0) } ?? .null,
            "duration": .number(Double(song.duration)),
            "thumbnail": song.thumbnailUrl.map { SyncValue.text($0) } ?? .null,
            "episode": .bool(song.isEpisode || isEpisode),
            "video": .bool(song.isVideo),
            "uploaded": .bool(song.isUploaded)
        ]
    }

    /// Changes this iPhone's plays to match this, which `before` was merged into. `digest` is the content
    /// to remember. It's nil when the content isn't `before` any more, so the week syncs next time too.
    func apply(_ db: Database, week: Int, before: PlayWeek) throws -> (changed: Bool, digest: String?) {
        // Read again: the song may still be playing.
        let now = try Self.read(db, only: week)[week] ?? PlayWeek()
        var changed = false
        for (key, played) in plays where played >= Self.deleted {
            let here = now.plays[key]
            guard here != Self.deleted, let play = Self.play(key, in: week),
                  let timestamp = try Self.timestamp(play.time, db) else { continue }
            if try applyPlay(played, over: here, to: play, at: timestamp, db) { changed = true }
        }
        let after = try Self.read(db, only: week)[week] ?? PlayWeek()
        return (changed, now == before ? try after.digest() : nil)
    }

    /// Makes one play here match `played`: deleted, longer, or new. True when this iPhone's plays changed.
    private func applyPlay(
        _ played: Int, over here: Int?, to play: (time: Int, songId: String), at timestamp: String, _ db: Database
    ) throws -> Bool {
        if played == Self.deleted {
            try db.execute(sql: "DELETE FROM event WHERE song_id = ? AND timestamp = ?", arguments: [play.songId, timestamp])
            let isDeleted = db.changesCount > 0
            try db.execute(
                sql: "INSERT OR IGNORE INTO deleted_play (song_id, timestamp) VALUES (?, ?)",
                arguments: [play.songId, timestamp])
            return isDeleted
        }
        guard let here else { return try add(play, at: timestamp, for: played, db) }
        guard played > here else { return false }
        try db.execute(
            sql: "UPDATE event SET play_time = ? WHERE song_id = ? AND timestamp = ?",
            arguments: [played, play.songId, timestamp])
        try Self.addTime(played - here, to: play.songId, db)
        return true
    }

    /// Adds another device's play. False when nothing says what its song is.
    private func add(_ play: (time: Int, songId: String), at timestamp: String, for played: Int, _ db: Database) throws -> Bool {
        if try SongEntity.fetchOne(db, key: play.songId) == nil {
            guard let song = newSong(play.songId) else { return false }
            try song.insert(db, onConflict: .ignore)
        }
        try db.execute(
            sql: "INSERT OR IGNORE INTO event (song_id, timestamp, play_time) VALUES (?, ?, ?)",
            arguments: [play.songId, timestamp, played])
        guard db.changesCount > 0 else { return false }
        try Self.addTime(played, to: play.songId, db)
        let month = Calendar.current.dateComponents([.year, .month], from: Date(timeIntervalSince1970: Double(play.time) / 1000))
        try DatabaseService.addPlayCount(songId: play.songId, year: month.year ?? 0, month: month.month ?? 0, db: db)
        return true
    }

    private static func addTime(_ time: Int, to songId: String, _ db: Database) throws {
        try db.execute(sql: "UPDATE song SET total_play_time = total_play_time + ? WHERE id = ?", arguments: [time, songId])
    }

    /// The row of a song this iPhone doesn't have. Nil without its title.
    private func newSong(_ id: String) -> SongEntity? {
        guard let details = songs[id], case .text(let title)? = details["title"] else { return nil }
        func text(_ name: String) -> String? {
            guard case .text(let text)? = details[name] else { return nil }
            return text
        }
        var duration = 0
        if case .number(let seconds)? = details["duration"] { duration = Int(exactly: seconds.rounded(.down)) ?? 0 }
        return SongEntity(
            id: id,
            title: title,
            artistName: text("artist"),
            albumName: text("album"),
            duration: duration,
            thumbnailUrl: text("thumbnail"),
            liked: false,
            totalPlayTime: 0,
            inLibrary: nil,
            libraryAddToken: "",
            libraryRemoveToken: "",
            isEpisode: details["episode"] == .bool(true),
            isUploaded: details["uploaded"] == .bool(true),
            isVideo: details["video"] == .bool(true),
            createDate: Date(),
            modifyDate: Date()
        )
    }

    private static func timestamp(_ time: Int, _ db: Database) throws -> String? {
        try String.fetchOne(db, sql: "SELECT \(timestampSQL)", arguments: [time / 1000, time % 1000])
    }
}
