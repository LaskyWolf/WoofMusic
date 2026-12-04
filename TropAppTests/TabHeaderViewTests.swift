import SwiftUI
import XCTest
@testable import Trop

/// The bell's badge text and spoken label, and the header drawing.
@MainActor
final class TabHeaderViewTests: XCTestCase {
    private typealias Header = TabHeaderView<EmptyView>

    func testBadgeShowsTheCountUpToNine() {
        XCTAssertEqual(Header.badgeText(1), "1")
        XCTAssertEqual(Header.badgeText(9), "9")
    }

    func testBadgeShowsNinePlusAboveNine() {
        XCTAssertEqual(Header.badgeText(10), "9+")
        XCTAssertEqual(Header.badgeText(250), "9+")
    }

    /// The badge is hidden at zero, but its text stays "1" so it fades out cleanly.
    func testBadgeShowsOneAtZero() {
        XCTAssertEqual(Header.badgeText(0), "1")
    }

    func testNotificationsLabelSaysHowManyAreNew() {
        XCTAssertEqual(Header.notificationsLabel(unseen: 3), "Notifications, 3 new")
    }

    func testNotificationsLabelIsPlainWithNothingNew() {
        XCTAssertEqual(Header.notificationsLabel(unseen: 0), "Notifications")
    }

    func testHeaderRenders() {
        let view = TabHeaderView(title: "Library", path: .constant(NavigationPath()), onAdd: {}) { EmptyView() }
            .environment(SettingsStore.untouched)
        let renderer = ImageRenderer(content: view.frame(width: 390, height: 300))
        XCTAssertNotNil(renderer.uiImage)
    }
}
