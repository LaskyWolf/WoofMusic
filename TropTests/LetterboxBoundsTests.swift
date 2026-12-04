import XCTest
@testable import TropLogic

/// Trimming black bars from a thumbnail, on small hand-made images.
final class LetterboxBoundsTests: XCTestCase {
    /// A `width × height` image, black where `isBlack` says so and mid-grey elsewhere.
    private func image(_ width: Int, _ height: Int, isBlack: (Int, Int) -> Bool) -> [UInt8] {
        (0..<height).flatMap { y in
            (0..<width).flatMap { x -> [UInt8] in isBlack(x, y) ? [0, 0, 0, 255] : [128, 128, 128, 255] }
        }
    }

    func testTrimsBarsOnEveryEdge() {
        // Picture at x 2...7, y 1...3 inside a 10 × 5 frame.
        let pixels = image(10, 5) { x, y in !(2...7).contains(x) || !(1...3).contains(y) }
        let content = LetterboxBounds.content(rgba: pixels, width: 10, height: 5)
        XCTAssertEqual(content?.x, 2...7)
        XCTAssertEqual(content?.y, 1...3)
    }

    func testDarkSpecksInABarStillCountAsBar() {
        // One grey pixel in a 20-pixel black column is 95% black: still a bar.
        let pixels = image(4, 20) { x, y in x == 0 && y != 5 }
        XCTAssertEqual(LetterboxBounds.content(rgba: pixels, width: 4, height: 20)?.x, 1...3)
    }

    func testNoBarsAndAllBlack() {
        let grey = image(3, 3) { _, _ in false }
        XCTAssertEqual(LetterboxBounds.content(rgba: grey, width: 3, height: 3)?.x, 0...2)
        XCTAssertNil(LetterboxBounds.content(rgba: image(3, 3) { _, _ in true }, width: 3, height: 3))
        XCTAssertNil(LetterboxBounds.content(rgba: [], width: 0, height: 0))
    }
}
