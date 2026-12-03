import XCTest
@testable import TropLogic

/// Reading the song from a shared Shazam link.
final class ShazamLinkTests: XCTestCase {
    func testTrackFromThePage() {
        let page = #"<meta property="og:description" content="Listen to Stand by Me by Ben E. King. See lyrics and music videos, find tour dates."/>"#
        XCTAssertEqual(ShazamLink.track(inPage: page), ShazamLink.Track(title: "Stand by Me", artist: "Ben E. King"))
        let titleOnly = #"<meta property="og:title" content="Rock &amp; Roll - AC/DC: Song Lyrics, Music Videos &amp; Concerts"/>"#
        XCTAssertEqual(ShazamLink.track(inPage: titleOnly), ShazamLink.Track(title: "Rock & Roll", artist: "AC/DC"))
        XCTAssertNil(ShazamLink.track(inPage: "<html></html>"))
    }

    func testOnlyTrackLinksCount() {
        XCTAssertTrue(ShazamLink.isShazam(host: "www.shazam.com", path: ["track", "52331483", "dtmf"]))
        XCTAssertFalse(ShazamLink.isShazam(host: "www.shazam.com", path: ["charts"]))
    }
}
