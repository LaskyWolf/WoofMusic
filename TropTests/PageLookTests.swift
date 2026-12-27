import XCTest
@testable import TropLogic

final class PageLookTests: XCTestCase {
    private func tones(_ colors: [[UInt8]]) throws -> CoverTones {
        try XCTUnwrap(CoverTones(rgba: colors.flatMap { $0 + [255] }))
    }

    /// Every pair of these colours as a cover: mostly the first, with some of the second.
    func testTextIsReadableOnEveryCover() throws {
        let levels: [UInt8] = [0, 128, 255]
        let colors = levels.flatMap { r in levels.flatMap { g in levels.map { b in [r, g, b] } } }
        for main in colors {
            for other in colors {
                let cover = try tones([main, main, main, other])
                for dark in [true, false] {
                    let look = PageLook(cover, dark: dark)
                    let name = "\(main) \(other) dark: \(dark)"
                    XCTAssertGreaterThanOrEqual(look.ink.contrast(with: look.ground), 8, name)
                    XCTAssertGreaterThanOrEqual(look.softInk.contrast(with: look.ground), 5.5, name)
                    XCTAssertGreaterThanOrEqual(look.accent.contrast(with: look.ground), 3, name)
                    XCTAssertGreaterThanOrEqual(look.onAccent.contrast(with: look.accent), 4.5, name)

                    // The header's text over the cover's harshest pixel. The blur only makes it milder.
                    for pixel in [main, other] {
                        let raw = CoverPalette.RGB(r: Double(pixel[0]) / 255, g: Double(pixel[1]) / 255, b: Double(pixel[2]) / 255)
                        let shown = look.ground.mixed(with: CoverPalette.RGB.black.mixed(with: raw, by: look.backdropBrightness), by: look.backdropOpacity)
                        XCTAssertGreaterThanOrEqual(look.ink.contrast(with: shown), 4.5, name)
                        XCTAssertGreaterThanOrEqual(look.softInk.contrast(with: shown), 3, name)
                    }
                }
            }
        }
    }

    func testThePageTakesTheColourThatFillsTheCover() throws {
        let cover = try tones([[20, 40, 120], [20, 40, 120], [22, 42, 118], [255, 0, 0]])
        XCTAssertEqual(cover.accent, .init(r: 1, g: 0, b: 0))
        XCTAssertGreaterThan(cover.main.b, cover.main.r)
    }

    func testButtonsTakeTheOtherColour() throws {
        // The violet is the more saturated of the two, but it already fills the page.
        let cover = try tones([[90, 50, 120], [90, 50, 120], [90, 50, 120], [242, 150, 120]])
        XCTAssertGreaterThan(cover.accent.r, 0.9)
    }

    func testAPageWithoutACoverIsPurpleWithBlueButtons() throws {
        let tones = try XCTUnwrap(CoverTones.noCover)
        XCTAssertGreaterThan(tones.main.r, tones.main.g)
        XCTAssertEqual(tones.accent.r, 0)
    }

    func testASeeThroughCoverHasNoLook() {
        XCTAssertNil(CoverTones(rgba: [255, 0, 0, 0]))
    }
}
