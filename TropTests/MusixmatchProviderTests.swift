import XCTest
@testable import TropLogic

/// Which lyrics a Musixmatch macro response gives: word-synced, line-synced, then plain.
final class MusixmatchProviderTests: XCTestCase {
    private func call(_ body: [String: Any], status: Int = 200) -> [String: Any] {
        ["message": ["header": ["status_code": status], "body": body]]
    }

    private func response(track: [String: Any] = [:], matcherStatus: Int = 200, calls: [String: Any] = [:]) -> [String: Any] {
        var macro = calls
        macro["matcher.track.get"] = call(["track": track], status: matcherStatus)
        return ["message": ["body": ["macro_calls": macro]]]
    }

    private let subtitles = #"[{"text":"First","time":{"total":1.5}},{"text":" ","time":{"total":2}},{"text":"Second","time":{"total":0}}]"#

    func testLineSyncedBeforePlain() throws {
        let lines = try MusixmatchProvider.parse(response(calls: [
            "track.subtitles.get": call(["subtitle_list": [["subtitle": ["subtitle_body": subtitles]]]]),
            "track.lyrics.get": call(["lyrics": ["lyrics_body": "Plain"]])
        ]))
        XCTAssertEqual(lines.map(\.text), ["First", "Second"])
        XCTAssertEqual(lines.map(\.startTime), [1.5, nil])
    }

    func testPlainWhenNothingIsSynced() throws {
        let lines = try MusixmatchProvider.parse(response(calls: [
            "track.richsync.get": call([:], status: 404),
            "track.lyrics.get": call(["lyrics": ["lyrics_body": "One\n\nTwo"]])
        ]))
        XCTAssertEqual(lines.map(\.text), ["One", "Two"])
        XCTAssertTrue(lines.allSatisfy { $0.startTime == nil })
    }

    func testInstrumentalRestrictedAndUnmatched() throws {
        XCTAssertEqual(try MusixmatchProvider.parse(response(track: ["instrumental": true])).map(\.text), ["♪ Instrumental ♪"])
        XCTAssertThrowsError(try MusixmatchProvider.parse(response(calls: [
            "track.lyrics.get": call(["lyrics": ["restricted": true, "lyrics_body": "Hidden"]])
        ])))
        XCTAssertThrowsError(try MusixmatchProvider.parse(response(matcherStatus: 404)))
        XCTAssertThrowsError(try MusixmatchProvider.parse(response()))
        XCTAssertThrowsError(try MusixmatchProvider.parse([:]))
    }
}
