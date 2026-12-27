import XCTest
@testable import Trop

/// The transition log line, why AutoMix gave up, and mpv's cubic volume.
@MainActor
final class CrossfadeTests: XCTestCase {
    private func result(bpm: Double?) -> TrackAnalyzer.Result {
        TrackAnalyzer.Result(soundStart: 0, soundEnd: 40, bpm: bpm, firstBeat: 0, downbeat: 0)
    }

    func testANewCrossfadeIsIdle() {
        let crossfade = Crossfade()
        XCTAssertNil(crossfade.mixingInto)
        XCTAssertFalse(crossfade.hasPromoted)
        XCTAssertTrue(crossfade.history.isEmpty)
    }

    func testVolumeIsTheCubeRootOfTheGain() {
        XCTAssertEqual(Crossfade.mpvVolume(1), "100.0000")
        XCTAssertEqual(Crossfade.mpvVolume(0.125), "50.0000")
        XCTAssertEqual(Crossfade.mpvVolume(0), "0.0000")
    }

    func testNegativeGainIsSilence() {
        XCTAssertEqual(Crossfade.mpvVolume(-0.5), "0.0000")
    }

    func testBlockerNamesTheSongThatWasNotAnalysed() {
        XCTAssertEqual(Crossfade.autoMixBlocker(tail: nil, head: result(bpm: 120)), "the outgoing song could not be analysed")
        XCTAssertEqual(Crossfade.autoMixBlocker(tail: result(bpm: 120), head: nil), "the next song could not be analysed")
    }

    func testBlockerNamesTheSongWithoutABeat() {
        XCTAssertEqual(Crossfade.autoMixBlocker(tail: result(bpm: nil), head: result(bpm: 120)), "no steady beat in the outgoing song")
        XCTAssertEqual(Crossfade.autoMixBlocker(tail: result(bpm: 120), head: result(bpm: nil)), "no steady beat in the next song")
    }

    func testBlockerReportsTheTempoGapInPercent() {
        XCTAssertEqual(Crossfade.autoMixBlocker(tail: result(bpm: 128), head: result(bpm: 100)), "tempo gap of 28%")
    }

    /// 64 BPM is heard as 128, so the tempos match.
    func testBlockerUsesTheDoubledTempo() {
        XCTAssertEqual(
            Crossfade.autoMixBlocker(tail: result(bpm: 128), head: result(bpm: 64)),
            "no room for a mix before the song goes quiet"
        )
    }

    func testCrossfadeSummaryWithoutAnalysis() {
        let mix = MixPlanner.Mix(fadeStart: 180, fadeLength: 6, inStart: 0.5, speed: 1)
        XCTAssertEqual(
            Crossfade.summary(of: mix, style: .blend, tail: nil, head: nil),
            "crossfade at 180.0s for 6.0s, next from 0.5s, speed 1.000, bpm 0 → 0, key ? → ? (unknown), duck until none"
        )
    }

    func testBeatMixSummaryShowsBeatsStyleAndKeys() {
        let mix = MixPlanner.Mix(fadeStart: 150, fadeLength: 8, inStart: 1, speed: 0.98, beats: 16, beatPeriod: 0.5, duckUntil: 0.25)
        var tail = result(bpm: 128)
        tail.key = TrackAnalyzer.Key(pitchClass: 0, isMinor: false)
        var head = result(bpm: 126)
        head.key = TrackAnalyzer.Key(pitchClass: 9, isMinor: true)
        let summary = Crossfade.summary(of: mix, style: .sweep, tail: tail, head: head)
        XCTAssertTrue(summary.hasPrefix("AutoMix 16 beats, style sweep, at 150.0s"))
        XCTAssertTrue(summary.contains("bpm 128 → 126"))
        XCTAssertTrue(summary.contains("key 8B → 8A (compatible)"))
        XCTAssertTrue(summary.hasSuffix("duck until 0.25"))
    }

    func testTimedAutoMixSummary() {
        let mix = MixPlanner.Mix(fadeStart: 100, fadeLength: 8, inStart: 0, speed: 1)
        XCTAssertTrue(Crossfade.summary(of: mix, style: .echo, tail: nil, head: nil).hasPrefix("AutoMix timed, style echo, at 100.0s"))
    }

    func testASwitchFadeStartsWithTheOldSongAndEndsWithTheNew() {
        let start = SwitchFade.gains(at: 0, from: 0.5)
        XCTAssertEqual(start.outgoing, 0.5, accuracy: 0.001)
        XCTAssertEqual(start.incoming, 0, accuracy: 0.001)
        let end = SwitchFade.gains(at: 2, from: 0.5)
        XCTAssertEqual(end.outgoing, 0, accuracy: 0.001)
        XCTAssertEqual(end.incoming, 1, accuracy: 0.001)
    }

    func testASecondPickRightAfterCutsTheFade() {
        let fade = SwitchFade()
        let start = Date()
        XCTAssertTrue(fade.pick("a", at: start, isOn: true))
        XCTAssertFalse(fade.takeCut(for: "a"), "One tap fades")
        XCTAssertTrue(fade.pick("b", at: start + 0.4, isOn: true))
        XCTAssertFalse(fade.takeCut(for: "a"), "Only the song picked last")
        XCTAssertTrue(fade.takeCut(for: "b"))
        XCTAssertFalse(fade.takeCut(for: "b"), "Once per pick")
        XCTAssertTrue(fade.pick("c", at: start + 1, isOn: true))
        XCTAssertFalse(fade.takeCut(for: "c"), "Later than the window")
    }

    func testTheSameSongPickedTwicePlaysOn() {
        let fade = SwitchFade()
        let start = Date()
        XCTAssertTrue(fade.pick("a", at: start, isOn: true))
        XCTAssertFalse(fade.pick("a", at: start + 0.2, isOn: true))
        XCTAssertTrue(fade.takeCut(for: "a"), "Still loading: no fade")
        XCTAssertFalse(fade.pick("a", at: start + 0.3, isOn: true))
        XCTAssertFalse(fade.takeCut(for: "a"), "Already loaded: nothing left to cut")
        XCTAssertTrue(fade.pick("a", at: start + 0.6, isOn: true), "Later it starts over")
    }

    func testPicksAreAllNewWithTheFadeOff() {
        let fade = SwitchFade()
        let start = Date()
        XCTAssertTrue(fade.pick("a", at: start, isOn: false))
        XCTAssertTrue(fade.pick("a", at: start + 0.1, isOn: false))
        XCTAssertFalse(fade.takeCut(for: "a"))
    }
}
