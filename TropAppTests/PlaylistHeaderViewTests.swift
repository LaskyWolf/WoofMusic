import SwiftUI
import XCTest
@testable import Trop

/// The playlist header's metadata line, and the header drawing.
@MainActor
final class PlaylistHeaderViewTests: XCTestCase {
    func testMetadataLineListsSongsAndLength() {
        XCTAssertEqual(PlaylistHeaderView.metadataLine(songCount: 12, duration: 2730), "12 songs · 45:30")
    }

    func testMetadataLineUsesSingularForOneSong() {
        XCTAssertEqual(PlaylistHeaderView.metadataLine(songCount: 1, duration: 200), "1 song · 3:20")
    }

    func testMetadataLineSkipsAnUnknownLength() {
        XCTAssertEqual(PlaylistHeaderView.metadataLine(songCount: 4, duration: 0), "4 songs")
    }

    func testMetadataLineIsEmptyWithoutSongs() {
        XCTAssertEqual(PlaylistHeaderView.metadataLine(songCount: 0, duration: 300), "")
    }

    func testMetadataLineShowsHoursForLongPlaylists() {
        XCTAssertEqual(PlaylistHeaderView.metadataLine(songCount: 40, duration: 3725), "40 songs · 1:02:05")
    }

    /// No artwork URL, so the placeholder draws and nothing is fetched.
    func testHeaderRenders() {
        let view = PlaylistHeaderView(
            title: "Downloads",
            subtitle: "On this iPhone",
            songCount: 12,
            duration: 2730,
            onPlay: {},
            onShuffle: {},
            onMore: {}
        )
        .environment(SettingsStore.untouched)
        XCTAssertNotNil(ImageRenderer(content: view.frame(width: 390, height: 300)).uiImage)
    }

    func testEmptyHeaderRenders() {
        let view = PlaylistHeaderView(title: "Downloads", songCount: 0, duration: 0, onPlay: {}, onShuffle: {})
        XCTAssertNotNil(ImageRenderer(content: view.frame(width: 390, height: 300)).uiImage)
    }
}
