import XCTest
@testable import TropLogic

/// The shape of each transition style: volumes, filters, sends and the tape stop's speed over a mix.
final class CrossfadeTests: XCTestCase {
    private func at(_ style: MixPlanner.Style, _ t: Double, duck: Double = 1) -> MixFrame {
        MixFrame.at(style, t: t, beats: 16, duck: duck, strength: 1)
    }

    func testEqualPowerFade() {
        for t in stride(from: 0.0, through: 1, by: 0.125) {
            let frame = at(.blend, t)
            XCTAssertEqual(frame.outgoing ?? 0, t < 0.5 ? 1 : cos((t - 0.5) * .pi), accuracy: 1e-9)
            XCTAssertEqual(frame.incoming ?? 0, t < 0.5 ? sin(t * .pi) : 1, accuracy: 1e-9)
        }
        XCTAssertEqual(at(.blend, 0.25, duck: 0.5).incoming ?? 0, sin(0.25 * .pi) * 0.5, accuracy: 1e-9)
    }

    func testRiserAndTapeStopWaitForTheHalfwayBar() {
        for style in [MixPlanner.Style.riser, .tapeStop] {
            XCTAssertEqual(at(style, 0.4).incoming, 0)
            XCTAssertEqual(at(style, 0.6).incoming ?? 0, 1, accuracy: 1e-9)
        }
        // The tape stop slows only in its last beats before halfway.
        XCTAssertEqual(at(.tapeStop, 0.2).outSpeed, 1)
        XCTAssertEqual(at(.tapeStop, 0.5).outSpeed ?? 0, MixFrame.tapeStopSpeed, accuracy: 1e-9)
        XCTAssertEqual(at(.tapeStop, 0.5).outgoing ?? 1, 0, accuracy: 1e-9)
        // The riser's dry sound drops out after halfway while its reverb rings on.
        XCTAssertEqual(at(.riser, 0.4).dry, 1)
        XCTAssertEqual(at(.riser, 0.6).dry, 0)
        XCTAssertGreaterThan(at(.riser, 0.45).verbSend ?? 0, 0.5)
    }

    func testSwapFiltersTheIncomingSongFirst() {
        let first = at(.swap, 0.25)
        XCTAssertEqual(first.inHighPass.mix, 1)
        XCTAssertEqual(first.outLowPass, MixFrame.Filter())
        let second = at(.swap, 0.75)
        XCTAssertEqual(second.inHighPass.mix ?? 1, 0.5, accuracy: 1e-9)
        XCTAssertEqual(second.outLowPass.mix, 1)
        XCTAssertLessThan(second.outLowPass.cutoff ?? .infinity, MixFrame.lowPassSweep.to)
        let start = MixFrame.start(.swap, strength: 1)
        XCTAssertEqual(start.inHighPass, MixFrame.Filter(cutoff: MixFrame.swapHighs, mix: 1))
        XCTAssertEqual(start.outLowPass.cutoff, MixFrame.lowPassSweep.to)
    }

    func testSweepOpensThenRises() {
        XCTAssertEqual(MixFrame.start(.sweep, strength: 1).inLowPass, MixFrame.Filter(cutoff: MixFrame.lowPassSweep.from, mix: 1))
        // At zero strength the low-pass starts open, so the sweep is silent.
        XCTAssertEqual(MixFrame.start(.sweep, strength: 0).inLowPass.cutoff ?? 0, MixFrame.lowPassSweep.to, accuracy: 1e-6)
        XCTAssertEqual(at(.sweep, 0.25).outHighPass.mix, 0.5)
        let late = at(.sweep, 1)
        XCTAssertEqual(late.inLowPass.mix, 0)
        XCTAssertEqual(late.outHighPass.cutoff ?? 0, MixFrame.highPassSweep.to, accuracy: 1e-6)
    }

    func testEchoAndWashFadeTheDryPathOnly() {
        for style in [MixPlanner.Style.echo, .wash] {
            XCTAssertEqual(at(style, 0.95).outgoing, 1)
            XCTAssertLessThan(at(style, 0.95).dry ?? 1, 0.2)
        }
        // The echo is fed by the last bar only, peaking in its middle.
        XCTAssertEqual(at(.echo, 0.5).echoSend, 0)
        XCTAssertEqual(at(.echo, 1 - 2.0 / 16).echoSend ?? 0, 1, accuracy: 1e-9)
        XCTAssertEqual(at(.echo, 1).echoSend ?? 1, 0, accuracy: 1e-9)
        // The reverb send is closed again at the end, so it leaves a tail and not a cut.
        XCTAssertEqual(at(.wash, 1).verbSend, 0)
    }

