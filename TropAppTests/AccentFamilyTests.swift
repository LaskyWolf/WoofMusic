import SwiftUI
import XCTest
@testable import Trop

/// The accent picker's families and the ink on an accent.
final class AccentFamilyTests: XCTestCase {
    func testEveryAccentIsInExactlyOneFamily() {
        let names = AccentPreset.families.flatMap { $0.map(\.name) }
        XCTAssertEqual(names.count, AccentPreset.all.count)
        XCTAssertEqual(Set(names), Set(AccentPreset.all.map(\.name)))
    }

    func testFindsTheFamilyOfAnAccent() {
        XCTAssertEqual(AccentPreset.family(of: "Sakura").map(\.name), ["Pink", "Sakura", "Rose", "Bubblegum", "Blush"])
        XCTAssertEqual(AccentPreset.family(of: "Default Blue").first?.name, "Default Blue")
    }

    func testUnknownAccentOpensTheFirstFamily() {
        XCTAssertEqual(AccentPreset.family(of: "Nope"), AccentPreset.families[0])
    }

    func testInkIsBlackOnLightAndWhiteOnDark() {
        XCTAssertEqual(Color(red: 0.98, green: 0.70, blue: 0.15).readableInk, .black) // Amber
        XCTAssertEqual(Color(red: 0.14, green: 0.25, blue: 0.62).readableInk, .white) // Navy
    }
}
