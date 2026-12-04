import SwiftUI
import XCTest
@testable import Trop

/// The edge swipe that goes back a page, and a render of the tab bar root.
@MainActor
final class ContentViewTests: XCTestCase {
    func testRightwardDragFromTheEdgeGoesBack() {
        XCTAssertTrue(ContentView.isBackSwipe(from: CGPoint(x: 10, y: 400), translation: CGSize(width: 120, height: 10)))
    }

    func testDragStartingAwayFromTheEdgeDoesNotGoBack() {
        XCTAssertFalse(ContentView.isBackSwipe(from: CGPoint(x: 40, y: 400), translation: CGSize(width: 120, height: 10)))
    }

    func testShortDragDoesNotGoBack() {
        XCTAssertFalse(ContentView.isBackSwipe(from: CGPoint(x: 10, y: 400), translation: CGSize(width: 80, height: 0)))
    }

    func testMostlyVerticalDragDoesNotGoBack() {
        XCTAssertFalse(ContentView.isBackSwipe(from: CGPoint(x: 10, y: 400), translation: CGSize(width: 100, height: 150)))
    }

    func testLeftwardDragDoesNotGoBack() {
        XCTAssertFalse(ContentView.isBackSwipe(from: CGPoint(x: 10, y: 400), translation: CGSize(width: -120, height: 0)))
    }

    func testRootRenders() {
        let view = ContentView().environment(SettingsStore(saved: nil))
        XCTAssertNotNil(ImageRenderer(content: view.frame(width: 390, height: 300)).uiImage)
    }
}
