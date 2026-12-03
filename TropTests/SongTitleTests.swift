import XCTest
@testable import TropLogic

/// Song titles drop credits and upload tags, and keep versions.
final class SongTitleTests: XCTestCase {
    func testDisplay() {
        XCTAssertEqual(SongTitle.display("We Run"), "We Run")
        XCTAssertEqual(SongTitle.display("Song (feat. A & B)"), "Song")
        XCTAssertEqual(SongTitle.display("Song (Official Music Video)"), "Song")
        XCTAssertEqual(SongTitle.display("Song [Official Video] (feat. X)"), "Song")
        XCTAssertEqual(SongTitle.display("Song feat. A, B"), "Song")
        XCTAssertEqual(SongTitle.display("Song ft. A"), "Song")
        XCTAssertEqual(SongTitle.display("Song (with Billie Eilish)"), "Song")
        XCTAssertEqual(SongTitle.display("Song - Remastered 2011"), "Song")
        XCTAssertEqual(SongTitle.display("Song (Lyrics)"), "Song")
        XCTAssertEqual(SongTitle.display("Song (Remix)"), "Song (Remix)")
        XCTAssertEqual(SongTitle.display("Song (Live)"), "Song (Live)")
        XCTAssertEqual(SongTitle.display("Song - Live at Wembley"), "Song - Live at Wembley")
        XCTAssertEqual(SongTitle.display("Left (Right)"), "Left (Right)")
        XCTAssertEqual(SongTitle.display("Daft - Punk"), "Daft - Punk")
        XCTAssertEqual(SongTitle.display("(Official Video)"), "(Official Video)")
    }
}
