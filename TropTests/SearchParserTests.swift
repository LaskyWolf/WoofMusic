import XCTest
@testable import TropLogic

/// Search results: titled shelves, untitled rows grouped by kind, both layouts, and the section order.
final class SearchParserTests: XCTestCase {
    private func row(_ title: String, browseId: String) -> [String: Any] {
        ["musicResponsiveListItemRenderer": [
            "flexColumns": [["musicResponsiveListItemFlexColumnRenderer": ["text": ["runs": [["text": title]]]]]],
            "navigationEndpoint": ["browseEndpoint": ["browseId": browseId]]
        ]]
    }

    func testArtistSearch() {
        XCTAssertTrue(SearchParser.isSearch("adele", forArtist: "Adele"))
        XCTAssertTrue(SearchParser.isSearch("weeknd", forArtist: "The Weeknd"))
        XCTAssertTrue(SearchParser.isSearch("ac dc", forArtist: "AC/DC"))
        XCTAssertTrue(SearchParser.isSearch("beyonce", forArtist: "Beyoncé"))
        XCTAssertFalse(SearchParser.isSearch("blinding lights", forArtist: "The Weeknd"))
        XCTAssertFalse(SearchParser.isSearch("blinding lights the weeknd", forArtist: "The Weeknd"))
        XCTAssertFalse(SearchParser.isSearch("!!!", forArtist: "Adele"))
    }

    func testSuggestionsSkipSongRows() {
        let answer = #"{"contents":[{"searchSuggestionsSectionRenderer":{"contents":["#
            + #"{"searchSuggestionRenderer":{"navigationEndpoint":{"searchEndpoint":{"query":"cats"}}}},"#
            + #"{"historySuggestionRenderer":{"navigationEndpoint":{"searchEndpoint":{"query":"cat videos"}}}},"#
            + #"{"musicResponsiveListItemRenderer":{}}]}}]}"#
        XCTAssertEqual(SearchParser.parseSuggestions(Data(answer.utf8)), ["cats", "cat videos"])
        XCTAssertTrue(SearchParser.parseSuggestions(Data("<html>".utf8)).isEmpty)
    }

    func testMovingVideosLeaveTheSongs() {
        func song(_ id: String, _ title: String, isVideo: Bool) -> YTItem {
            .song(SongItem(videoId: id, title: title, artists: [YTArtist(name: "Mira")], duration: 200, isExplicit: false, isVideo: isVideo))
        }
        let track = song("song", "Night Drive", isVideo: false)
        let video = song("video", "Night Drive (Official Video)", isVideo: true)
        let live = song("live", "Night Drive (Live)", isVideo: true)
        func moved(top: YTItem) -> [[String]] {
            SearchParser.movingVideos(in: [
                SearchSection(title: SearchParser.topResultTitle, items: [top]),
                SearchSection(title: "Songs", items: [track, video, live])
            ]).map { $0.items.map(\.id) }
        }
        XCTAssertEqual(moved(top: video), [["song"], ["video", "live"]])
        XCTAssertEqual(moved(top: live), [["live"], ["song"], ["live", "video"]])
    }

    private func tabbed(_ sections: [[String: Any]]) -> [String: Any] {
        ["contents": ["tabbedSearchResultsRenderer": ["tabs": [
            ["tabRenderer": ["content": ["sectionListRenderer": ["contents": sections]]]]
        ]]]]
    }

    func testShelvesAreTitledOrGrouped() {
        let titled: [String: Any] = ["musicShelfRenderer": [
            "title": ["runs": [["text": "Albums"]]],
            "contents": [row("Night Drive", browseId: "MPREb_1")]
        ]]
        let untitled: [String: Any] = ["itemSectionRenderer": ["contents": [
            row("Mira Vale", browseId: "UC1"), row("Liked", browseId: "VLLM"), row("Oto", browseId: "UC2")
        ]]]
        let sections = SearchParser.parseSearchResults(from: tabbed([untitled, titled]))
        XCTAssertEqual(sections.map(\.title), ["Albums", "Artists", "Playlists"])
        XCTAssertEqual(sections[1].items.map(\.id), ["UC1", "UC2"])
    }

    func testPlainSectionListAndEmptyResponses() {
        let json: [String: Any] = ["contents": ["sectionListRenderer": ["contents": [
            ["musicShelfRenderer": ["title": ["runs": [["text": "Artists"]]], "contents": [row("A", browseId: "UC3")]]],
            ["musicShelfRenderer": ["title": ["runs": [["text": "Empty"]]], "contents": []]]
        ]]]]
        XCTAssertEqual(SearchParser.parseSearchResults(from: json).map(\.title), ["Artists"])
        XCTAssertTrue(SearchParser.parseSearchResults(from: [:]).isEmpty)
    }

    private func card(_ title: String, nav: [String: Any]) -> [String: Any] {
        ["musicCardShelfRenderer": [
            "title": ["runs": [["text": title]]],
            "subtitle": ["runs": [["text": "Song"], ["text": " • "], ["text": "Mira"], ["text": " • "], ["text": "3:05"]]],
            "onTap": nav
        ]]
    }

    private func topItem(_ title: String, nav: [String: Any]) -> YTItem? {
        SearchParser.parseSearchResults(from: tabbed([card(title, nav: nav)])).first?.items.first
    }

    func testTopResultCard() {
        let song = topItem("Night Drive", nav: ["watchEndpoint": ["videoId": "v1", "playlistId": "RD1"]])
        guard case .song(let track)? = song else { return XCTFail("expected a song") }
        XCTAssertEqual(track.videoId, "v1")
        XCTAssertEqual(track.duration, 185)
        XCTAssertEqual(track.playlistId, "RD1")

        func page(_ browseId: String, _ pageType: String? = nil) -> [String: Any] {
            var browse: [String: Any] = ["browseId": browseId]
            if let pageType {
                browse["browseEndpointContextSupportedConfigs"] = ["browseEndpointContextMusicConfig": ["pageType": pageType]]
            }
            return ["browseEndpoint": browse]
        }
        XCTAssertEqual(topItem("Album", nav: page("X1", "MUSIC_PAGE_TYPE_ALBUM"))?.id, "X1")
        guard case .playlist(let list)? = topItem("Mix", nav: page("VLPL9")) else { return XCTFail("expected a playlist") }
        XCTAssertEqual(list.id, "PL9")
        guard case .artist? = topItem("Mira", nav: page("MPCH1")) else { return XCTFail("expected an artist") }
        guard case .podcast? = topItem("Show", nav: page("MPSP1", "MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE")) else {
            return XCTFail("expected a podcast")
        }
        XCTAssertNil(topItem("Unknown", nav: page("ZZ1")))
    }

    func testSongsUnderTheArtistCardCarryThatArtist() {
        let song: [String: Any] = ["musicResponsiveListItemRenderer": [
            "videoId": "v1",
            "flexColumns": [["musicResponsiveListItemFlexColumnRenderer": ["text": ["runs": [["text": "Night Drive"]]]]]]
        ]]
        var artist = card("Mira", nav: ["browseEndpoint": ["browseId": "UC1"]])
        var shelf = artist["musicCardShelfRenderer"] as? [String: Any] ?? [:]
        shelf["contents"] = [song]
        artist["musicCardShelfRenderer"] = shelf
        let items = SearchParser.parseSearchResults(from: tabbed([artist])).first?.items ?? []
        guard items.count == 2, case .song(let track) = items[1] else { return XCTFail("expected the artist and a song") }
        XCTAssertEqual(track.artists, [YTArtist(name: "Mira", id: "UC1")])
    }
}
