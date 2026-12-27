import XCTest
@testable import Trop

/// Speed rounding, its limits, the labels and the saved show speeds.
@MainActor
final class PlaybackSpeedTests: XCTestCase {
    private var savedRates: Any?

    override func setUp() {
        super.setUp()
        savedRates = UserDefaults.standard.object(forKey: PlaybackSpeed.showRatesKey)
    }

    override func tearDown() {
        UserDefaults.standard.set(savedRates, forKey: PlaybackSpeed.showRatesKey)
        super.tearDown()
    }

    func testSpeedRoundsToTheNearestStep() {
        XCTAssertEqual(PlaybackSpeed.snapped(1.26), 1.25)
        XCTAssertEqual(PlaybackSpeed.snapped(1.024), 1)
        XCTAssertEqual(PlaybackSpeed.snapped(1.03), 1.05, accuracy: 1e-12)
    }

    func testCommonSpeedsComeOutExact() {
        XCTAssertEqual(PlaybackSpeed.snapped(1.25), 1.25)
        XCTAssertEqual(PlaybackSpeed.snapped(1.5), 1.5)
    }

    func testSpeedStaysWithinTheLimits() {
        XCTAssertEqual(PlaybackSpeed.snapped(0.1), PlaybackSpeed.lowest)
        XCTAssertEqual(PlaybackSpeed.snapped(9), PlaybackSpeed.highest)
    }

    func testPresetsAreAscendingReachableSpeeds() {
        XCTAssertEqual(PlaybackSpeed.presets, PlaybackSpeed.presets.sorted())
        for preset in PlaybackSpeed.presets {
            XCTAssertEqual(PlaybackSpeed.snapped(preset), preset)
        }
    }

    func testNotchesArePresets() {
        XCTAssertTrue(Set(PlaybackSpeed.notches).isSubset(of: Set(PlaybackSpeed.presets)))
    }

    func testWholeSpeedsHaveNoDecimals() {
        XCTAssertEqual(PlaybackSpeed.label(1), "1×")
        XCTAssertEqual(PlaybackSpeed.label(2), "2×")
    }

    func testLabelKeepsTwoDecimals() {
        let label = PlaybackSpeed.label(1.25)
        XCTAssertTrue(label.hasSuffix("×"))
        XCTAssertTrue(label.contains("25"))
    }

    func testShowsAtNormalSpeedDoNotCountAsChanged() {
        UserDefaults.standard.set(["a": 1.0], forKey: PlaybackSpeed.showRatesKey)
        XCTAssertFalse(PlaybackSpeed.hasChangedShow)
        UserDefaults.standard.set(["a": 1.0, "b": 1.5], forKey: PlaybackSpeed.showRatesKey)
        XCTAssertTrue(PlaybackSpeed.hasChangedShow)
    }

    func testNoSavedShowsIsUnchanged() {
        UserDefaults.standard.removeObject(forKey: PlaybackSpeed.showRatesKey)
        XCTAssertFalse(PlaybackSpeed.hasChangedShow)
    }

    func testPitchLabels() {
        XCTAssertEqual(PlaybackSpeed.pitchLabel(0), "0")
        XCTAssertEqual(PlaybackSpeed.pitchLabel(2), "+2")
    }

    func testANewSongGoesBackToItsOwnKey() {
        let speed = PlaybackSpeed.shared
        speed.select(videoId: "pitch-a", podcastId: nil)
        speed.setPitch(20)
        XCTAssertEqual(speed.pitch, 12)
        XCTAssertEqual(speed.pitchFactor, 2, accuracy: 1e-9)
        speed.select(videoId: "pitch-a", podcastId: nil)
        XCTAssertEqual(speed.pitch, 12)
        speed.select(videoId: "pitch-b", podcastId: nil)
        XCTAssertEqual(speed.pitch, 0)
    }
}
