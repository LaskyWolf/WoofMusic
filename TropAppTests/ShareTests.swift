import XCTest
@testable import Trop

/// The links sent when sharing a list that has no YouTube playlist.
@MainActor
final class ShareTests: XCTestCase {
    private func song(_ id: String) -> SongItem {
        SongItem(videoId: id, title: "T", artists: [], duration: 0, isExplicit: false)
    }

    func testOneTemporaryPlaylistPerFiftySongsThenEachLink() {
        let songs = (0..<51).map { song("v\($0)") }
        let lines = songLinksText(songs).components(separatedBy: "\n")
        XCTAssertEqual(lines.filter { $0.contains("watch_videos") }.count, 2)
        XCTAssertTrue(lines[1].hasSuffix("video_ids=v50"))
        XCTAssertEqual(lines.filter { $0.contains("music.youtube.com/watch?v=") }.count, 51)
    }

    func testFilesSongsAreLeftOut() {
        let text = songLinksText([song("v1"), song(LocalSong.prefix + "abc")])
        XCTAssertFalse(text.contains("abc"))
        XCTAssertTrue(text.contains("v1"))
    }

    func testNoSongsGiveNoText() {
        XCTAssertEqual(songLinksText([]), "")
    }
}
