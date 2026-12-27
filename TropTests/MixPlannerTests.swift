import XCTest
@testable import TropLogic

/// AutoMix and crossfade plans, styles, loops and sweeps on synthetic analysis results.
final class MixPlannerTests: XCTestCase {
    // MARK: - Styles, loops and sweeps
    // `mix` is the 32-beat AutoMix from `tail` into `head`, with a 3% tempo change.

    private var mix: MixPlanner.Mix { autoMix(tail, head, "AutoMix: no mix for compatible songs") }

    func testStylesRotate() {
        let mix = mix
        let flat = MixPlanner.Cues()
        let plain = MixPlanner.smart(duration: 200, fadeLength: 8, tail: nil, tailStart: 140, head: nil)
        precondition(MixPlanner.style(for: plain, echoPeriod: nil, room: 10, cues: flat, variety: 0) == .blend, "Style for a timed fade")
        let styles = Set((0..<40).map { MixPlanner.style(for: mix, echoPeriod: period, room: 10, cues: flat, variety: $0) })
        precondition(styles == [.sweep, .swap, .tapeStop, .loop, .echo, .wash, .riser], "Styles rotated: \(styles)")
        let noEcho = Set((0..<40).map { MixPlanner.style(for: mix, echoPeriod: period * 1.05, room: 10, cues: flat, variety: $0) })
        precondition(!noEcho.contains(.echo), "Echo built for another tempo")
        let noRoom = Set((0..<40).map { MixPlanner.style(for: mix, echoPeriod: period, room: 0.5, cues: flat, variety: $0) })
        precondition(noRoom == [.sweep, .swap, .tapeStop, .loop], "Tails without room after the mix: \(noRoom)")
        var stretched = mix
        stretched.speed = 1.06
        precondition(MixPlanner.style(for: stretched, echoPeriod: nil, room: 10, cues: flat, variety: 0) == .wash, "Big tempo change without a wash")
    }

    /// Even mixes: a falling outgoing song, a loud one meeting a rising one, a long outro, clashing keys.
    func testStyleFromTheMusic() {
        let mix = mix
        var falling = MixPlanner.Cues()
        falling.outFalling = true
        precondition(MixPlanner.style(for: mix, echoPeriod: period, room: 10, cues: falling, variety: 0) == .echo, "Falling energy: echo first")
        precondition(MixPlanner.style(for: mix, echoPeriod: period, room: 10, cues: falling, variety: 2) == .wash, "Falling energy: wash second")
        precondition(MixPlanner.style(for: mix, echoPeriod: nil, room: 0.5, cues: falling, variety: 0) == .sweep, "Falling energy without tails")
        var peak = MixPlanner.Cues()
        peak.outHigh = true
        peak.inRising = true
        precondition(MixPlanner.style(for: mix, echoPeriod: period, room: 10, cues: peak, variety: 0) == .sweep, "High into rising: sweep")
        var outro = MixPlanner.Cues()
        outro.longOutro = true
        precondition(MixPlanner.style(for: mix, echoPeriod: period, room: 10, cues: outro, variety: 0) == .loop, "Long outro: loop")
        var clash = mix
        clash.keysCompatible = false
        precondition(MixPlanner.style(for: clash, echoPeriod: period, room: 10, cues: peak, variety: 0) == .wash, "Key clash: wash hides it")
    }

    func testHalfOrDoubleTempoStillMatches() {
        precondition(MixPlanner.matchingBPM(140, 70) == 140, "Half tempo")
        precondition(MixPlanner.matchingBPM(70, 138) == 69, "Double tempo")
        precondition(MixPlanner.matchingBPM(128, 124) == 124, "Same tempo")
    }

    /// A timed AutoMix has no common beat. It rotates through every effect, and has echo only when it fits.
    func testTimedStyles() {
        let timed = Set((0..<12).map { MixPlanner.timedStyle(echo: true, variety: $0) })
        precondition(timed == [.sweep, .swap, .tapeStop, .wash, .riser, .echo], "Timed styles: \(timed)")
        precondition(!(0..<12).contains { MixPlanner.timedStyle(echo: false, variety: $0) == .echo }, "Timed echo without its beat")
    }

