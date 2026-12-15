import SwiftUI
import XCTest
@testable import Trop

/// Every look and frame of the share card renders.
@MainActor
final class ShareCardTests: XCTestCase {
    private let content = ShareCardContent(
        lines: ["A line to share"], title: "Song", artist: "Artist",
        cover: nil, colors: [], startTime: 12, videoId: "abc"
    )

    func testEveryLookAndFrameRenders() {
        for background in ShareCardBackground.allCases {
            for frame in ShareCardFrame.allCases {
                let style = ShareCardStyle(background: background, frame: frame)
                let card = ShareCard(content: content, style: style, stickers: .constant([]))
                    .frame(width: ShareCard.size.width, height: ShareCard.size.height)
                XCTAssertNotNil(ImageRenderer(content: card).uiImage, "\(background) \(frame)")
            }
        }
    }
}
