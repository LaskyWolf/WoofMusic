import UIKit
import XCTest
@testable import Trop

/// The fonts bundled for page titles.
@MainActor
final class CoverPageStyleTests: XCTestCase {
    func testEveryTitleFontIsInTheApp() {
        for font in TitleFont.allCases {
            XCTAssertEqual(font.files.values.filter { UIFont(name: $0, size: 20) == nil }, [], font.rawValue)
        }
    }

    func testAHeavierWeightIsDrawnHeavier() {
        // Every weight of these takes the same room.
        let even: Set<TitleFont> = [.cabinSketch, .handjet, .kodeMono, .londrinaSolid]
        for (font, weights) in TitleTables.shared.weights where !even.contains(font) {
            let widths = weights.map { weight in
                ("Hamburgefonstiv" as NSString).size(withAttributes: [.font: TitleStyle(font: font, weight: weight).uiFont(size: 34)]).width
            }
            XCTAssertEqual(Set(widths).count, weights.count, font.rawValue)
        }
    }

    func testAPageKeepsItsFirstFont() async {
        let id = "test-\(UUID().uuidString)"
        await PageFonts.shared.pick(for: "VL" + id, from: PageFacts(id: id, title: "Techno Bunker", artists: []))
        let first = PageFonts.shared.style(of: id)
        XCTAssertNotNil(first)
        await PageFonts.shared.pick(for: id, from: PageFacts(id: id, title: "Country Roads", artists: []))
        XCTAssertEqual(PageFonts.shared.style(of: id), first)
    }

    func testAFontOnlyWritesItsOwnLetters() {
        let anton = TitleStyle(font: .anton, weight: 400)
        XCTAssertTrue(anton.canWrite("Caf\u{e9} del Mar \u{1F334}"))
        XCTAssertFalse(anton.canWrite("\u{591C}\u{306B}\u{99C6}\u{3051}\u{308B}"))
    }

    func testLikedSongsHasItsOwnCover() {
        let liked = YTItem.playlist(PlaylistItem(id: "VLLM", title: "Liked Music", author: nil, thumbnailUrl: "https://a/b", songCount: nil))
        XCTAssertNotNil(LikedCover.address.flatMap(URL.init(string:)).flatMap { UIImage(contentsOfFile: $0.path) })
        XCTAssertEqual(liked.thumbnailUrl, LikedCover.address)
        XCTAssertNil(LikedCover.address(for: "PL1"))
    }
}
