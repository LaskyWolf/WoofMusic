import XCTest
@testable import TropLogic

/// Unpointed words from the dictionary and letter rules; pointed text from its vowels.
final class LyricsRomanizerHebrewTests: XCTestCase {
    func testCommonWords() {
        XCTAssertEqual(LyricsRomanizer.romanize("שלום"), "shalom")
        XCTAssertEqual(LyricsRomanizer.romanize("תודה"), "toda")
        XCTAssertEqual(LyricsRomanizer.romanize("שָׁלוֹם"), "shalom")
        XCTAssertEqual(LyricsRomanizer.romanize("בְּרֵאשִׁית"), "bereshit")
    }
}
