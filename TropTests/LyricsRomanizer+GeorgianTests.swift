import XCTest
@testable import TropLogic

/// Mkhedruli letters.
final class LyricsRomanizerGeorgianTests: XCTestCase {
    func testCommonWords() {
        XCTAssertEqual(LyricsRomanizer.romanize("გამარჯობა"), "gamarjoba")
    }
}
