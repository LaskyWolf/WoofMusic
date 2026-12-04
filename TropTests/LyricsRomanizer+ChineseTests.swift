import XCTest
@testable import TropLogic

/// Han to pinyin with tone marks.
final class LyricsRomanizerChineseTests: XCTestCase {
    func testCommonWords() {
        XCTAssertEqual(LyricsRomanizer.romanize("我爱你"), "wǒ ài nǐ")
    }
}
