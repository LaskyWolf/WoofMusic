import XCTest
@testable import TropLogic

final class TitleFontTests: XCTestCase {
    private func pick(_ title: String, _ genres: [String] = [], id: String = "a", vivid: Bool = true) -> TitleFont {
        TitleFont.pick(id: id, title: title, genres: genres, isVivid: vivid)
    }

    func testTheTitleComesBeforeTheGenres() {
        XCTAssertEqual(pick("Merry Christmas", ["metal"]), .mountainsOfChristmas)
        XCTAssertEqual(pick("Midnight Drive", ["metal"]), .fasterOne)
    }

    func testGenresCountInTheirOrder() {
        XCTAssertEqual(pick("Album", ["country", "metal"]), .rye)
        XCTAssertTrue([.bungee, .anton, .bowlbyOne, .sedgwickAve, .archivoBlack, .rubikMonoOne].contains(pick("Album", ["american", "hip-hop"])))
    }

    func testMatchesWholeWordsOnly() {
        // "rap" is in "Rapture", and "game" in "Gamera".
        XCTAssertEqual(pick("Rapture Gamera"), pick("Something"))
    }

    func testTheSamePageKeepsItsFont() {
        XCTAssertEqual(pick("One", id: "MPREb_x"), pick("Two", id: "MPREb_x"))
        XCTAssertGreaterThan(Set((0..<40).map { pick("One", id: "id\($0)") }).count, 3)
    }
}
