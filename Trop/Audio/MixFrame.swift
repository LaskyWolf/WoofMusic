//
//  MixFrame.swift
//  Trop
//

import Foundation

/// One moment of a transition: deck volumes and effect values at mix progress `t` (0...1).
/// Pure, so the shape of every AutoMix style can be checked without audio.
/// Nil values are left as they are.
struct MixFrame: Equatable {
    /// A filter's cutoff in Hz and its mix (0 off ... 1 on).
    struct Filter: Equatable {
        var cutoff: Double?
        var mix: Double?
    }

    /// Deck volumes, 0...1.
    var outgoing: Double?
    var incoming: Double?
    var outHighPass = Filter()
    var outLowPass = Filter()
    var inHighPass = Filter()
    var inLowPass = Filter()
    /// The outgoing song's dry path and its echo and reverb sends.
    var dry: Double?
    var echoSend: Double?
    var verbSend: Double?
    /// The outgoing speed as a share of its speed before the mix (tape stop).
    var outSpeed: Double?

    /// Filter sweep range: the incoming low-pass opens over the first half,
    /// the outgoing high-pass rises over the second.
    static let lowPassSweep: (from: Double, to: Double) = (300, 16_000)
    static let highPassSweep: (from: Double, to: Double) = (20, 1_500)
    /// EQ swap: where the incoming high-pass starts (only the highs heard) and
    /// where the outgoing low-pass ends (only the bass left), at full strength.
    static let swapHighs = 3_000.0
    static let swapBass = 250.0
    /// How far the riser's high-pass climbs, at full strength.
    static let riserHighPass = 2_000.0
    /// Tape stop: beats it takes to stop, and the speed it fades out at.
    static let tapeStopBeats = 4.0
    static let tapeStopSpeed = 0.15

    /// Filter values set before the incoming deck is heard: it's still at volume 0.
    /// `strength` is the Transition Effects setting (0...1).
    static func start(_ style: MixPlanner.Style, strength: Double) -> MixFrame {
        var frame = MixFrame()
        switch style {
        case .sweep:
            frame.inLowPass = Filter(cutoff: lowPassStart(strength), mix: 1)
            // Off (m=0) while it moves from its 1 kHz rest to the sweep start.
            frame.outHighPass.cutoff = highPassSweep.from
        case .swap:
            // Only the incoming highs at first; the outgoing low-pass waits open.
            frame.inHighPass = Filter(cutoff: swapHighsStart(strength), mix: 1)
            frame.outLowPass.cutoff = lowPassSweep.to
        case .riser:
            frame.outHighPass.cutoff = highPassSweep.from
        case .blend, .echo, .wash, .loop, .tapeStop:
            break
        }
        return frame
    }

    /// The mix at progress `t` of a `beats`-long mix. `duck` scales the incoming song while
    /// the outgoing one still sings. The outgoing song fades out over the second half: by its
    /// deck volume, or for echo and wash by its dry path only, so their tail outlives it.
    /// Gains and filter mixes change in 50 ms steps: a big step is an audible click,
    /// so every send and filter switch ramps over many steps.
    static func at(_ style: MixPlanner.Style, t: Double, beats: Int, duck: Double, strength: Double) -> MixFrame {
        let outGain = t < 0.5 ? 1 : cos((t - 0.5) * .pi)
        let inGain = (t < 0.5 ? sin(t * .pi) : 1) * duck
        var frame = MixFrame(outgoing: outGain, incoming: inGain)
        switch style {
        case .echo:
            frame.outgoing = 1
            frame.dry = outGain
            // The last bar feeds the echo, rising to its middle and back to 0 at its end.
            let barBeats = Double(TrackAnalyzer.beatsPerBar)
            let intoBar = (t - 1) * Double(beats) + barBeats
            frame.echoSend = max(0, min(intoBar, barBeats - intoBar)) / (barBeats / 2) * strength
        case .wash:
            frame.outgoing = 1
            frame.dry = outGain
            // Back to 0 over the last 2 beats, so the reverb keeps a tail, not a cut.
            let fadeOut = (1 - t) * Double(beats) / 2
            frame.verbSend = max(0, min(1, (t - 0.5) * 2, fadeOut)) * strength
        case .sweep:
            sweep(&frame, t: t, strength: strength)
        case .swap:
            swap(&frame, t: t, strength: strength)
        case .riser:
            riser(&frame, t: t, beats: beats, duck: duck, strength: strength)
        case .tapeStop:
            tapeStop(&frame, t: t, beats: beats, duck: duck)
        case .blend, .loop:
            break
        }
        return frame
    }

    /// Sweep: the incoming low-pass opens over the first half, the outgoing high-pass rises
    /// over the second. A filter at the edge of hearing still shifts the bass phase, so
    /// switching it on or off at once clicks: its mix fades instead.
    private static func sweep(_ frame: inout MixFrame, t: Double, strength: Double) {
        if t < 0.5 {
            frame.inLowPass.cutoff = MixPlanner.sweep(from: lowPassStart(strength), to: lowPassSweep.to, progress: t * 2)
            frame.outHighPass.mix = t * 2
        } else {
            let end = MixPlanner.sweep(from: highPassSweep.from, to: highPassSweep.to, progress: strength)
            frame.inLowPass.mix = 1 - (t - 0.5) * 2
            frame.outHighPass = Filter(cutoff: MixPlanner.sweep(from: highPassSweep.from, to: end, progress: (t - 0.5) * 2), mix: 1)
        }
    }

