import XCTest
@testable import TropLogic

/// Reading a song radio and shaping it by style, explicit filter and length.
final class RadioParserTests: XCTestCase {
    private func row(_ id: String, selected: Bool = false, explicit: Bool = false) -> [String: Any] {
        var renderer: [String: Any] = [
            "videoId": id,
            "title": ["runs": [["text": "Song \(id)"]]],
            "selected": selected
        ]
        if explicit {
            renderer["badges"] = [["musicInlineBadgeRenderer": ["icon": ["iconType": "MUSIC_EXPLICIT_BADGE"]]]]
        }
        return ["playlistPanelVideoRenderer": renderer]
    }

    private func answer(_ rows: [[String: Any]]) -> [String: Any] {
        ["contents": ["singleColumnMusicWatchNextResultsRenderer": ["tabbedRenderer": ["watchNextTabbedResultsRenderer": ["tabs": [
            ["tabRenderer": ["content": ["musicQueueRenderer": ["content": ["playlistPanelRenderer": ["contents": rows]]]]]]
        ]]]]]]
    }

    private func songs(_ ids: [String], explicit: Set<String> = []) -> [SongItem] {
        ids.map { SongItem(videoId: $0, title: $0, artists: [], duration: 0, isExplicit: explicit.contains($0)) }
    }

    func testPanelSongsAndTheCurrentOne() throws {
        let automix: [String: Any] = ["automixPreviewVideoRenderer": ["content": ["automixPlaylistVideoRenderer": [
            "navigationEndpoint": ["watchPlaylistEndpoint": ["playlistId": "RDAMPL", "videoId": "b"]]
        ]]]]
        let panel = try XCTUnwrap(RadioParser.panel(answer([row("a"), row("b", selected: true), row("c", explicit: true), ["other": [:]], automix])))
        let found = RadioParser.songs(in: panel)
        XCTAssertEqual(found.songs.map(\.videoId), ["a", "b", "c"])
        XCTAssertEqual(found.current, 1)
        XCTAssertEqual(found.songs.map(\.isExplicit), [false, false, true])
        XCTAssertEqual(found.songs.first?.title, "Song a")
        XCTAssertEqual(RadioParser.automix(in: panel)?.playlistId, "RDAMPL")
        XCTAssertEqual(RadioParser.automix(in: panel)?.videoId, "b")
        XCTAssertNil(RadioParser.automix(in: [row("a")]))
        XCTAssertNil(RadioParser.panel([:]))
    }

    func testAtMostFiftySongs() {
        let panel = (0..<60).map { row("v\($0)") }
        XCTAssertEqual(RadioParser.songs(in: panel).songs.count, RadioParser.maxSongs)
        XCTAssertEqual(RadioParser.songs(in: [row("a")]).current, 0)
    }

    func testStyles() throws {
        let ten = songs((0..<10).map { "s\($0)" })
        let similar = try XCTUnwrap(RadioParser.shaped(ten, current: 0, options: RadioOptions(style: .similar, limit: 25)))
        XCTAssertEqual(similar.songs, ten)
        let variety = try XCTUnwrap(RadioParser.shaped(ten, current: 0, options: RadioOptions(style: .variety, limit: 25)))
        XCTAssertEqual(Array(variety.songs.prefix(2)), Array(ten.prefix(2)))
        XCTAssertEqual(Set(variety.songs.map(\.videoId)), Set(ten.map(\.videoId)))
        let deep = try XCTUnwrap(RadioParser.shaped(ten, current: 4, options: RadioOptions(style: .deepCuts, limit: 25)))
        XCTAssertEqual(deep.songs.first?.videoId, "s3")
        XCTAssertEqual(deep.currentIndex, 4)
        // Short radios keep every song.
        let five = songs(["a", "b", "c", "d", "e"])
        XCTAssertEqual(RadioParser.shaped(five, current: 0, options: RadioOptions(style: .deepCuts))?.songs, five)
    }

    func testExplicitFilterAndLimit() throws {
        let list = songs(["a", "b", "c", "d"], explicit: ["b", "c"])
        let clean = try XCTUnwrap(RadioParser.shaped(list, current: 3, options: RadioOptions(allowExplicit: false)))
        XCTAssertEqual(clean.songs.map(\.videoId), ["a", "d"])
        XCTAssertEqual(clean.currentIndex, 1)
        XCTAssertEqual(RadioParser.shaped(list, current: 0, options: RadioOptions(limit: 0))?.songs.count, 1)
        XCTAssertNil(RadioParser.shaped(songs(["x"], explicit: ["x"]), current: 0, options: RadioOptions(allowExplicit: false)))
    }
}
