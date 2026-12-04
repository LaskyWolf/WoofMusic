import XCTest
@testable import TropLogic

/// A podcast show page: header fields from either header layout, and its episodes.
final class PodcastPageParserTests: XCTestCase {
    private func runs(_ texts: String...) -> [String: Any] {
        ["runs": texts.map { ["text": $0] }]
    }

    private func episode(_ id: String, subtitle: [String: Any]) -> [String: Any] {
        ["musicMultiRowListItemRenderer": [
            "onTap": ["watchEndpoint": ["videoId": id]],
            "title": runs("Episode \(id)"),
            "subtitle": subtitle,
            "description": runs("About \(id)")
        ]]
    }

    private func page(header: [String: Any], episodes: [[String: Any]], microformat: String? = nil) -> [String: Any] {
        var json: [String: Any] = [
            "header": header,
            "contents": ["twoColumnBrowseResultsRenderer": ["secondaryContents": ["sectionListRenderer": ["contents": [
                ["itemSectionRenderer": ["contents": [["musicShelfRenderer": ["contents": episodes]]]]]
            ]]]]]
        ]
        if let microformat { json["microformat"] = ["microformatDataRenderer": ["description": microformat]] }
        return json
    }

    func testImmersiveHeaderAndEpisodes() {
        let header: [String: Any] = ["musicImmersiveHeaderRenderer": [
            "title": runs("Night Talks"),
            "description": ["musicDescriptionShelfRenderer": ["description": runs("A show about the night.")]],
            "subtitle": runs("Mira Vale")
        ]]
        let info = PodcastPageParser.parsePodcastDetail(from: page(header: header, episodes: [
            episode("e1", subtitle: runs("17k views", " • ", "4 hr ago", " • ", "1:02:03")),
            ["unknown": [:]]
        ]), browseId: "MPSP1")
        XCTAssertEqual(info.title, "Night Talks")
        XCTAssertEqual(info.author, "Mira Vale")
        XCTAssertEqual(info.descriptionText, "A show about the night.")
        XCTAssertEqual(info.episodes.count, 1)
        let first = info.episodes[0]
        XCTAssertEqual(first.videoId, "e1")
        XCTAssertEqual(first.duration, 3723)
        XCTAssertEqual(first.publishDate, "4 hr ago")
        XCTAssertEqual(first.viewsText, "17k views")
        XCTAssertEqual(first.descriptionText, "About e1")
        // Episodes carry the show's author as their artist.
        XCTAssertEqual(first.artists.map(\.name), ["Mira Vale"])
    }

    func testResponsiveHeaderFallsBackToMicroformat() {
        let header: [String: Any] = ["musicResponsiveHeaderRenderer": [
            "title": runs("Day Shift"),
            "straplineTextOne": runs("Oto"),
            "buttons": [["toggleButtonRenderer": ["isToggled": true]]]
        ]]
        let info = PodcastPageParser.parsePodcastDetail(from: page(header: header, episodes: [], microformat: "From the page."),
                                                        browseId: "MPSP2")
        XCTAssertEqual(info.title, "Day Shift")
        XCTAssertEqual(info.author, "Oto")
        XCTAssertTrue(info.isSubscribed)
        XCTAssertEqual(info.descriptionText, "From the page.")
        XCTAssertTrue(info.episodes.isEmpty)
    }

    func testEpisodeSubtitleWithSpokenDurationAndPlainDate() {
        let info = PodcastPageParser.parsePodcastDetail(from: page(header: [:], episodes: [
            episode("e2", subtitle: runs("Mar 3, 2025", " • ", "1 hr 23 mins", " • ", "2 listening", " • ", "12:00"))
        ]), browseId: "MPSP4")
        let first = info.episodes.first
        XCTAssertEqual(first?.publishDate, "Mar 3, 2025")
        XCTAssertEqual(first?.duration, 4980)
        XCTAssertEqual(first?.viewsText, "2 listening")
    }

    func testResponsiveHeaderSubtitleNamesAuthorAndBlurb() {
        func info(subtitle: [String: Any], secondSubtitle: [String: Any]) -> PodcastDetailInfo {
            let header: [String: Any] = ["musicResponsiveHeaderRenderer": [
                "title": runs("Day Shift"), "subtitle": subtitle, "secondSubtitle": secondSubtitle
            ]]
            return PodcastPageParser.parsePodcastDetail(from: page(header: header, episodes: [], microformat: "From the page."),
                                                        browseId: "MPSP5")
        }
        let blurb = info(subtitle: runs("Mira Vale", " • ", "Late talks"), secondSubtitle: runs("Weekly stories"))
        XCTAssertEqual(blurb.author, "Mira Vale")
        XCTAssertEqual(blurb.descriptionText, "Late talks")
        let second = info(subtitle: runs("Mira Vale"), secondSubtitle: runs("Weekly stories"))
        XCTAssertEqual(second.descriptionText, "Weekly stories")
        let count = info(subtitle: runs("Mira Vale"), secondSubtitle: runs("12 episodes"))
        XCTAssertEqual(count.descriptionText, "From the page.")
    }

    func testEmptyPage() {
        let info = PodcastPageParser.parsePodcastDetail(from: [:], browseId: "MPSP3")
        XCTAssertEqual(info.title, "Unknown Podcast")
        XCTAssertNil(info.author)
        XCTAssertEqual(info.browseId, "MPSP3")
    }
}
