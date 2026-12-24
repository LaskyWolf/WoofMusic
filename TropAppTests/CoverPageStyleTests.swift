import UIKit
import XCTest
@testable import Trop

/// The fonts bundled for page titles.
@MainActor
final class CoverPageStyleTests: XCTestCase {
    func testEveryTitleFontIsInTheApp() {
        XCTAssertEqual(TitleFont.allCases.filter { UIFont(name: $0.rawValue, size: 20) == nil }, [])
    }

    func testAFontOnlyWritesItsOwnLetters() {
        XCTAssertTrue(TitleFont.anton.canWrite("Caf\u{e9} del Mar \u{1F334}"))
        XCTAssertFalse(TitleFont.anton.canWrite("\u{591C}\u{306B}\u{99C6}\u{3051}\u{308B}"))
    }

    func testLikedSongsHasItsOwnCover() {
        let liked = YTItem.playlist(PlaylistItem(id: "VLLM", title: "Liked Music", author: nil, thumbnailUrl: "https://a/b", songCount: nil))
        XCTAssertNotNil(LikedCover.address.flatMap(URL.init(string:)).flatMap { UIImage(contentsOfFile: $0.path) })
        XCTAssertEqual(liked.thumbnailUrl, LikedCover.address)
        XCTAssertNil(LikedCover.address(for: "PL1"))
    }
}
