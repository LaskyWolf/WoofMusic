import Foundation
import GRDB
import XCTest
@testable import Trop

/// SQL helpers and play counts, on an in-memory copy of the app's schema.
final class DatabaseServiceTests: XCTestCase {
    private func makeDatabase() throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        var migrator = DatabaseMigrator()
        DatabaseService.registerMigrations(&migrator)
        try migrator.migrate(queue)
        return queue
    }

    private func song(_ id: String) -> SongEntity {
        SongEntity.merging(existing: nil, id: id, title: "Song \(id)", artistName: "Band", albumName: nil, duration: 200, thumbnailUrl: nil)
    }

    func testPlaceholdersMatchTheCount() {
        XCTAssertEqual(DatabaseService.placeholders(count: 3), "?,?,?")
        XCTAssertEqual(DatabaseService.placeholders(count: 1), "?")
        XCTAssertEqual(DatabaseService.placeholders(count: 0), "")
        XCTAssertEqual(DatabaseService.placeholders(count: -2), "")
    }

    func testChunksKeepOrderAndPutTheRestLast() {
        XCTAssertEqual(DatabaseService.chunked(["a", "b", "c", "d", "e"], size: 2), [["a", "b"], ["c", "d"], ["e"]])
        XCTAssertEqual(DatabaseService.chunked(["a", "b"], size: 2), [["a", "b"]])
        XCTAssertEqual(DatabaseService.chunked([]), [])
    }

    func testSpeedDialRowReadsBackAsSaved() throws {
        let db = try makeDatabase()
        let item = SongItem(videoId: "v1", title: "Night Drive", artists: [YTArtist(name: "Band", id: nil)], duration: 157, isExplicit: false)
        var pinned = SpeedDialEntry(song: item)
        pinned.thumbnailUrl = nil
        try db.write { try pinned.insert($0) }
        let read = try db.read { try SpeedDialEntry.fetchOne($0, key: "v1") }
        XCTAssertEqual(read?.title, "Night Drive")
        XCTAssertEqual(read?.artist, "Band")
        XCTAssertNil(read?.thumbnailUrl)
        XCTAssertEqual(read?.duration, 157)
    }

    func testANewLikeGoesToTheTopAndAnOldOneStays() throws {
        let db = try makeDatabase()
        let past = Date(timeIntervalSince1970: 1_000_000)
        var entity = song("a")
        entity.createDate = past
        try db.write { try entity.insert($0) }
        entity.liked = true
        try db.write { try TropLibraryStore.save(entity.toSync(), in: $0) }
        let liked = try XCTUnwrap(db.read { try SongEntity.fetchOne($0, key: "a") })
        XCTAssertGreaterThan(liked.createDate, past)
        try db.write { try TropLibraryStore.save(entity.toSync(), in: $0) }
        XCTAssertEqual(try db.read { try SongEntity.fetchOne($0, key: "a") }?.createDate, past)
    }

    func testAddedSongsGoOnTopOrAtTheEndInTheirOrder() throws {
        let db = try makeDatabase()
        let order = try db.write { db in
            for id in ["a", "b", "1", "2", "3", "z"] { try song(id).insert(db) }
            try PlaylistEntity.merging(existing: nil, id: "p", browseId: nil, name: "P", remoteSongCount: 0, thumbnailUrl: nil).insert(db)
            try TropLibraryStore.insert(["a", "b"], into: "p", onTop: true, in: db)
            try TropLibraryStore.insert(["1", "2", "b", "3"], into: "p", onTop: true, in: db)
            try TropLibraryStore.insert(["z", "a"], into: "p", onTop: false, in: db)
            return try String.fetchAll(db, sql: "SELECT song_id FROM playlist_song_map WHERE playlist_id = 'p' ORDER BY position")
        }
        XCTAssertEqual(order, ["1", "2", "3", "a", "b", "z"])
    }

    func testDefaultChunkHoldsFiveHundred() {
        let ids = (0..<1_001).map(String.init)
        XCTAssertEqual(DatabaseService.chunked(ids).map(\.count), [500, 500, 1])
    }

    func testMigrationsBuildTheTablesTheQueriesUse() throws {
        let db = try makeDatabase()
        try db.read { db in
            for table in ["song", "event", "play_count", "downloaded_track", "deleted_play"] {
                XCTAssertTrue(try db.tableExists(table), table)
            }
        }
    }

    func testPlaysInTheSameMonthAddUp() throws {
        let db = try makeDatabase()
        try db.write { db in
            try DatabaseService.addPlayCount(songId: "a", year: 2026, month: 3, db: db)
            try DatabaseService.addPlayCount(songId: "a", year: 2026, month: 3, db: db)
            try DatabaseService.addPlayCount(songId: "a", year: 2026, month: 4, db: db)
        }
        try db.read { db in
            let march = try Int.fetchOne(db, sql: "SELECT count FROM play_count WHERE song_id = 'a' AND month = 3")
            let april = try Int.fetchOne(db, sql: "SELECT count FROM play_count WHERE song_id = 'a' AND month = 4")
            XCTAssertEqual(march, 2)
            XCTAssertEqual(april, 1)
        }
    }

    func testSongMapHasOnlyTheSavedSongs() throws {
        let db = try makeDatabase()
        try db.write { db in
            try song("a").insert(db)
            try song("b").insert(db)
        }
        let map = try db.read { db in
            try DatabaseService.fetchSongMapByIds(["a", "missing"], db: db)
        }
        XCTAssertEqual(Set(map.keys), ["a"])
        XCTAssertEqual(map["a"]?.title, "Song a")
        XCTAssertEqual(map["a"]?.artistName, "Band")
    }

    func testNoIdsMakeAnEmptySongMap() throws {
        let db = try makeDatabase()
        let map = try db.read { db in try DatabaseService.fetchSongMapByIds([], db: db) }
        XCTAssertTrue(map.isEmpty)
    }

    func testSortNamesAreTheirIds() {
        XCTAssertEqual(LibrarySongSort.allCases.count, 4)
        for sort in LibrarySongSort.allCases {
            XCTAssertEqual(sort.id, sort.rawValue)
            XCTAssertEqual(sort.displayName, sort.rawValue)
        }
    }
}
