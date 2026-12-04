import XCTest
@testable import Trop

/// When this iPhone's state must be sent again, and songs as other devices see them.
@MainActor
final class DevicesTests: XCTestCase {
    private func told(_ songId: String? = "s", playing: Bool = true, position: Double = 10, duration: Double = 200) -> Devices.Told {
        Devices.Told(songId: songId, isPlaying: playing, position: position, duration: duration)
    }

    func testSameStateIsStillShown() {
        XCTAssertTrue(Devices.isShown(told(), after: told()))
    }

    func testAnotherSongMustBeSent() {
        XCTAssertFalse(Devices.isShown(told("t"), after: told()))
        XCTAssertFalse(Devices.isShown(told(nil), after: told()))
    }

    func testPlayOrPauseMustBeSent() {
        XCTAssertFalse(Devices.isShown(told(playing: false), after: told()))
    }

    func testSeekMustBeSent() {
        XCTAssertTrue(Devices.isShown(told(position: 11), after: told()))
        XCTAssertFalse(Devices.isShown(told(position: 13), after: told()))
    }

    func testNewDurationMustBeSent() {
        XCTAssertTrue(Devices.isShown(told(duration: 200.5), after: told()))
        XCTAssertFalse(Devices.isShown(told(duration: 202), after: told()))
    }

    func testSongKeepsItsDetails() {
        let song = SongItem(
            videoId: "v1", title: "Night Drive", artists: [YTArtist(name: "Pup", id: nil)],
            album: "Roads", albumId: "MPREb1", duration: 185, thumbnailUrl: "https://example.com/c.jpg",
            isExplicit: true, musicVideoType: "MUSIC_VIDEO_TYPE_ATV"
        )
        let sent = DeviceSong(song)
        XCTAssertEqual(sent.id, "v1")
        XCTAssertEqual(sent.duration, 185)
        XCTAssertEqual(sent.explicit, true)
        XCTAssertEqual(sent.type, "MUSIC_VIDEO_TYPE_ATV")
        XCTAssertEqual(sent.item, song)
    }

    func testMissingFieldsGetDefaults() {
        let item = DeviceSong(id: "v1", title: "T").item
        XCTAssertEqual(item.artists, [])
        XCTAssertEqual(item.duration, 0)
        XCTAssertFalse(item.isExplicit)
    }

    func testDurationIsKeptInRange() {
        var negative = DeviceSong(id: "v1", title: "T")
        negative.duration = -5
        XCTAssertEqual(negative.item.duration, 0)
        var huge = DeviceSong(id: "v1", title: "T")
        huge.duration = .infinity
        XCTAssertEqual(huge.item.duration, Int(DeviceSong.maxDuration))
    }
}
