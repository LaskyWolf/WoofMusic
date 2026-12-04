import XCTest
@testable import TropLogic

/// How a list row from YouTube Music becomes an album, artist, playlist, podcast or episode.
final class YTItemTests: XCTestCase {
    private func runs(_ texts: [String]) -> [String: Any] {
        ["text": ["runs": texts.map { ["text": $0] }]]
    }

    private func row(title: String, subtitle: [String], browseId: String? = nil, pageType: String? = nil, videoId: String? = nil) -> [String: Any] {
        var renderer: [String: Any] = [
            "flexColumns": [
                ["musicResponsiveListItemFlexColumnRenderer": runs([title])],
                ["musicResponsiveListItemFlexColumnRenderer": runs(subtitle)]
            ]
        ]
        if let browseId {
            var browse: [String: Any] = ["browseId": browseId]
            if let pageType {
                browse["browseEndpointContextSupportedConfigs"] = ["browseEndpointContextMusicConfig": ["pageType": pageType]]
            }
            renderer["navigationEndpoint"] = ["browseEndpoint": browse]
        }
        if let videoId { renderer["playlistItemData"] = ["videoId": videoId] }
        return renderer
    }

    func testEpisodeSplitsViewsFromDate() {
        let episode = EpisodeItem.from(row(title: "Ep 4", subtitle: ["Mar 3, 2026", " • ", "12K views", " • ", "45:10"], videoId: "ep4"))
        XCTAssertEqual(episode?.publishDate, "Mar 3, 2026")
        XCTAssertEqual(episode?.viewsText, "12K views")
    }

    func testAlbumTakesItsYear() {
        let album = YTItem.fromResponsiveListItem(row(
            title: "Night Drive", subtitle: ["Album", " • ", "Mira Vale", " • ", "2021"], browseId: "MPREb_1", pageType: "MUSIC_PAGE_TYPE_ALBUM"
        ))
        guard case .album(let item)? = album else { return XCTFail("Not an album: \(String(describing: album))") }
        XCTAssertEqual(item.browseId, "MPREb_1")
        XCTAssertEqual(item.title, "Night Drive")
        XCTAssertEqual(item.year, 2021)
    }

    func testPageTypes() {
        let artist = YTItem.fromResponsiveListItem(row(title: "Mira Vale", subtitle: ["Artist"], browseId: "UC1", pageType: "MUSIC_PAGE_TYPE_ARTIST"))
        XCTAssertEqual(artist?.id, "UC1")
        guard case .artist? = artist else { return XCTFail("Not an artist") }
        let playlist = YTItem.fromResponsiveListItem(row(
            title: "Drive", subtitle: ["Oto", " • ", "20 songs"], browseId: "VLPL1", pageType: "MUSIC_PAGE_TYPE_PLAYLIST"
        ))
        guard case .playlist(let item)? = playlist else { return XCTFail("Not a playlist") }
        XCTAssertEqual(item.author, "Oto")
        let show = YTItem.fromResponsiveListItem(row(title: "Show", subtitle: ["Podcast"], browseId: "MPSP1", pageType: "MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE"))
        guard case .podcast? = show else { return XCTFail("Not a podcast") }
    }

    func testEpisodeNamesItsShow() {
        let episode = YTItem.fromResponsiveListItem(row(title: "Part 1", subtitle: ["Episode", " • ", "The Show"], videoId: "v1"))
        guard case .episode(let item)? = episode else { return XCTFail("Not an episode: \(String(describing: episode))") }
        XCTAssertEqual(item.videoId, "v1")
        XCTAssertEqual(item.artists.map(\.name), ["The Show"])
    }

    func testRowsWithoutPageTypeGoByBrowseId() {
        XCTAssertEqual(YTItem.fromResponsiveListItem(row(title: "Liked", subtitle: [], browseId: "VLLM"))?.id, "VLLM")
        guard case .artist? = YTItem.fromResponsiveListItem(row(title: "A", subtitle: [], browseId: "UC2")) else { return XCTFail("Not an artist") }
        guard case .album? = YTItem.fromResponsiveListItem(row(title: "B", subtitle: [], browseId: "MPREb_2")) else { return XCTFail("Not an album") }
        XCTAssertNil(YTItem.fromResponsiveListItem(row(title: "C", subtitle: [], browseId: "FEmusic_home")))
        XCTAssertNil(YTItem.fromResponsiveListItem([:]))
    }

    /// Song rows take the album only from a run that opens an album page.
    func testAlbumRuns() throws {
        func run(_ text: String) throws -> [String: Any] {
            try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        }
        let cases: [(String, String?)] = [
            (#"{"text":"A","navigationEndpoint":{"browseEndpoint":{"browseId":"MPREb_x"}}}"#, "MPREb_x"),
            (#"{"text":"A","navigationEndpoint":{"browseEndpoint":{"browseId":"OLAK5uy_a","# +
             #""browseEndpointContextSupportedConfigs":{"browseEndpointContextMusicConfig":{"pageType":"MUSIC_PAGE_TYPE_ALBUM"}}}}}"#,
             "OLAK5uy_a"),
            (#"{"text":"B","navigationEndpoint":{"browseEndpoint":{"browseId":"UCabc","# +
             #""browseEndpointContextSupportedConfigs":{"browseEndpointContextMusicConfig":{"pageType":"MUSIC_PAGE_TYPE_ARTIST"}}}}}"#,
             nil),
            (#"{"text":"3:45"}"#, nil),
            (#"{"text":"S","navigationEndpoint":{"watchEndpoint":{"videoId":"abc"}}}"#, nil)
        ]
        for (text, want) in cases {
            XCTAssertEqual(albumBrowseId(try run(text)), want, text)
        }
    }
}
