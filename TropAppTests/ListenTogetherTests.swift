import XCTest
@testable import Trop

/// Member names with a channel tag, songs as room tracks, and the JSON search for channel ids.
@MainActor
final class ListenTogetherTests: XCTestCase {
    private let channel = "UC" + String(repeating: "a", count: 22)

    func testPlainNameHasNoChannel() {
        let split = ListenTogether.split("Ana")
        XCTAssertEqual(split.name, "Ana")
        XCTAssertNil(split.channelId)
    }

    func testTaggedNameGivesNameAndChannel() {
        let split = ListenTogether.split("Ana \u{2063}" + channel)
        XCTAssertEqual(split.name, "Ana")
        XCTAssertEqual(split.channelId, channel)
    }

    func testTagThatIsNotAChannelIsKept() {
        let short = "Ana \u{2063}UC123"
        XCTAssertEqual(ListenTogether.split(short).name, short)
        XCTAssertNil(ListenTogether.split(short).channelId)
        let other = "Ana \u{2063}XX" + String(repeating: "a", count: 22)
        XCTAssertNil(ListenTogether.split(other).channelId)
    }

    func testDefaultServerIsASecureWebSocket() {
        XCTAssertEqual(URL(string: ListenTogether.defaultServerURL)?.scheme, "wss")
    }

    func testSongBecomesATrackInMilliseconds() {
        let song = SongItem(
            videoId: "v1", title: "Night Drive",
            artists: [YTArtist(name: "Pup", id: nil), YTArtist(name: "", id: nil), YTArtist(name: "Rex", id: nil)],
            duration: 185, isExplicit: false
        )
        let track = ListenTogether.track(for: song)
        XCTAssertEqual(track.id, "v1")
        XCTAssertEqual(track.title, "Night Drive")
        XCTAssertEqual(track.artist, "Pup, Rex")
        XCTAssertEqual(track.album, "")
        XCTAssertEqual(track.duration, 185_000)
        XCTAssertEqual(track.thumbnail, "")
    }

    func testPlayerDurationWinsOverTheSongs() {
        let song = SongItem(videoId: "v1", title: "T", artists: [], duration: 185, isExplicit: false)
        XCTAssertEqual(ListenTogether.track(for: song, duration: 200.5).duration, 200_500)
    }

    func testTrackBecomesASong() {
        var track = LTTrack()
        track.id = "v1"
        track.title = "Night Drive"
        track.artist = "Pup, Rex"
        track.album = "Roads"
        track.duration = 185_999
        track.thumbnail = "https://example.com/c.jpg"
        let song = ListenTogether.song(for: track)
        XCTAssertEqual(song.videoId, "v1")
        XCTAssertEqual(song.artists, [YTArtist(name: "Pup, Rex", id: nil)])
        XCTAssertEqual(song.album, "Roads")
        XCTAssertEqual(song.duration, 185)
        XCTAssertEqual(song.thumbnailUrl, "https://example.com/c.jpg")
        XCTAssertFalse(song.isExplicit)
    }

    func testEmptyTrackFieldsBecomeNil() {
        var track = LTTrack()
        track.id = "v1"
        let song = ListenTogether.song(for: track)
        XCTAssertTrue(song.artists.isEmpty)
        XCTAssertNil(song.album)
        XCTAssertNil(song.thumbnailUrl)
    }

    func testValuesAreFoundOutermostFirst() {
        let json: [String: Any] = ["browseId": "UC1", "child": ["list": [["browseId": "UC2"], ["other": "x"]]]]
        XCTAssertEqual(ListenTogether.values(for: "browseId", in: json) as? [String], ["UC1", "UC2"])
    }

    func testValuesOfALeafAreEmpty() {
        XCTAssertTrue(ListenTogether.values(for: "browseId", in: "UC1").isEmpty)
    }
}
