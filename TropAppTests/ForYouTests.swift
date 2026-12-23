import XCTest
@testable import Trop

/// Picking the songs For You starts from.
@MainActor
final class ForYouTests: XCTestCase {
    private func song(_ id: String, by artist: String) -> SongItem {
        SongItem(videoId: id, title: id, artists: [YTArtist(name: artist, id: nil)], duration: 0, isExplicit: false)
    }

    func testSeedsAreByDifferentArtists() {
        let songs = [song("a", by: "One"), song("b", by: "one"), song("c", by: "Two"), song("d", by: "Three")]
        XCTAssertEqual(ForYou.seeds(in: songs, count: 2).map(\.videoId), ["a", "c"])
    }

    func testSongsFromFilesHaveNoRadio() {
        XCTAssertTrue(ForYou.seeds(in: [song(LocalSong.prefix + "x", by: "One")]).isEmpty)
    }
}
