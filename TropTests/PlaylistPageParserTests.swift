import XCTest
@testable import TropLogic

/// A playlist page's header and rows: title, author fallbacks, song count, duration and collaborators.
final class PlaylistPageParserTests: XCTestCase {
    private func runs(_ texts: [String]) -> [String: Any] {
        ["runs": texts.map { ["text": $0] }]
    }

    private func page(_ header: [String: Any]) -> [String: Any] {
        ["header": ["musicDetailHeaderRenderer": header]]
    }

    func testHeaderFromSubtitles() {
        let info = PlaylistPageParser.parse(firstPage: page([
            "title": runs(["Night Drive"]),
            "subtitle": runs(["Playlist", " • ", "Mira Vale", " • ", "2026"]),
            "secondSubtitle": runs(["20 songs", " • ", "1 hour, 14 minutes"])
        ]), rows: [], playlistId: "PL1")
        XCTAssertEqual(info.title, "Night Drive")
        XCTAssertEqual(info.authorName, "Playlist")
        XCTAssertEqual(info.songCount, 20)
        XCTAssertEqual(info.duration, 74 * 60)
        XCTAssertEqual(info.playlistId, "PL1")
        XCTAssertFalse(info.isEditable)
        XCTAssertFalse(info.isCollaborative)
    }

    func testLinkedSubtitleNameIsTheAuthor() {
        let linked: [String: Any] = ["text": "Oto", "navigationEndpoint": ["browseEndpoint": ["browseId": "UC1"]]]
        let info = PlaylistPageParser.parse(firstPage: page([
            "subtitle": ["runs": [["text": "Playlist"], ["text": " • "], linked]]
        ]), rows: [], playlistId: "PL1")
        XCTAssertEqual(info.title, "Unknown Playlist")
        XCTAssertEqual(info.authorName, "Oto")
        XCTAssertEqual(info.authorBrowseId, "UC1")
    }

    func testStraplineWinsAndFacepileListsCollaborators() {
        func avatar(_ url: String) -> [String: Any] { ["avatarViewModel": ["image": ["sources": [["url": url]]]]] }
        let onTap: [String: Any] = ["innertubeCommand": ["showEngagementPanelEndpoint": [
            "identifier": ["tag": "PAplaylist_collaborate"],
            "globalConfiguration": ["params": "P1"]
        ]]]
        let info = PlaylistPageParser.parse(firstPage: page([
            "straplineTextOne": ["runs": [["text": "Mira", "navigationEndpoint": ["browseEndpoint": ["browseId": "UC2"]]]]],
            "facepile": ["avatarStackViewModel": [
                "text": ["content": "Mira and 1 more"],
                "avatars": [avatar("a"), avatar("b")],
                "rendererContext": ["commandContext": ["onTap": onTap]]
            ]]
        ]), rows: [], playlistId: "PL1")
        XCTAssertEqual(info.authorName, "Mira")
        XCTAssertEqual(info.authorBrowseId, "UC2")
        XCTAssertTrue(info.isCollaborative)
        XCTAssertEqual(info.collaboratorAvatarUrls, ["a", "b"])
        XCTAssertEqual(info.collaboratorsPanelParams, "P1")
    }

    func testSetVideoIdsKeepTheFirstRow() {
        func row(_ videoId: String, _ setId: String) -> [String: Any] {
            ["musicResponsiveListItemRenderer": ["playlistItemData": ["videoId": videoId, "playlistSetVideoId": setId]]]
        }
        XCTAssertEqual(PlaylistPageParser.setVideoIds([row("v1", "s1"), row("v2", "s2"), row("v1", "s3"), [:]]), ["v1": "s1", "v2": "s2"])
    }
}
