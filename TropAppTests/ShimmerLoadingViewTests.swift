import SwiftUI
import XCTest
@testable import Trop

/// The order of Home's loading placeholders, and the shimmer's sweep timing.
@MainActor
final class ShimmerLoadingViewTests: XCTestCase {
    func testHomeShowsKeepListeningAndQuickPicks() {
        XCTAssertEqual(
            ShimmerLoadingView.localSectionOrder(isChipFeed: false, showQuickPicks: true),
            [.keepListening, .quickPicks]
        )
    }

    func testHomeWithoutQuickPicksShowsOnlyKeepListening() {
        XCTAssertEqual(ShimmerLoadingView.localSectionOrder(isChipFeed: false, showQuickPicks: false), [.keepListening])
    }

    func testChipFeedHasNoLocalSections() {
        XCTAssertEqual(ShimmerLoadingView.localSectionOrder(isChipFeed: true, showQuickPicks: true), [])
    }

    func testMusicFeedAlternatesCardsAndSongs() {
        XCTAssertEqual(ShimmerLoadingView.feedSectionOrder(isPodcastFeed: false), [.squares, .list, .squares])
    }

    func testPodcastFeedShowsThreeDialShelves() {
        XCTAssertEqual(ShimmerLoadingView.feedSectionOrder(isPodcastFeed: true), [.dials, .dials, .dials])
    }

    func testShimmerPhaseRunsFromZeroThroughOneSweep() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        XCTAssertEqual(shimmerPhase(at: start), 0, accuracy: 0.0001)
        XCTAssertEqual(shimmerPhase(at: start.addingTimeInterval(0.8)), 0.5, accuracy: 0.0001)
    }

    func testShimmerPhaseStartsOverEachSweep() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        XCTAssertEqual(shimmerPhase(at: start.addingTimeInterval(1.6 + 0.4)), 0.25, accuracy: 0.0001)
    }

    func testLoadingViewRenders() {
        let view = ShimmerLoadingView().environment(SettingsStore.untouched)
        XCTAssertNotNil(ImageRenderer(content: view.frame(width: 390, height: 300)).uiImage)
    }

    func testPodcastLoadingViewRenders() {
        let view = ShimmerLoadingView(isChipFeed: true, isPodcastFeed: true)
        XCTAssertNotNil(ImageRenderer(content: view.frame(width: 390, height: 300)).uiImage)
    }
}
