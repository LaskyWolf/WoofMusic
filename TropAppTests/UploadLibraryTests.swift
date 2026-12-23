import GRDB
import XCTest
@testable import Trop

/// Saving the account's uploads.
final class UploadLibraryTests: XCTestCase {
    private func upload(_ id: String) -> UploadedSong {
        UploadedSong(videoId: id, entityId: nil, title: id, artists: ["Rex"], album: nil, duration: 10, thumbnailUrl: nil)
    }

    func testUploadsGoneFromTheAccountLeaveTheLibrary() throws {
        let queue = try DatabaseQueue()
        var migrator = DatabaseMigrator()
        DatabaseService.registerMigrations(&migrator)
        try migrator.migrate(queue)
        let saved = try queue.write { db -> [String] in
            try UploadLibrary.save([upload("a"), upload("b")], in: db)
            try UploadLibrary.save([upload("b")], in: db)
            return try String.fetchAll(db, sql: "SELECT id FROM song WHERE is_uploaded = 1 AND in_library IS NOT NULL")
        }
        XCTAssertEqual(saved, ["b"])
    }
}
