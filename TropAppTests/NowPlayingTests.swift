import XCTest
@testable import Trop

/// How artist names from YouTube are cleaned for the player, and the fallback cover.
@MainActor
final class NowPlayingTests: XCTestCase {
    func testTopicSuffixIsRemoved() {
        XCTAssertEqual(cleanArtistDisplay("Daft Punk - Topic"), "Daft Punk")
        XCTAssertEqual(cleanArtistDisplay("Daft Punk - topic"), "Daft Punk")
    }

    func testTrailingYearIsRemoved() {
        XCTAssertEqual(cleanArtistDisplay("Pup (2021)"), "Pup")
        XCTAssertEqual(cleanArtistDisplay("Pup [2021]"), "Pup")
    }

    func testSeparatorsBecomeCommas() {
        XCTAssertEqual(cleanArtistDisplay("Simon & Garfunkel"), "Simon, Garfunkel")
        XCTAssertEqual(cleanArtistDisplay("Pup | Rex · Ace"), "Pup, Rex, Ace")
    }

    func testCountsLabelsAndYearsAreDropped() {
        XCTAssertEqual(cleanArtistDisplay("Pup • 1.2M views"), "Pup")
        XCTAssertEqual(cleanArtistDisplay("Pup • Song • 2021"), "Pup")
        XCTAssertEqual(cleanArtistDisplay("Pup • 12,345"), "Pup")
    }

    func testOnlyJunkGivesAnEmptyName() {
        XCTAssertEqual(cleanArtistDisplay("Song"), "")
        XCTAssertEqual(cleanArtistDisplay("   "), "")
    }

    func testArtistListSkipsEmptyNames() {
        let artists = [YTArtist(name: "Pup - Topic", id: nil), YTArtist(name: "views", id: nil), YTArtist(name: "Rex", id: "UC1")]
        XCTAssertEqual(artistDisplayString(from: artists), "Pup, Rex")
        XCTAssertEqual(artistDisplayString(from: []), "")
    }

    func testFallbackCoverNamesTheSong() {
        let url = NowPlaying.artworkURL(for: "abc123")
        XCTAssertTrue(url.hasPrefix("https://"))
        XCTAssertTrue(url.contains("abc123"))
    }

    func testPreviousRestartsAfterFiveSecondsOrOnTheFirstSong() {
        XCTAssertFalse(NowPlaying.previousRestarts(at: 3, hasPrevious: true))
        XCTAssertFalse(NowPlaying.previousRestarts(at: 5, hasPrevious: true))
        XCTAssertTrue(NowPlaying.previousRestarts(at: 5.1, hasPrevious: true))
        XCTAssertTrue(NowPlaying.previousRestarts(at: 0, hasPrevious: false))
    }

    func testAShuffledListGetsItsOwnOrderBack() {
        let np = NowPlaying.shared
        let list = ["a", "b", "c"].map { SongItem(videoId: $0, title: $0, artists: [], duration: 0, isExplicit: false) }
        np.setQueue([list[2], list[0], list[1]], startIndex: 0, unshuffled: list)
        defer { np.setQueue([], startIndex: 0) }
        XCTAssertTrue(np.isShuffleOn)
        np.disableShuffle()
        XCTAssertEqual(np.queueSongs.map(\.videoId), ["a", "b", "c"])
        XCTAssertEqual(np.queueIndex, 2)
    }
}
