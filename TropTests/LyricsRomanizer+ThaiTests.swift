import XCTest
@testable import TropLogic

/// Implicit vowels, preposed vowels and final consonants.
final class LyricsRomanizerThaiTests: XCTestCase {
    func testCommonWords() {
        XCTAssertEqual(LyricsRomanizer.romanize("สวัสดี"), "sawatdee")
        XCTAssertEqual(LyricsRomanizer.romanize("ขอบคุณ"), "khopkhun")
        XCTAssertEqual(LyricsRomanizer.romanize("เรา"), "rao")
    }
}
