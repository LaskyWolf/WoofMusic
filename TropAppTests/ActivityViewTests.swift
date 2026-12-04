import XCTest
@testable import Trop

/// Which releases stay in Notifications, and a fresh store's empty state.
@MainActor
final class ActivityViewTests: XCTestCase {
    private func item(_ id: String, isRead: Bool = false) -> ActivityItem {
        ActivityItem(
            id: id,
            message: "Nova released Midnight Drive",
            time: "2 days ago",
            thumbnail: nil,
            route: nil,
            release: ReleaseMatch(artist: "Nova", title: "Midnight Drive", albumId: "MPREb_\(id)"),
            isRead: isRead
        )
    }

    func testHeardReleasesLeaveTheList() {
        let items = [item("a"), item("b"), item("c")]
        let kept = ActivityStore.unheard(items, heardIds: ["b"], seenIds: [])
        XCTAssertEqual(kept.map(\.id), ["a", "c"])
    }

    func testSeenReleasesAreMarkedRead() {
        let kept = ActivityStore.unheard([item("a"), item("b")], heardIds: [], seenIds: ["b"])
        XCTAssertEqual(kept.map(\.isRead), [false, true])
    }

    func testAReadReleaseStaysRead() {
        let kept = ActivityStore.unheard([item("a", isRead: true)], heardIds: [], seenIds: [])
        XCTAssertEqual(kept.first?.isRead, true)
    }

    func testSectionIdIsItsTitle() {
        XCTAssertEqual(ActivitySection(title: "New releases", items: []).id, "New releases")
    }

    func testNewStoreHasNothingLoadedAndNothingUnseen() {
        let store = ActivityStore()
        XCTAssertNil(store.sections)
        XCTAssertEqual(store.unseen, 0)
        XCTAssertEqual(store.arrivals, 0)
    }

    /// With nothing loaded there is nothing to save, so no setting is written.
    func testMarkingAllSeenOnAnEmptyStoreReturnsNothing() {
        let store = ActivityStore()
        XCTAssertTrue(store.markAllSeen().isEmpty)
        XCTAssertNil(store.sections)
    }
}
