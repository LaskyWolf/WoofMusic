import Foundation
import XCTest
@testable import TropLogic

final class AnimatedCoverMatchTests: XCTestCase {
    private let base = URL(string: "https://mvod.itunes.apple.com/a/b_default.m3u8")!

    private func pages(_ query: AnimatedCoverQuery, _ items: [[String: String]]) throws -> [String] {
        AnimatedCoverMatch.albumPages(in: try JSONSerialization.data(withJSONObject: ["results": items]), for: query).map(\.lastPathComponent)
    }

    private func album(_ artist: String, _ name: String, _ id: Int, track: String = "") -> [String: String] {
        ["artistName": artist, "collectionName": name, "trackName": track, "collectionViewUrl": "https://music.apple.com/it/album/x/\(id)?uo=4"]
    }

    func testTributesAndOtherRecordingsDoNotMatch() throws {
        let found = try pages(.init(artist: "Metallica", album: "Master of Puppets"), [
            album("The Scorched Earth Orchestra", "Master of Puppets", 1),
            album("Metallica", "Ride the Lightning", 2),
            album("Metallica", "Master of Puppets (Live)", 3),
            album("Metallica", "Master of Puppets (Remastered)", 4)
        ])
        XCTAssertEqual(found, ["4"])
    }

    func testTheSameEditionComesFirst() throws {
        let found = try pages(.init(artist: "The Weeknd", album: "After Hours"), [
            album("The Weeknd", "After Hours (Deluxe)", 1), album("The Weeknd", "After Hours", 2)
        ])
        XCTAssertEqual(found, ["2", "1"])
    }

    func testASongIsFoundByItsTitleAndOneOfItsArtists() throws {
        let found = try pages(.init(artist: "Bruno Mars", title: "Die With A Smile"), [
            album("Lady Gaga & Bruno Mars", "MAYHEM", 1, track: "Die With A Smile"),
            album("Lady Gaga & Bruno Mars", "Single", 2, track: "Die With A Smile (Acoustic)")
        ])
        XCTAssertEqual(found, ["1"])
    }

    func testNamesKeepWhatChangesTheCover() {
        XCTAssertEqual(AnimatedCoverMatch.plain("Die With A Smile - Single"), "die with a smile")
        XCTAssertNotEqual(AnimatedCoverMatch.plain("1989 (Taylor's Version)"), AnimatedCoverMatch.plain("1989"))
        XCTAssertEqual(AnimatedCoverMatch.plain("1989 (Taylor's Version) [Deluxe]"), AnimatedCoverMatch.plain("1989 (Taylor's Version)"))
    }

    func testReadsBothShapesFromAPage() {
        let page = """
        "videoArtwork":{"dictionary":{"motionDetailSquare":{"previewFrame":{"url":"https://is1-ssl.mzstatic.com/s.png/{w}x{h}bb.{f}"},"video":"https://mvod.itunes.apple.com/s.m3u8"}}},\
        "tallVideoArtwork":{"dictionary":{"motionDetailTall":{"previewFrame":{"url":"https://is1-ssl.mzstatic.com/t.png/{w}x{h}bb.{f}"},"video":"https://example.com/t.m3u8"}}}
        """
        XCTAssertEqual(AnimatedCoverMatch.video(in: page, .square)?.lastPathComponent, "s.m3u8")
        XCTAssertEqual(AnimatedCoverMatch.preview(in: page, .tall)?.lastPathComponent, "900x1200bb.jpg")
        XCTAssertNil(AnimatedCoverMatch.video(in: page, .tall), "Only Apple's servers")
        XCTAssertNil(AnimatedCoverMatch.video(in: "\"videoArtwork\":null", .square))
    }

    func testPicksTheSharpestVersionThatIsNotTooBig() {
        let playlist = """
        #EXTM3U
        #EXT-X-STREAM-INF:AVERAGE-BANDWIDTH=9,BANDWIDTH=2251133,CODECS="avc1.64001f",RESOLUTION=768x768
        a.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=2692908,CODECS="hvc1.2",RESOLUTION=960x960
        b.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=9471160,CODECS="hvc1.2",RESOLUTION=2160x2160
        c.m3u8
        """
        XCTAssertEqual(AnimatedCoverMatch.version(in: playlist, at: base)?.absoluteString, "https://mvod.itunes.apple.com/a/b.m3u8")
    }

    func testOnlyTakesOneUnprotectedFile() {
        let playlist = "#EXTM3U\n#EXT-X-MAP:URI=\"v.mp4\",BYTERANGE=\"896@0\"\n#EXTINF:2.8,\nv.mp4\n"
        XCTAssertEqual(AnimatedCoverMatch.file(in: playlist, at: base)?.lastPathComponent, "v.mp4")
        XCTAssertNil(AnimatedCoverMatch.file(in: playlist + "w.mp4\n", at: base))
        XCTAssertNil(AnimatedCoverMatch.file(in: playlist + "#EXT-X-KEY:METHOD=SAMPLE-AES\n", at: base))
    }
}
