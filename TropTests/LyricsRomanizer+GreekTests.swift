import XCTest
@testable import TropLogic

/// Modern Greek with accents and digraphs.
final class LyricsRomanizerGreekTests: XCTestCase {
    func testCommonWords() {
        XCTAssertEqual(LyricsRomanizer.romanize("Καλημέρα"), "Kalimera")
        XCTAssertEqual(LyricsRomanizer.romanize("ευχαριστώ"), "evcharisto")
    }
}
