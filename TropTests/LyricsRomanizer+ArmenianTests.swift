import XCTest
@testable import TropLogic

/// Armenian letters and the ու digraph.
final class LyricsRomanizerArmenianTests: XCTestCase {
    func testCommonWords() {
        XCTAssertEqual(LyricsRomanizer.romanize("Բարեւ"), "barew")
        XCTAssertEqual(LyricsRomanizer.romanize("ոսկի"), "oski")
    }
}