    func testDuckAndTails() {
        var mix = MixPlanner.Mix(fadeStart: 0, fadeLength: 16, inStart: 0, speed: 1)
        XCTAssertEqual(MixFrame.duck(mix, t: 0), 1)
        mix.beats = 16
        mix.duckUntil = 0.5
        XCTAssertEqual(MixFrame.duck(mix, t: 0.25), MixPlanner.duckLevel)
        XCTAssertEqual(MixFrame.duck(mix, t: 0.5 + 2.0 / 16), 1)
        XCTAssertNil(MixFrame.tailSeconds(.tapeStop, period: 0.5))
        XCTAssertEqual(MixFrame.tailSeconds(.riser, period: 0.5), MixPlanner.washTail)
        XCTAssertEqual(MixFrame.tailSeconds(.echo, period: 0.5), MixPlanner.echoTail(period: 0.5))
    }

    func testBeatLockNudgesTheIncomingSpeed() {
        let mix = MixPlanner.Mix(fadeStart: 100, fadeLength: 16, inStart: 10, speed: 1.02)
        // On time: the matched speed stays.
        XCTAssertEqual(MixFrame.lockedSpeed(mix, outgoing: 104, incoming: 10 + 4 * 1.02), 1.02, accuracy: 1e-9)
        // Ahead slows down, behind speeds up, each by at most the largest correction.
        let ahead = MixFrame.lockedSpeed(mix, outgoing: 104, incoming: 14.2)
        XCTAssertLessThan(ahead, 1.02)
        XCTAssertEqual(MixFrame.lockedSpeed(mix, outgoing: 104, incoming: 30), 1.02 * (1 - MixFrame.maxLockCorrection), accuracy: 1e-9)
        XCTAssertEqual(MixFrame.lockedSpeed(mix, outgoing: 104, incoming: 0), 1.02 * (1 + MixFrame.maxLockCorrection), accuracy: 1e-9)
    }

    func testLoopClockCountsEachJumpBack() {
        var clock = MixFrame.LoopClock(length: 2)
        for position in [10.0, 10.5, 11.5, 10.1, 11.0, 11.9, 10.0] { clock.track(position) }
        XCTAssertEqual(clock.offset, 4)
        // A small step back is jitter, not a loop.
        clock.track(9.8)
        XCTAssertEqual(clock.offset, 4)
    }

    func testBeatCounterUsesTheSongWhenLockedAndTheClockOtherwise() {
        var locked = MixFrame.BeatCounter(fadeStart: 100, period: 0.5, beats: 16, locked: true, loopClock: nil)
        let half = locked.progress(positions: (outgoing: 104, incoming: 4), wallSeconds: 1)
        XCTAssertEqual(half.t, 0.5, accuracy: 1e-9)
        XCTAssertEqual(half.outPosition, 104)
        // The outgoing song has ended: count by the clock.
        XCTAssertEqual(locked.progress(positions: nil, wallSeconds: 2).t, 0.25, accuracy: 1e-9)

        var timed = MixFrame.BeatCounter(fadeStart: 100, period: 0.5, beats: 16, locked: false, loopClock: nil)
        let byClock = timed.progress(positions: (outgoing: 104, incoming: 4), wallSeconds: 2)
        XCTAssertEqual(byClock.t, 0.25, accuracy: 1e-9)
        XCTAssertNil(byClock.outPosition)
        XCTAssertEqual(timed.progress(positions: nil, wallSeconds: 60).t, 1)
    }

    func testBeatCounterAddsLoopJumpsToThePosition() {
        var counter = MixFrame.BeatCounter(
            fadeStart: 100, period: 0.5, beats: 16, locked: true, loopClock: MixFrame.LoopClock(length: 2)
        )
        _ = counter.progress(positions: (outgoing: 101.9, incoming: 1), wallSeconds: 0)
        let afterJump = counter.progress(positions: (outgoing: 100.1, incoming: 2), wallSeconds: 0)
        XCTAssertEqual(afterJump.outPosition ?? 0, 102.1, accuracy: 1e-9)
    }
}
