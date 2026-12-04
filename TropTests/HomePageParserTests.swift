import XCTest
@testable import TropLogic

/// How the Home and Explore pages from YouTube Music become chips, shelves and moods.
final class HomePageParserTests: XCTestCase {
    private func runs(_ text: String, browseId: String? = nil) -> [String: Any] {
        var run: [String: Any] = ["text": text]
        if let browseId { run["navigationEndpoint"] = ["browseEndpoint": ["browseId": browseId]] }
        return ["runs": [run]]
    }

    private func song(_ id: String, video: Bool = false) -> YTItem {
        .song(SongItem(videoId: id, title: id, artists: [], duration: 0, isExplicit: false, isVideo: video))
    }

    func testChipsAndContinuation() {
        let sectionList: [String: Any] = [
            "header": ["chipCloudRenderer": ["chips": [
                ["chipCloudChipRenderer": ["text": runs("Relax"), "navigationEndpoint": ["browseEndpoint": ["params": "p1"]]]],
                ["chipCloudChipRenderer": ["text": runs("Focus")]],
                ["other": [:]]
            ]]],
            "continuations": [["nextContinuationData": ["continuation": "next"]]]
        ]
        XCTAssertEqual(HomePageParser.parseChips(from: sectionList), [
            HomePage.Chip(title: "Relax", params: "p1"), HomePage.Chip(title: "Focus", params: nil)
        ])
        XCTAssertEqual(HomePageParser.extractContinuation(from: sectionList), "next")
        XCTAssertNil(HomePageParser.extractContinuation(from: [:]))
        XCTAssertNil(HomePageParser.parseContinuationSections(from: [:]))
    }

    func testHeaderBrowseIdPrefersTheTitle() {
        let more: [String: Any] = ["buttonRenderer": ["navigationEndpoint": ["browseEndpoint": ["browseId": "FEmore", "params": "x"]]]]
        XCTAssertEqual(HomePageParser.exploreHeaderBrowseId(["title": runs("Charts", browseId: "VLPL1"), "moreContentButton": more]), "VLPL1")
        XCTAssertEqual(HomePageParser.exploreHeaderBrowseId(["title": runs("New"), "moreContentButton": more]), "FEmore")
        XCTAssertEqual(HomePageParser.extractBrowseEndpoint(["moreContentButton": more])?.params, "x")
        XCTAssertNil(HomePageParser.exploreHeaderBrowseId(["title": runs("Plain")]))
    }

    func testExploreKind() {
        XCTAssertEqual(HomePageParser.exploreKind(headerBrowseId: nil, items: [song("a"), song("b")]), .rows)
        XCTAssertEqual(HomePageParser.exploreKind(headerBrowseId: nil, items: [song("a", video: true)]), .cards)
        XCTAssertEqual(HomePageParser.exploreKind(headerBrowseId: "VLOLAK1", items: [song("a", video: true)]), .rows)
        XCTAssertEqual(HomePageParser.exploreKind(headerBrowseId: "FEnew", items: []), .cards)
        // A mix of songs and videos is still songs only, so it shows rows.
        XCTAssertEqual(HomePageParser.exploreKind(headerBrowseId: nil, items: [song("a"), song("b", video: true)]), .rows)
    }

    func testMoodsShelf() {
        let mood: [String: Any] = ["musicNavigationButtonRenderer": [
            "buttonText": runs("Chill"),
            "clickCommand": ["browseEndpoint": ["browseId": HomePageParser.moodsCategoryBrowseId, "params": "chill"]],
            "solid": ["leftStripeColor": NSNumber(value: Int64(0xFF12_3456))]
        ]]
        let wrongCategory: [String: Any] = ["musicNavigationButtonRenderer": [
            "buttonText": runs("Other"),
            "clickCommand": ["browseEndpoint": ["browseId": "FEother", "params": "x"]]
        ]]
        let json: [String: Any] = ["contents": ["singleColumnBrowseResultsRenderer": ["tabs": [["tabRenderer": ["content": ["sectionListRenderer": ["contents": [
            ["musicCarouselShelfRenderer": [
                "header": ["musicCarouselShelfBasicHeaderRenderer": ["title": runs("Moods & genres", browseId: "FEmusic_moods_and_genres")]],
                "contents": [mood, wrongCategory, ["unknown": [:]]]
            ]]
        ]]]]]]]]]
        let sections = HomePageParser.parseExploreSections(from: json)
        XCTAssertEqual(sections.count, 1)
        XCTAssertEqual(sections.first?.kind, .moods)
        XCTAssertEqual(sections.first?.moods.map(\.title), ["Chill", "Other"])
        XCTAssertEqual(sections.first?.moods.first?.params, "chill")
        XCTAssertEqual(sections.first?.moods.first?.color, 0x123456)
        XCTAssertNil(sections.first?.moods.last?.params)
    }
}