    /// A style sits out the next 3 AutoMixes, beat-matched and timed.
    func testStyleSitsOutThreeMixes() {
        let mix = mix
        var outro = MixPlanner.Cues()
        outro.longOutro = true
        var beatMatchedRun: [MixPlanner.Style] = []
        var timedRun: [MixPlanner.Style] = []
        for variety in 1...30 {
            beatMatchedRun.append(MixPlanner.style(for: mix, echoPeriod: period, room: 10, cues: outro, variety: variety,
                                                   recent: Array(beatMatchedRun.suffix(3).reversed())))
            timedRun.append(MixPlanner.timedStyle(echo: true, variety: variety, recent: Array(timedRun.suffix(3).reversed())))
        }
        for run in [beatMatchedRun, timedRun] {
            for index in 0..<(run.count - 3) {
                precondition(!run[(index + 1)...(index + 3)].contains(run[index]), "Style back within 3 mixes: \(run)")
            }
        }
    }

    func testLoopBar() {
        let mix = mix
        var short = mix
        short.beats = 8
        short.fadeLength = 8 * period
        precondition(MixPlanner.loopBar(for: short) == nil, "Loop in a 2-bar mix")
        guard let loop = MixPlanner.loopBar(for: mix) else { fatalError("No loop bar in a 32-beat mix") }
        precondition(loop.repeats == 2, "Loop repeats \(loop.repeats)")
        let mixEnd = mix.fadeStart + mix.fadeLength
        precondition(abs(loop.bar.upperBound + 2 * 4 * period - mixEnd) < 1e-9, "Loop repeats don't end with the mix")
        precondition(abs(loop.bar.upperBound - loop.bar.lowerBound - 4 * period) < 1e-9, "Loop isn't one bar")
    }

    func testSweepIsEvenInPitch() {
        precondition(MixPlanner.sweep(from: 300, to: 16_000, progress: 0) == 300, "Sweep start")
        precondition(abs(MixPlanner.sweep(from: 300, to: 16_000, progress: 1) - 16_000) < 1e-6, "Sweep end")
        precondition(abs(MixPlanner.sweep(from: 100, to: 10_000, progress: 0.5) - 1_000) < 1e-6, "Sweep isn't even in pitch")
        precondition(MixPlanner.sweep(from: 100, to: 10_000, progress: 2) == MixPlanner.sweep(from: 100, to: 10_000, progress: 1), "Sweep overshoots")
    }

    // MARK: - Phrases, vocals and keys
    // A 200 s song at 128 BPM whose last 60 s are analysed, going quiet at 196 s;
    // the next song at 124 BPM starts after 1.5 s of silence.

    private let period = 60.0 / 128
    private var tail: TrackAnalyzer.Result {
        TrackAnalyzer.Result(soundStart: 0, soundEnd: 56, bpm: 128, firstBeat: 0.2, downbeat: 0.2 + period)
    }
    private let head = TrackAnalyzer.Result(soundStart: 1.5, soundEnd: 45, bpm: 124, firstBeat: 0.1, downbeat: 0.1)

    /// The outgoing song: 16 loud bars, then a 12-bar outro.
    private var phrased: TrackAnalyzer.Result {
        var result = tail
        result.barEnergy = [Float](repeating: 1, count: 16) + [Float](repeating: 0.5, count: 12)
        return result
    }

    /// The incoming song: 8 quiet bars, then a rise.
    private var rising: TrackAnalyzer.Result {
        var result = head
        result.barEnergy = [Float](repeating: 0.3, count: 8) + [Float](repeating: 1, count: 12)
        return result
    }

    private var outroTime: Double { 140 + tail.barTime(16) }

    /// The AutoMix from `tail` into `head`; stops the tests when there is none.
    private func autoMix(_ tail: TrackAnalyzer.Result, _ head: TrackAnalyzer.Result, _ name: String) -> MixPlanner.Mix {
        guard let mix = MixPlanner.autoMix(duration: 200, tail: tail, tailStart: 140, head: head) else { fatalError(name) }
        return mix
    }

