import Foundation
import XCTest
@testable import Trop

/// Settings read from a saved suite, and the rule that only one transition is on.
@MainActor
final class SettingsStoreTests: XCTestCase {
    private var suite: UserDefaults!
    private let suiteName = "SettingsStoreTests"

    override func setUp() {
        super.setUp()
        suite = UserDefaults(suiteName: suiteName)
        suite.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        suite.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testMissingValuesUseTheDefaults() {
        let store = SettingsStore(saved: suite)
        XCTAssertFalse(store.autoMixEnabled)
        XCTAssertFalse(store.crossfadeEnabled)
        XCTAssertEqual(store.crossfadeSeconds, 6)
        XCTAssertTrue(store.gaplessPlayback)
    }

    func testSavedValuesAreRead() {
        suite.set(true, forKey: "settings.crossfadeEnabled")
        suite.set(9.0, forKey: "settings.crossfadeSeconds")
        suite.set(false, forKey: "settings.gaplessPlayback")
        let store = SettingsStore(saved: suite)
        XCTAssertTrue(store.crossfadeEnabled)
        XCTAssertEqual(store.crossfadeSeconds, 9)
        XCTAssertFalse(store.gaplessPlayback)
    }

    /// An older version could save both on; AutoMix wins.
    func testAutoMixWinsWhenBothWereSaved() {
        suite.set(true, forKey: "settings.autoMixEnabled")
        suite.set(true, forKey: "settings.crossfadeEnabled")
        let store = SettingsStore(saved: suite)
        XCTAssertTrue(store.autoMixEnabled)
        XCTAssertFalse(store.crossfadeEnabled)
    }

    func testTurningOneTransitionOnTurnsTheOtherOff() {
        let store = SettingsStore(saved: suite)
        store.autoMixEnabled = true
        store.crossfadeEnabled = true
        XCTAssertFalse(store.autoMixEnabled)
        store.autoMixEnabled = true
        XCTAssertFalse(store.crossfadeEnabled)
    }
}
