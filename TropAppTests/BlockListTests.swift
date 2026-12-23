import SwiftUI
import XCTest
@testable import Trop

/// Which songs a blocked artist or song takes out, and what syncs of the lyrics order.
@MainActor
final class BlockListTests: XCTestCase {
    private func song(_ id: String, by artist: String, artistId: String? = nil) -> SongItem {
        SongItem(videoId: id, title: id, artists: [YTArtist(name: artist, id: artistId)], duration: 0, isExplicit: false)
    }

    func testABlockedSong() {
        let list = BlockList.Contents(songs: [.init(id: "a", title: "A", artist: "Rex")])
        XCTAssertTrue(list.blocks(song("a", by: "Rex")))
        XCTAssertFalse(list.blocks(song("b", by: "Rex")))
    }

    func testABlockedArtistByNameOrId() {
        let list = BlockList.Contents(artists: [YTArtist(name: "Rex", id: "UC1")])
        XCTAssertTrue(list.blocks(song("a", by: "rex - Topic")))
        XCTAssertTrue(list.blocks(song("a", by: "Pup, Rex")))
        XCTAssertTrue(list.blocks(song("a", by: "Rex Official", artistId: "UC1")))
        XCTAssertFalse(list.blocks(song("a", by: "Rexy")))
    }

    func testYouTubeMusicLyricsKeepTheirPlaceInASyncedOrder() {
        XCTAssertEqual(SyncedSetting.merged(["b", "a"], into: ["a", "youtubemusic", "b"]), ["b", "youtubemusic", "a"])
    }

    func testAnAccentFromADarkCoverIsBrightEnough() {
        var brightness: CGFloat = 0
        UIColor(Color(red: 0.1, green: 0, blue: 0).accentTone).getHue(nil, saturation: nil, brightness: &brightness, alpha: nil)
        XCTAssertGreaterThanOrEqual(brightness, 0.59)
    }
}