    /// Swap: highs, then mids. The incoming high-pass opens downward over the first half.
    /// The bass swaps on the halfway bar; then the outgoing low-pass closes down to its bass.
    private static func swap(_ frame: inout MixFrame, t: Double, strength: Double) {
        if t < 0.5 {
            frame.inHighPass = Filter(cutoff: MixPlanner.sweep(from: swapHighsStart(strength), to: highPassSweep.from, progress: t * 2), mix: 1)
        } else {
            let bass = MixPlanner.sweep(from: lowPassSweep.to, to: swapBass, progress: strength)
            frame.inHighPass.mix = 1 - (t - 0.5) * 2
            frame.outLowPass = Filter(
                cutoff: MixPlanner.sweep(from: lowPassSweep.to, to: bass, progress: (t - 0.5) * 2),
                mix: min(1, (t - 0.5) * 8)
            )
        }
    }

    /// Riser: the build. The outgoing low end thins and a reverb swells. On the halfway bar its dry
    /// sound drops out over a beat, the reverb rings on, and the incoming song lands at full.
    private static func riser(_ frame: inout MixFrame, t: Double, beats: Int, duck: Double, strength: Double) {
        let build = min(1, t * 2)
        let dropped = min(1, max(0, (t - 0.5) * Double(beats)))
        let top = MixPlanner.sweep(from: highPassSweep.from, to: riserHighPass, progress: strength)
        frame.outgoing = 1
        frame.incoming = dropped * duck
        frame.outHighPass = Filter(cutoff: MixPlanner.sweep(from: highPassSweep.from, to: top, progress: build), mix: min(1, t * 8))
        frame.dry = 1 - dropped
        frame.verbSend = build * build * 0.8 * strength * (1 - dropped)
    }

    /// Tape stop: the last beats before halfway slow the outgoing song down to a stop, its pitch
    /// falling with it; the incoming song starts on the halfway bar, faded in over a beat.
    private static func tapeStop(_ frame: inout MixFrame, t: Double, beats: Int, duck: Double) {
        let stop = min(0.5, tapeStopBeats / Double(beats))
        let slowed = min(1, max(0, (t - (0.5 - stop)) / stop))
        let dropped = min(1, max(0, (t - 0.5) * Double(beats)))
        frame.outgoing = (1 - slowed).squareRoot()
        frame.incoming = dropped * duck
        frame.outSpeed = 1 - (1 - tapeStopSpeed) * slowed
    }

    /// Where the incoming low-pass starts: at full strength 300 Hz, at zero strength already open.
    private static func lowPassStart(_ strength: Double) -> Double {
        MixPlanner.sweep(from: lowPassSweep.to, to: lowPassSweep.from, progress: strength)
    }

    /// Where the incoming high-pass starts for a swap.
    private static func swapHighsStart(_ strength: Double) -> Double {
        MixPlanner.sweep(from: highPassSweep.from, to: swapHighs, progress: strength)
    }

    /// Incoming level factor at progress `t`: held at `duckLevel` while the outgoing song
    /// still sings over it, then released over 2 beats. 1 when nothing is ducked.
    static func duck(_ mix: MixPlanner.Mix, t: Double) -> Double {
        guard let until = mix.duckUntil, let beats = mix.beats else { return 1 }
        let release = min(1, max(0, (t - until) * Double(beats) / 2))
        return MixPlanner.duckLevel + (1 - MixPlanner.duckLevel) * release
    }

    /// How long a style's tail rings after the mix, nil when it has none.
    static func tailSeconds(_ style: MixPlanner.Style, period: Double) -> Double? {
        switch style {
        case .echo: MixPlanner.echoTail(period: period)
        case .wash, .riser: MixPlanner.washTail
        case .blend, .sweep, .loop, .swap, .tapeStop: nil
        }
    }

    /// AutoMix beat lock: how fast a timing error is corrected (per second), and the largest speed correction.
    static let lockGain = 0.5
    static let maxLockCorrection = 0.02

    /// The incoming speed that keeps its beats on the outgoing beats: where the incoming song
    /// should be at `outgoing`, and a small speed change to get there.
    static func lockedSpeed(_ mix: MixPlanner.Mix, outgoing: Double, incoming: Double) -> Double {
        let expected = mix.inStart + (outgoing - mix.fadeStart) * mix.speed
        let error = (incoming - expected) / mix.speed
        let correction = max(-maxLockCorrection, min(maxLockCorrection, -lockGain * error))
        return mix.speed * (1 + correction)
    }

    /// Seconds a looping bar has jumped the outgoing song back, added to its position so the mix keeps counting forward.
    struct LoopClock {
        let length: Double
        private(set) var offset = 0.0
        private var last: Double?

        init(length: Double) { self.length = length }

        /// A position more than half a bar behind the last one is a jump back to the bar's start.
        mutating func track(_ position: Double) {
            if let last, position < last - length / 2 { offset += length }
            last = position
        }
    }

    /// How far a beat mix has got (0...1): counted on the outgoing song's position when the
    /// beats are locked, by the wall clock otherwise or once the outgoing song has ended.
    struct BeatCounter {
        let fadeStart: Double
        let period: Double
        let beats: Int
        let locked: Bool
        var loopClock: LoopClock?

        /// The mix progress, and the outgoing position it was counted on (nil when counted by the clock).
        mutating func progress(
            positions: (outgoing: Double, incoming: Double)?,
            wallSeconds: Double
        ) -> (t: Double, outPosition: Double?) {
            if let position = positions?.outgoing { loopClock?.track(position) }
            let outPosition = locked ? positions.map { $0.outgoing + (loopClock?.offset ?? 0) } : nil
            let elapsedBeats = outPosition.map { ($0 - fadeStart) / period } ?? wallSeconds / period
            return (min(1, max(0, elapsedBeats / Double(beats))), outPosition)
        }
    }
}
