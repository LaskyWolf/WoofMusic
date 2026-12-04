//
//  PlayWeek.swift
//  Trop
//
//  Merges the synced plays. `docs/play-sync.md` explains the rules, and
//  `scripts/check_play_sync.py` runs this file, so it can only use Foundation and SyncState.swift.
//

import Foundation

/// One week of an account's plays.
struct PlayWeek: Equatable, Sendable {
    static let format = 1
    /// How long a deleted play lasted.
    static let deleted = -1
    private static let length = 604_800_000
    /// The database's dates have four-digit years, so the weeks end before the year 10000.
    static let last = 253_402_300_800_000 / length - 1

    /// How long each play lasted, in milliseconds. `key(_:_:)` makes the keys.
    var plays: [String: Int] = [:]
    var songs: [String: SyncValues] = [:]
    /// The format, and the keys this app doesn't know.
    var rest: SyncValues = [:]

    /// Songs with a play that wasn't deleted.
    var playedSongs: Set<String> {
        Set(plays.filter { $0.value > Self.deleted }.keys.compactMap { Self.songId(in: $0) })
    }

    /// The JSON to save.
    var values: SyncValues {
        var values = rest
        values["plays"] = .object(plays.mapValues { SyncValue.number(Double($0)) })
        values["songs"] = .object(songs.mapValues { SyncValue.object($0) })
        return values
    }

    /// This iPhone's week merged into the account's.
    func merged(into remote: PlayWeek) -> PlayWeek {
        var merged = remote
        merged.plays.merge(plays) { Self.longer($0, $1) }
        merged.songs.merge(songs) { theirs, _ in theirs }
        let played = merged.playedSongs
        merged.songs = merged.songs.filter { played.contains($0.key) }
        return merged
    }

    /// A deleted play stays deleted.
    static func longer(_ one: Int, _ other: Int) -> Int {
        one == deleted || other == deleted ? deleted : max(one, other)
    }

    // MARK: - Keys and times

    static func week(of time: Int) -> Int { time / length }

    static func start(of week: Int) -> Int { week * length }

    static func key(_ time: Int, _ songId: String) -> String { "\(time) \(songId)" }

    /// Nil if the key isn't a play of that week.
    static func play(_ key: String, in week: Int) -> (time: Int, songId: String)? {
        guard let songId = Self.songId(in: key), !songId.isEmpty,
              let time = Int(key.prefix(while: { $0 != " " })), time >= 0,
              Self.week(of: time) == week, Self.key(time, songId) == key else { return nil }
        return (time, songId)
    }

    private static func songId(in key: String) -> String? {
        key.firstIndex(of: " ").map { String(key[key.index(after: $0)...]) }
    }

    /// Reads `timestamp`, such as "2026-10-02 12:34:56.789" in UTC, as milliseconds since 1970.
    /// SQLite converts the times both ways, because a `Date` can be a millisecond off.
    static let timeSQL =
        "(CAST(strftime('%s', substr(timestamp, 1, 19)) AS INTEGER) * 1000 + CAST(substr(timestamp, 21, 3) AS INTEGER))"
    /// Writes a time the way GRDB saves a `Date`. Its arguments are the seconds and the milliseconds left over.
    static let timestampSQL = "strftime('%Y-%m-%d %H:%M:%S', ?, 'unixepoch') || printf('.%03d', ?)"
}

extension PlayWeek {
    /// Nil if a play or a song isn't what it should be.
    init?(_ values: SyncValues) {
        self.init()
        for (name, value) in values {
            switch (name, value) {
            case ("plays", .object(let object)):
                for (key, value) in object {
                    guard case .number(let number) = value, let time = Int(exactly: number) else { return nil }
                    plays[key] = time
                }
            case ("songs", .object(let object)):
                for (id, value) in object {
                    guard case .object(let song) = value else { return nil }
                    songs[id] = song
                }
            case ("plays", _), ("songs", _):
                return nil
            default:
                rest[name] = value
            }
        }
    }
}
