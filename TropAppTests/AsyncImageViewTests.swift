import SwiftUI
import XCTest
@testable import Trop

/// How cover addresses are resized, and the placeholder a missing cover shows.
@MainActor
final class AsyncImageViewTests: XCTestCase {
    func testGoogleCoverIsAskedAtTheRequestedSize() {
        let url = "https://lh3.googleusercontent.com/abc=w60-h60-l90-rj"
        XCTAssertEqual(normalizeThumbnailURL(url, pixels: 544), "https://lh3.googleusercontent.com/abc=w544-h544-l90-rj")
    }

    func testCoverAlreadyAtTheSizeStaysTheSame() {
        let url = "https://lh3.googleusercontent.com/abc=w60-h60-l90-rj"
        XCTAssertEqual(normalizeThumbnailURL(url, pixels: 60), url)
    }

    func testCoverWithoutSizeGetsAnExplicitSize() {
        XCTAssertEqual(
            normalizeThumbnailURL("https://lh3.googleusercontent.com/abc", pixels: 300),
            "https://lh3.googleusercontent.com/abc=w300-h300"
        )
    }

    func testAvatarDropsItsCropAndOptionsForASize() {
        let url = "https://yt3.ggpht.com/abc=s88-c-k-c0x00ffffff-no-rj"
        XCTAssertEqual(normalizeThumbnailURL(url, pixels: 120), "https://yt3.ggpht.com/abc=w120-h120")
    }

    func testCropSuffixIsRemovedFromAnyAddress() {
        XCTAssertEqual(normalizeThumbnailURL("https://example.com/a=s120-c", pixels: 300), "https://example.com/a=s120")
    }

    func testVideoPictureAddressIsLeftAlone() {
        let url = "https://i.ytimg.com/vi/abc/hqdefault.jpg"
        XCTAssertEqual(normalizeThumbnailURL(url, pixels: 300), url)
    }

    /// Zero pixels is the size-free key: two sizes of one cover share it.
    func testTwoSizesOfOneCoverShareTheSizeFreeKey() {
        let small = normalizeThumbnailURL("https://lh3.googleusercontent.com/abc=w60-h60-l90-rj", pixels: 0)
        let large = normalizeThumbnailURL("https://lh3.googleusercontent.com/abc=w544-h544-l90-rj", pixels: 0)
        XCTAssertEqual(small, large)
    }

    func testViewWithoutAddressRendersItsPlaceholder() {
        let renderer = ImageRenderer(content: AsyncImageView(url: nil).frame(width: 390, height: 300))
        XCTAssertNotNil(renderer.uiImage)
    }
}
