import XCTest
@testable import Trop

/// The album page's kind line, built from the album's year, song count and length.
@MainActor
final class AlbumDetailViewTests: XCTestCase {
    private func album(year: Int?, songCount: Int, duration: Int) -> AlbumDetailInfo {
        AlbumDetailInfo(
            title: "Midnight Drive",
            artists: [YTArtist(name: "Nova", id: "UC1")],
            year: year,
            songCount: songCount,
            duration: duration,
            thumbnailUrl: nil,
            playlistId: nil,
            browseId: "MPREb_test",
            songs: []
        )
    }

    func testKindLineListsYearSongsAndLength() {
        let line = AlbumDetailView.kindLine(for: album(year: 2024, songCount: 12, duration: 2730))
        XCTAssertEqual(line, "Album · 2024 · 12 songs · 45:30")
    }

    func testKindLineUsesSingularForOneSong() {
        XCTAssertEqual(AlbumDetailView.kindLine(for: album(year: nil, songCount: 1, duration: 0)), "Album · 1 song")
    }

    func testKindLineIsOnlyTheKindWhenNothingIsKnown() {
        XCTAssertEqual(AlbumDetailView.kindLine(for: album(year: nil, songCount: 0, duration: 0)), "Album")
    }

    func testNewViewModelStartsLoadingAndUnsaved() {
        let model = AlbumDetailViewModel(browseId: "MPREb_test")
        XCTAssertEqual(model.browseId, "MPREb_test")
        XCTAssertTrue(model.isLoading)
        XCTAssertNil(model.album)
        XCTAssertNil(model.error)
        XCTAssertFalse(model.isSaved)
    }
}
