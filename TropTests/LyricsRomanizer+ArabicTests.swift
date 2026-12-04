import XCTest
@testable import TropLogic

/// Vowels from harakat, tanwin, the sun-letter article, and a vowel between bare consonants.
final class LyricsRomanizerArabicTests: XCTestCase {
    func testCommonWords() {
        XCTAssertEqual(LyricsRomanizer.romanize("مرحبا"), "marahaba")
        XCTAssertEqual(LyricsRomanizer.romanize("شُكْرًا"), "shukran")
        XCTAssertEqual(LyricsRomanizer.romanize("السلام"), "asalam")
    }
}
