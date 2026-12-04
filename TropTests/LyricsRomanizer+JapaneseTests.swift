import XCTest
@testable import TropLogic

/// Hepburn romaji from hiragana and katakana, long vowels and small tsu.
final class LyricsRomanizerJapaneseTests: XCTestCase {
    func testCommonWords() {
        XCTAssertEqual(LyricsRomanizer.romanize("ありがとう"), "arigatou")
        XCTAssertEqual(LyricsRomanizer.romanize("コーヒー"), "koohii")
        XCTAssertEqual(LyricsRomanizer.romanize("きょうは"), "kyouha")
        XCTAssertEqual(LyricsRomanizer.romanize("がっこう"), "gakkou")
    }
}
