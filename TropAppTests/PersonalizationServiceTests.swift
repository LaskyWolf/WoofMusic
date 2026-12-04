import XCTest
@testable import Trop

/// Merging radio songs into Daily Discover, and reading song details from a `player` answer.
final class PersonalizationServiceTests: XCTestCase {
    private func song(_ id: String) -> SongItem {
        SongItem(videoId: id, title: id, artists: [], duration: 0, isExplicit: false)
    }

    func testDuplicateSongsAreSkipped() {
        var items: [YTItem] = []
        var seen = Set<String>()
        PersonalizationService.appendUnseen([song("a"), song("b"), song("a")], to: &items, seen: &seen, limit: 10)
        XCTAssertEqual(items.map(\.id), ["a", "b"])
        XCTAssertEqual(seen, ["a", "b"])
    }

    func testSongsPastTheLimitStayUnseen() {
        var items: [YTItem] = []
        var seen = Set<String>()
        PersonalizationService.appendUnseen([song("a"), song("b"), song("c")], to: &items, seen: &seen, limit: 2)
        XCTAssertEqual(items.map(\.id), ["a", "b"])
        XCTAssertEqual(seen, ["a", "b"])
    }

    func testALaterRadioAddsOnlyNewSongs() {
        var items: [YTItem] = []
        var seen = Set<String>()
        PersonalizationService.appendUnseen([song("a"), song("b"), song("c")], to: &items, seen: &seen, limit: 2)
        PersonalizationService.appendUnseen([song("b"), song("c"), song("d")], to: &items, seen: &seen, limit: 4)
        XCTAssertEqual(items.map(\.id), ["a", "b", "c", "d"])
    }

    func testPlayerAnswerGivesTitleAuthorLengthAndLastThumbnail() throws {
        let json: [String: Any] = [
            "videoDetails": [
                "title": "Night Drive",
                "author": "Band",
                "lengthSeconds": "215",
                "thumbnail": ["thumbnails": [["url": "small.jpg"], ["url": "large.jpg"]]]
            ]
        ]
        let metadata = try XCTUnwrap(PersonalizationService.songMetadata(fromPlayer: json))
        XCTAssertEqual(metadata.title, "Night Drive")
        XCTAssertEqual(metadata.artistName, "Band")
        XCTAssertEqual(metadata.duration, 215)
        XCTAssertEqual(metadata.thumbnailUrl, "large.jpg")
        XCTAssertNil(metadata.albumName)
    }

    func testMissingOrBadFieldsFallBack() throws {
        let json: [String: Any] = ["videoDetails": ["title": "Night Drive", "lengthSeconds": "soon"]]
        let metadata = try XCTUnwrap(PersonalizationService.songMetadata(fromPlayer: json))
        XCTAssertNil(metadata.artistName)
        XCTAssertNil(metadata.thumbnailUrl)
        XCTAssertEqual(metadata.duration, 0)
    }

    func testAnswerWithoutATitleGivesNothing() {
        XCTAssertNil(PersonalizationService.songMetadata(fromPlayer: ["videoDetails": ["title": ""]]))
        XCTAssertNil(PersonalizationService.songMetadata(fromPlayer: ["videoDetails": ["author": "Band"]]))
        XCTAssertNil(PersonalizationService.songMetadata(fromPlayer: [:]))
    }
}
