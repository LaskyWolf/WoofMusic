import XCTest
@testable import TropLogic

/// Which script a line is in decides the romanizer; Latin text has none.
final class LyricsRomanizerTests: XCTestCase {
    func testLatinAndEmptyLinesHaveNoRomanization() {
        XCTAssertNil(LyricsRomanizer.romanize("Hello"))
        XCTAssertNil(LyricsRomanizer.romanize(""))
    }

    func testKanaWinsOverHanInJapaneseLines() {
        // 私 is han, の is kana: the line is Japanese, so han passes through untouched.
        XCTAssertEqual(LyricsRomanizer.romanize("私の"), "私no")
    }

    func testEpentheticVowelSkipsWordStartsAndVowels() {
        let phonemes: [LyricsRomanizer.Phoneme] = [("m", false), ("r", false), ("a", true), ("k", false), ("t", false)]
        let fixed = LyricsRomanizer.insertEpenthetic(in: phonemes, vowel: "e", startsWord: [false, false, false, false, true])
        XCTAssertEqual(fixed.map(\.text).joined(), "merakt")
    }
}
