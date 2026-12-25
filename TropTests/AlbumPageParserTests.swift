import XCTest
@testable import TropLogic

/// An album page's header in both layouts, its playlist id and its track covers.
final class AlbumPageParserTests: XCTestCase {
    private func text(_ values: String...) -> [String: Any] { ["runs": values.map { ["text": $0] }] }

    func testLegacyHeader() {
        let json: [String: Any] = [
            "header": ["musicDetailHeaderRenderer": [
                "title": text("Night Drive"),
                "subtitle": text("Album", " • ", "2013"),
                "secondSubtitle": text("12 songs", " • ", "48 minutes"),
                "menu": ["menuRenderer": ["items": [
                    ["menuNavigationItemRenderer": ["navigationEndpoint": ["watchEndpoint": ["playlistId": "OLAK1"]]]]
                ]]]
            ]]
        ]
        let info = AlbumPageParser.parse(json, browseId: "MPREb_1")
        XCTAssertEqual(info.title, "Night Drive")
        XCTAssertEqual(info.year, 2013)
        XCTAssertEqual(info.songCount, 12)
        XCTAssertEqual(info.duration, 48 * 60)
        XCTAssertEqual(info.playlistId, "OLAK1")
        XCTAssertEqual(info.browseId, "MPREb_1")
    }

    func testATrackWithoutArtistsGetsTheAlbums() {
        let artist: [String: Any] = ["text": "Daft Punk", "navigationEndpoint": ["browseEndpoint": ["browseId": "UC1"]]]
        let track: [String: Any] = ["musicResponsiveListItemRenderer": [
            "playlistItemData": ["videoId": "v1"],
            "flexColumns": [["musicResponsiveListItemFlexColumnRenderer": ["text": text("Aerodynamic")]]]
        ]]
        let json: [String: Any] = [
            "header": ["musicDetailHeaderRenderer": ["title": text("Discovery"), "subtitle": ["runs": [["text": "Album"], ["text": " • "], artist]]]],
            "contents": ["twoColumnBrowseResultsRenderer": ["secondaryContents": ["sectionListRenderer": ["contents": [
                ["musicShelfRenderer": ["contents": [track]]]
            ]]]]]
        ]
        let info = AlbumPageParser.parse(json, browseId: "MPREb_3")
        XCTAssertEqual(info.songs.first?.artists.map(\.name), ["Daft Punk"])
    }

    func testFallbacks() {
        let json: [String: Any] = [
            "microformat": ["microformatDataRenderer": ["urlCanonical": "https://music.youtube.com/playlist?list=OLAK2"]]
        ]
        let info = AlbumPageParser.parse(json, browseId: "MPREb_2")
        XCTAssertEqual(info.title, "Unknown Album")
        XCTAssertEqual(info.playlistId, "OLAK2")
        XCTAssertNil(info.year)
        XCTAssertEqual(info.songCount, 0)
    }
}
