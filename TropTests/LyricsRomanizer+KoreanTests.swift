import XCTest
@testable import TropLogic

/// Revised Romanization from decomposed jamo, with batchim carried over.
final class LyricsRomanizerKoreanTests: XCTestCase {
    func testCommonWords() {
        XCTAssertEqual(LyricsRomanizer.romanize("사랑해"), "saranghae")
        XCTAssertEqual(LyricsRomanizer.romanize("안녕하세요"), "annyeonghaseyo")
        XCTAssertEqual(LyricsRomanizer.romanize("한국어"), "hangukeo")
    }
}
