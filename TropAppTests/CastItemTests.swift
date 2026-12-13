import XCTest
@testable import Trop

/// The content type a Cast device gets for a stream.
final class CastItemTests: XCTestCase {
    private func item(_ url: String) -> CastItem {
        CastItem(videoId: "abc", url: URL(string: url)!, title: "", artist: "", artworkURL: nil, duration: nil)
    }

    func testContentTypeComesFromTheStreamsMimeParameter() {
        XCTAssertEqual(item("https://rr1.googlevideo.com/videoplayback?itag=251&mime=audio%2Fwebm&dur=200").contentType, "audio/webm")
    }

    func testStreamWithoutMimeIsTreatedAsMP4() {
        XCTAssertEqual(item("https://example.com/song.m4a").contentType, "audio/mp4")
    }
}
