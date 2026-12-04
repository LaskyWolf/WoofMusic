import SwiftUI
import XCTest
@testable import Trop

/// The sync status text, the account card's status line, and the page drawing.
@MainActor
final class SyncSettingsViewTests: XCTestCase {
    func testSyncingSaysSyncing() {
        XCTAssertEqual(SettingsSync.State.syncing.summary(lastSync: nil), "Syncing…")
    }

    func testFailedSaysNotSynced() {
        XCTAssertEqual(SettingsSync.State.failed("Offline").summary(lastSync: .now), "Not Synced")
    }

    func testIdleWithoutASyncSaysNotSyncedYet() {
        XCTAssertEqual(SettingsSync.State.idle.summary(lastSync: nil), "Not Synced Yet")
    }

    func testIdleAfterASyncSaysWhen() {
        let date = Date(timeIntervalSince1970: 1_780_000_000)
        let expected = "Synced \(date.formatted(date: .abbreviated, time: .shortened))"
        XCTAssertEqual(SettingsSync.State.idle.summary(lastSync: date), expected)
    }

    func testCardWithoutCodeAsksForOne() {
        let status = SyncCodeCard.status(hasCode: false, isLost: false, state: .idle, summary: "Not Synced Yet")
        XCTAssertEqual(status.text, "Make a code, or use the one from another Woof app.")
        XCTAssertFalse(status.isProblem)
    }

    func testCardWithLostCodeIsAProblem() {
        let status = SyncCodeCard.status(hasCode: true, isLost: true, state: .idle, summary: "Not Synced Yet")
        XCTAssertEqual(status.text, "This code no longer works. Tap to replace it.")
        XCTAssertTrue(status.isProblem)
    }

    func testCardWithFailedSyncShowsTheSummaryAsAProblem() {
        let status = SyncCodeCard.status(hasCode: true, isLost: false, state: .failed("Offline"), summary: "Not Synced")
        XCTAssertEqual(status.text, "Not Synced")
        XCTAssertTrue(status.isProblem)
    }

    func testCardWithWorkingSyncShowsTheSummary() {
        let status = SyncCodeCard.status(hasCode: true, isLost: false, state: .idle, summary: "Synced today")
        XCTAssertEqual(status.text, "Synced today")
        XCTAssertFalse(status.isProblem)
    }

    /// Hosted without a window, so nothing appears and no sync starts.
    func testPageRenders() {
        let view = NavigationStack { SyncSettingsView() }
            .environment(MiniPlayerScrollState())
            .environment(SettingsStore.untouched)
        let host = UIHostingController(rootView: view)
        host.view.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
        host.view.layoutIfNeeded()
        XCTAssertNotNil(host.view)
    }
}
