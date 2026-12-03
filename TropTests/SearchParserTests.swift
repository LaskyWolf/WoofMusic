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
}
