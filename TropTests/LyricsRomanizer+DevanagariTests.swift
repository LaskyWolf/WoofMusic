import XCTest
@testable import TropLogic

/// Inherent vowels, matras and virama conjuncts.
final class LyricsRomanizerDevanagariTests: XCTestCase {
    func testCommonWords() {
        XCTAssertEqual(LyricsRomanizer.romanize("नमस्ते"), "namaste")
        XCTAssertEqual(LyricsRomanizer.romanize("भारत"), "bhaarat")
    }

    func testAnusvaraVisargaAndNukta() {
        XCTAssertEqual(LyricsRomanizer.romanize("हिंदी"), "hindii")
        XCTAssertEqual(LyricsRomanizer.romanize("दुःख"), "dukh")
        XCTAssertEqual(LyricsRomanizer.romanize("ज़िंदगी"), "zindagii")
    }
}