    func testPlainSongsMixOnTheBeat() {
        let mix = autoMix(tail, head, "AutoMix: no mix for compatible songs")
        precondition(mix.beats == 32, "AutoMix: \(String(describing: mix.beats)) beats")
        precondition(mix.fadeStart + mix.fadeLength <= 196 + 1e-9, "AutoMix ends after the song goes quiet")
        let barsFromDownbeat = (mix.fadeStart - (140 + tail.downbeat)) / (4 * period)
        precondition(abs(barsFromDownbeat - barsFromDownbeat.rounded()) < 1e-9, "AutoMix starts off a downbeat")
        precondition(196 - (mix.fadeStart + mix.fadeLength) < 4 * period, "AutoMix starts more than a bar early")
        let inBar = 4 * 60.0 / 124
        precondition(abs(mix.inStart - (0.1 + inBar)) < 1e-9, "AutoMix: incoming starts at \(mix.inStart)")
        precondition(abs(mix.speed - 128.0 / 124) < 1e-9, "AutoMix: speed \(mix.speed)")
    }

    func testFarOrBeatlessSongsGetAFade() {
        var far = head
        far.bpm = 100
        precondition(MixPlanner.autoMix(duration: 200, tail: tail, tailStart: 140, head: far) == nil, "AutoMix across 28% tempo gap")
        var beatless = head
        beatless.bpm = nil
        precondition(MixPlanner.autoMix(duration: 200, tail: tail, tailStart: 140, head: beatless) == nil, "AutoMix without a beat")
        let fade = MixPlanner.smart(duration: 200, fadeLength: 8, tail: tail, tailStart: 140, head: far)
        precondition(fade.fadeStart + 8 <= 196, "Smart fade at \(fade.fadeStart)")
        precondition(fade.fadeStart > 196 - 8 - period, "Smart fade at \(fade.fadeStart)")
        precondition(fade.speed == 1, "Smart fade nudged a 28% tempo gap")
        let plain = MixPlanner.smart(duration: 200, fadeLength: 8, tail: nil, tailStart: 140, head: nil)
        precondition(plain == MixPlanner.Mix(fadeStart: 192, fadeLength: 8, inStart: 0, speed: 1), "Plain fade \(plain)")
    }

    /// The mix starts at the outro. Landing the rise on the mix end would start
    /// inside the 1.5 s of silence, so it lands on the halfway bar.
    func testPhraseMixStartsAtTheOutro() {
        let phraseMix = autoMix(phrased, rising, "No phrase mix")
        precondition(phraseMix.beats == 32, "Mix starts at the outro: \(phraseMix)")
        precondition(abs(phraseMix.fadeStart - outroTime) < 1e-9, "Mix starts at the outro: \(phraseMix)")
        let riseTime = head.barTime(8)
        precondition(abs(phraseMix.inStart - (riseTime - phraseMix.fadeLength * phraseMix.speed / 2)) < 1e-9, "Rise lands halfway: \(phraseMix.inStart)")
    }

    func testRiseLandsOnTheMixEndWithoutSilence() {
        var noSilence = rising
        noSilence.soundStart = 0
        let fullMix = autoMix(phrased, noSilence, "No full mix")
        let riseTime = head.barTime(8)
        precondition(abs(fullMix.inStart - (riseTime - fullMix.fadeLength * fullMix.speed)) < 1e-9, "Rise lands on the mix end: \(fullMix.inStart)")
    }

    func testPhraseMixCues() {
        let phraseMix = autoMix(phrased, rising, "No phrase mix")
        precondition(phraseMix.duckUntil == nil, "No vocals or keys known")
        precondition(phraseMix.keysCompatible == nil, "No vocals or keys known")
        let phraseCues = MixPlanner.cues(for: phraseMix, tail: phrased, tailStart: 140, head: rising)
        precondition(phraseCues == MixPlanner.Cues(outFalling: true, outHigh: false, inRising: true, longOutro: true), "Cues \(phraseCues)")
    }

    /// The start steps back off a sung bar.
    func testMixStartsOffASungBar() {
        var sung = phrased
        sung.barVocal = [Float](repeating: 0, count: 28)
        sung.barVocal[16] = 1
        let shifted = autoMix(sung, rising, "No shifted mix")
        precondition(abs(shifted.fadeStart - (outroTime - 4 * period)) < 1e-9, "Start moved off the vocal: \(shifted)")
        precondition(shifted.duckUntil == nil, "Start moved off the vocal: \(shifted)")
    }

