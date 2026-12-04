import XCTest
@testable import TropLogic

/// An artist page's header, subscription, About text and the shelf each carousel tile goes to.
final class ArtistPageParserTests: XCTestCase {
    private func text(_ value: String) -> [String: Any] { ["runs": [["text": value]]] }

    private func page(header: [String: Any]? = nil, sections: [[String: Any]] = [], microformat: [String: Any]? = nil) -> [String: Any] {
        var json: [String: Any] = ["contents": ["singleColumnBrowseResultsRenderer": ["tabs": [
            ["tabRenderer": ["content": ["sectionListRenderer": ["contents": sections]]]]
        ]]]]
        if let header { json["header"] = ["musicImmersiveHeaderRenderer": header] }
        if let microformat { json["microformat"] = ["microformatDataRenderer": microformat] }
        return json
    }

    private func tile(_ browseId: String, pageType: String, subtitle: String) -> [String: Any] {
        ["musicTwoRowItemRenderer": [
            "title": text(browseId),
            "subtitle": text(subtitle),
            "navigationEndpoint": ["browseEndpoint": [
                "browseId": browseId,
                "browseEndpointContextSupportedConfigs": ["browseEndpointContextMusicConfig": ["pageType": pageType]]
            ]]
        ]]
    }

    func testSubscriptionFromEitherButton() {
        let info = ArtistPageParser.parse(page(header: [
            "title": text("Mira Vale"),
            "subscriptionButton2": ["subscribeButtonRenderer": ["longSubscriberCountText": text("1.2M")]],
            "subscriptionButton": ["subscribeButtonRenderer": ["subscribed": true]]
        ]), browseId: "UC1")
        XCTAssertEqual(info.name, "Mira Vale")
        XCTAssertEqual(info.subscriberCountText, "1.2M")
        XCTAssertTrue(info.isSubscribed)
        XCTAssertEqual(info.browseId, "UC1")
        let toggle = ArtistPageParser.parse(page(header: [
            "subscriptionButton": ["subscriptionNotificationToggleButtonRenderer": ["subscribed": false, "subscribedText": text("900K")]]
        ]), browseId: "UC1")
        XCTAssertEqual(toggle.subscriberCountText, "900K")
        XCTAssertFalse(toggle.isSubscribed)
    }

    func testMicroformatFillsAMissingHeader() {
        let info = ArtistPageParser.parse(page(microformat: [
            "title": "Oto", "description": "Profile • @oto", "thumbnail": ["thumbnails": [["url": "small"], ["url": "large"]]]
        ]), browseId: "UC2")
        XCTAssertEqual(info.name, "Oto")
        XCTAssertEqual(info.thumbnailUrl, "large")
        XCTAssertEqual(info.handle, "@oto")
        XCTAssertTrue(info.hasNoShelves)
        XCTAssertFalse(info.hasMusic)
        XCTAssertEqual(ArtistPageParser.parse([:], browseId: "UC3").name, "Unknown Artist")
    }

    func testCarouselTilesGoToTheirShelves() {
        let carousel: [String: Any] = ["musicCarouselShelfRenderer": [
            "header": ["musicCarouselShelfBasicHeaderRenderer": ["title": text("Albums")]],
            "contents": [
                tile("MPREb_1", pageType: "MUSIC_PAGE_TYPE_ALBUM", subtitle: "Album • 2024"),
                tile("MPREb_2", pageType: "MUSIC_PAGE_TYPE_ALBUM", subtitle: "Single • 2025"),
                tile("VLPL1", pageType: "MUSIC_PAGE_TYPE_PLAYLIST", subtitle: "Playlist"),
                tile("UC9", pageType: "MUSIC_PAGE_TYPE_ARTIST", subtitle: "Artist")
            ]
        ]]
        let about: [String: Any] = ["musicDescriptionShelfRenderer": ["description": text("Band from Rome")]]
        let info = ArtistPageParser.parse(page(sections: [carousel, about]), browseId: "UC1")
        XCTAssertEqual(info.albums.map(\.browseId), ["MPREb_1"])
        XCTAssertEqual(info.singles.map(\.browseId), ["MPREb_2"])
        XCTAssertEqual(info.playlists.count, 1)
        XCTAssertEqual(info.relatedArtists.map(\.browseId), ["UC9"])
        XCTAssertEqual(info.descriptionText, "Band from Rome")
    }
}
