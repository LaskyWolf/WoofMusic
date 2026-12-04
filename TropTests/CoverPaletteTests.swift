import XCTest
@testable import TropLogic

final class CoverPaletteTests: XCTestCase {
    private func pixels(_ colors: [(UInt8, UInt8, UInt8, UInt8)]) -> [UInt8] {
        colors.flatMap { [$0.0, $0.1, $0.2, $0.3] }
    }

    func testPicksTheMostVibrantAndADistinctSecond() throws {
        let rgba = pixels([(128, 128, 128, 255), (255, 0, 0, 255), (0, 0, 255, 255), (250, 10, 10, 255)])
        let palette = try XCTUnwrap(CoverPalette.pick(rgba: rgba))
        XCTAssertEqual(palette.primary, .init(r: 1, g: 0, b: 0))
        XCTAssertEqual(palette.secondary, .init(r: 0, g: 0, b: 1))
    }

    func testDarkensThePrimaryWhenEveryPixelIsAlike() throws {
        let palette = try XCTUnwrap(CoverPalette.pick(rgba: pixels([(255, 255, 255, 255), (255, 255, 255, 255)])))
        XCTAssertEqual(palette.secondary.r, 0.8, accuracy: 0.001)
    }

    func testIgnoresSeeThroughPixels() {
        XCTAssertNil(CoverPalette.pick(rgba: pixels([(255, 0, 0, 100), (0, 255, 0, 0)])))
        XCTAssertNil(CoverPalette.pick(rgba: []))
    }
}