    /// Singing on both sides shortens the mix and ducks the incoming song.
    func testVocalsOnBothSidesShortenAndDuck() {
        var sung = phrased
        sung.barVocal = [Float](repeating: 1, count: 28)
        var singing = rising
        singing.barVocal = [Float](repeating: 1, count: 20)
        let ducked = autoMix(sung, singing, "No ducked mix")
        precondition(ducked.beats == 8, "Vocals on both sides: \(ducked)")
        precondition(abs((ducked.duckUntil ?? 0) - 0.75) < 1e-9, "Vocals on both sides: \(ducked)")
    }

    /// A key clash drops the longest mix.
    func testKeyClashShortensTheMix() {
        var keyed = phrased
        keyed.key = TrackAnalyzer.Key(pitchClass: 0, isMinor: false)
        var farKey = rising
        farKey.key = TrackAnalyzer.Key(pitchClass: 6, isMinor: false)
        let clashMix = autoMix(keyed, farKey, "No key clash mix")
        precondition(clashMix.beats == 16, "Key clash shortens: \(clashMix)")
        precondition(clashMix.keysCompatible == false, "Key clash shortens: \(clashMix)")
        farKey.key = TrackAnalyzer.Key(pitchClass: 7, isMinor: false)
        precondition(MixPlanner.autoMix(duration: 200, tail: keyed, tailStart: 140, head: farKey)?.keysCompatible == true, "Neighbour keys")
    }

    func testStylesThatNeedEffectFilters() {
        XCTAssertEqual(MixPlanner.Style.allCases.filter { !$0.needsEffectFilters }, [.blend, .loop, .tapeStop])
    }

    // MARK: - Too hard to mix

    private func song(_ bpm: Double?, pitchClass: Int? = 0) -> TrackAnalyzer.Result {
        var song = TrackAnalyzer.Result(soundStart: 0, soundEnd: 40, bpm: bpm, firstBeat: 0, downbeat: 0)
        song.key = pitchClass.map { TrackAnalyzer.Key(pitchClass: $0, isMinor: false) }
        return song
    }

    /// Beats that match are never too hard. Without them, one more clash is needed.
    func testTooHardNeedsASecondClash() {
        let timed = MixPlanner.Mix(fadeStart: 0, fadeLength: 8, inStart: 0, speed: 1)
        var sung = timed
        sung.duckUntil = 0.5
        func hard(_ mix: MixPlanner.Mix, _ bpm: Double?, _ pitchClass: Int?) -> String? {
            MixPlanner.tooHard(mix, tail: song(128), head: song(bpm, pitchClass: pitchClass))
        }
        XCTAssertNil(hard(sung, 124, 6))
        XCTAssertNil(hard(sung, 64, 6), "Half the tempo")
        XCTAssertNil(hard(timed, 112, 0))
        XCTAssertNil(hard(timed, 112, nil), "No key found")
        XCTAssertEqual(hard(timed, 112, 6), "keys clash")
        XCTAssertEqual(hard(sung, 112, 0), "both sing")
        XCTAssertEqual(hard(sung, 100, 6), "tempos far apart, keys clash, both sing")
        XCTAssertNil(hard(timed, nil, 0), "No beat, nothing else against it")
        XCTAssertEqual(hard(timed, nil, 6), "keys clash")
    }

    /// Too-hard pairs in a row: end, end, mix, repeating.
    func testAtMostTwoNormalEndingsInARow() {
        var endings = NormalEndings()
        let ended = (0..<11).map { index -> Bool in
            let ends = endings.allowsAnother
            if ends {
                endings.end("\(index)", before: "\(index + 1)")
                endings.heard(secondsLeft: 0.2)
            } else {
                endings.mixed()
            }
            endings.songChanged(autoMix: true)
            return ends
        }
        XCTAssertEqual(ended, (0..<11).map { $0 % 3 != 2 })
    }

    func testSkippedSongsAndOtherModesDoNotCount() {
        var endings = NormalEndings()
        for _ in 0..<4 {
            endings.heard(secondsLeft: 60)
            endings.songChanged(autoMix: true)
            endings.heard(secondsLeft: 0)
            endings.songChanged(autoMix: false)
        }
        XCTAssertTrue(endings.allowsAnother)
    }

    func testAnotherNextSongIsPlannedAgain() {
        var endings = NormalEndings()
        endings.end("a", before: "b")
        XCTAssertTrue(endings.ends("a", before: "b"))
        XCTAssertFalse(endings.ends("a", before: "c"))
        endings.songChanged(autoMix: true)
        XCTAssertFalse(endings.ends("a", before: "b"))
    }
}
