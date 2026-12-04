import XCTest
@testable import TropLogic

/// Russian and Ukrainian letters, case kept.
final class LyricsRomanizerCyrillicTests: XCTestCase {
    func testCommonWords() {
        XCTAssertEqual(LyricsRomanizer.romanize("Привет мир"), "Privet mir")
        XCTAssertEqual(LyricsRomanizer.romanize("Київ"), "Kiyiv")
    }
}
