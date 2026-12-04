import XCTest
@testable import Trop

/// Keys that keep a play and a download of one song apart, and files that never reach YouTube.
final class PlaybackManagerTests: XCTestCase {
    func testDownloadsResolveSeparatelyFromPlayback() {
        let manager = PlaybackManager.shared
        XCTAssertEqual(manager.resolutionKey(videoId: "abc", forDownload: false), "abc")
        XCTAssertEqual(manager.resolutionKey(videoId: "abc", forDownload: true), "abc:download")
    }

    func testSessionIdIsAStableUUID() {
        XCTAssertNotNil(UUID(uuidString: PlaybackManager.sessionId))
        XCTAssertEqual(PlaybackManager.sessionId, PlaybackManager.sessionId)
    }

    func testLocalSongsAreNeverResolved() async {
        do {
            _ = try await PlaybackManager.shared.resolve(videoId: LocalSong.prefix + "1")
            XCTFail("A local song resolved")
        } catch is LocalSong.NotOnYouTube {
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testLocalSongsAreNeverDownloaded() async {
        do {
            _ = try await PlaybackManager.shared.resolve(videoId: LocalSong.prefix + "1", forDownload: true)
            XCTFail("A local song resolved")
        } catch is LocalSong.NotOnYouTube {
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
