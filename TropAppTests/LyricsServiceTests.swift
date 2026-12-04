import XCTest
@testable import Trop

/// How a song's title, artist and album are cleaned before asking the lyrics providers.
final class LyricsServiceTests: XCTestCase {
    func testChannelUploadsSplitArtistFromTitle() {
        let result = LyricsService.extractArtistTitle(from: "Queen - Bohemian Rhapsody", channelArtist: "Queen Official")
        XCTAssertEqual(result.title, "Bohemian Rhapsody")
        XCTAssertEqual(result.artist, "Queen")
    }

    func testDashVariantsAlsoSplit() {
        let result = LyricsService.extractArtistTitle(from: "Queen — Bohemian Rhapsody", channelArtist: "QueenVEVO")
        XCTAssertEqual(result.title, "Bohemian Rhapsody")
        XCTAssertEqual(result.artist, "Queen")
    }

    func testRealArtistsKeepTheWholeTitle() {
        let result = LyricsService.extractArtistTitle(from: "Queen - Bohemian Rhapsody", channelArtist: "Queen")
        XCTAssertEqual(result.title, "Queen - Bohemian Rhapsody")
        XCTAssertNil(result.artist)
    }

    func testAnEmptySideDoesNotSplit() {
        let result = LyricsService.extractArtistTitle(from: " - Bohemian Rhapsody", channelArtist: "Queen Official")
        XCTAssertEqual(result.title, " - Bohemian Rhapsody")
        XCTAssertNil(result.artist)
    }

    func testTitleLosesBracketedExtras() {
        XCTAssertEqual(LyricsService.cleanTitle("Song (Official Video) [HD]"), "Song")
        XCTAssertEqual(LyricsService.cleanTitle("【MV】Song「Live」"), "Song")
    }

    func testTitleIsCutAtTheFirstMarker() {
        XCTAssertEqual(LyricsService.cleanTitle("Song | Lyrics"), "Song")
        XCTAssertEqual(LyricsService.cleanTitle("Song ♪ extra"), "Song")
        XCTAssertEqual(LyricsService.cleanTitle("Song LYRICS"), "Song")
    }

    func testPlainTitleIsOnlyTrimmed() {
        XCTAssertEqual(LyricsService.cleanTitle("  Bohemian Rhapsody  "), "Bohemian Rhapsody")
    }

    func testArtistLosesTopicSuffix() {
        XCTAssertEqual(LyricsService.cleanArtist("Queen - Topic"), "Queen")
        XCTAssertEqual(LyricsService.cleanArtist("Queen-Topic"), "Queen")
    }

    func testArtistListIsTrimmedAndEmptyPartsDropped() {
        XCTAssertEqual(LyricsService.cleanArtist(" Queen , David Bowie ,, "), "Queen, David Bowie")
        XCTAssertEqual(LyricsService.cleanArtist("Topic"), "")
    }

    func testAlbumLosesBracketedExtras() {
        XCTAssertEqual(LyricsService.cleanAlbum("A Night at the Opera (Deluxe) [2011 Remaster]"), "A Night at the Opera")
        XCTAssertEqual(LyricsService.cleanAlbum("Innuendo"), "Innuendo")
    }
}
