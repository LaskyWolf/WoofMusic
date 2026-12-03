import XCTest
@testable import TropLogic

/// `lead` s of silence, clicks at `bpm` for `length` s, then `tail` s of
/// silence. Every 4th click, starting with the first, is twice as loud.
private func clickTrack(bpm: Double, lead: Double, length: Double, tail: Double) -> [Float] {
    var samples = [Float](repeating: 0, count: Int((lead + length + tail) * Double(TrackAnalyzer.sampleRate)))
    var beat = lead
    var seed: UInt32 = 1
    var count = 0
    while beat < lead + length - 0.1 {
        let accent: Float = count % 4 == 0 ? 1 : 0.5
        count += 1
        let start = Int(beat * Double(TrackAnalyzer.sampleRate))
        for i in 0..<Int(0.05 * Double(TrackAnalyzer.sampleRate)) {
            seed = seed &* 1_103_515_245 &+ 12_345
            let noise = Float(Int32(bitPattern: seed >> 1) % 1000) / 1000
            samples[start + i] = accent * noise * exp(-Float(i) / 150)
        }
        beat += 60 / bpm
    }
    // A quiet pad under the clicks, like the rest of a real mix.
    for i in Int(lead * Double(TrackAnalyzer.sampleRate))..<Int((lead + length) * Double(TrackAnalyzer.sampleRate)) {
        samples[i] += 0.05 * sin(Float(i) * 0.3)
    }
    return samples
}

/// Tempo, beats, downbeats, silence, keys, phrases and vocals on synthetic tracks with known answers.
final class TrackAnalyzerTests: XCTestCase {
    func testTempoBeatsAndSilence() {
        let sr = TrackAnalyzer.sampleRate

        for bpm in [120.0, 128.0, 96.0] {
            guard let result = TrackAnalyzer.analyze(clickTrack(bpm: bpm, lead: 2, length: 20, tail: 3)) else {
                fatalError("\(bpm) BPM: no result")
            }
            precondition(abs(result.soundStart - 2) < 0.1, "\(bpm): soundStart \(result.soundStart)")
            precondition(abs(result.soundEnd - 22) < 0.2, "\(bpm): soundEnd \(result.soundEnd)")
            guard let found = result.bpm else { fatalError("\(bpm): no tempo") }
            precondition(abs(found - bpm) < 2, "\(bpm): found \(found)")
            let period = 60 / bpm
            let offset = (result.firstBeat - 2).truncatingRemainder(dividingBy: period)
            let phaseError = min(abs(offset), abs(period - abs(offset)))
            precondition(phaseError < 0.05, "\(bpm): beat phase off by \(phaseError)")
            let bar = 4 * period
            let barOffset = (result.downbeat - 2).truncatingRemainder(dividingBy: bar)
            let downbeatError = min(abs(barOffset), abs(bar - abs(barOffset)))
            precondition(downbeatError < 0.05, "\(bpm): downbeat off by \(downbeatError)")
        }

        let tone = (0..<(10 * sr)).map { Float(sin(Double($0) * 0.2)) * 0.5 }
        precondition(TrackAnalyzer.analyze(tone)?.bpm == nil, "steady tone has no beat")
        precondition(TrackAnalyzer.analyze([Float](repeating: 0, count: sr)) == nil, "silence has no result")
    }

    func testKeysPhrasesAndVocals() {
        let sr = TrackAnalyzer.sampleRate
        // Keys: Krumhansl-Schmuckler on chroma vectors, the Camelot wheel, and a real chord.
        let cMajorChroma: [Float] = [1, 0, 0.5, 0, 1, 0.5, 0, 1, 0, 0.5, 0, 0.5]
        precondition(TrackAnalyzer.key(from: cMajorChroma) == TrackAnalyzer.Key(pitchClass: 0, isMinor: false), "C major chroma")
        let aMinorChroma: [Float] = [0.8, 0, 0.4, 0, 0.8, 0.4, 0, 0.4, 0, 1, 0, 0.3]
        precondition(TrackAnalyzer.key(from: aMinorChroma) == TrackAnalyzer.Key(pitchClass: 9, isMinor: true), "A minor chroma")
        precondition(TrackAnalyzer.key(from: [Float](repeating: 0, count: 12)) == nil, "Silence has no key")
        let cMajor = TrackAnalyzer.Key(pitchClass: 0, isMinor: false)
        let aMinor = TrackAnalyzer.Key(pitchClass: 9, isMinor: true)
        let gMajor = TrackAnalyzer.Key(pitchClass: 7, isMinor: false)
        let eMinor = TrackAnalyzer.Key(pitchClass: 4, isMinor: true)
        let fSharpMajor = TrackAnalyzer.Key(pitchClass: 6, isMinor: false)
        precondition(cMajor.camelot == "8B" && aMinor.camelot == "8A" && gMajor.camelot == "9B" && eMinor.camelot == "9A", "Camelot positions")
        precondition(TrackAnalyzer.Key(pitchClass: 11, isMinor: false).camelot == "1B", "B major wraps to 1B")
        precondition(cMajor.isCompatible(with: aMinor) && cMajor.isCompatible(with: gMajor) && aMinor.isCompatible(with: eMinor), "Neighbours mix")
        precondition(!cMajor.isCompatible(with: fSharpMajor) && !cMajor.isCompatible(with: eMinor), "Far keys clash")
        let chord = (0..<(2 * sr)).map { i -> Float in
            let t = Double(i) / Double(sr)
            return Float(sin(2 * .pi * 261.63 * t) + sin(2 * .pi * 329.63 * t) + sin(2 * .pi * 392 * t)) / 3
        }
        let chordChroma = TrackAnalyzer.chroma(chord, sampleRate: sr)
        precondition(Set(chordChroma.indices.sorted { chordChroma[$0] > chordChroma[$1] }.prefix(3)) == [0, 4, 7], "C-E-G chroma \(chordChroma)")
        precondition(TrackAnalyzer.key(from: chordChroma) == cMajor, "C major chord")
        // Phrases: boundaries where 4 bars step in energy; the outro falls and stays low.
        let dropCurve = [Float](repeating: 1, count: 24) + [Float](repeating: 0.4, count: 8)
        precondition(TrackAnalyzer.phraseBoundaries(dropCurve) == [24], "Drop at bar 24: \(TrackAnalyzer.phraseBoundaries(dropCurve))")
        precondition(TrackAnalyzer.outroBar(dropCurve) == 24 && TrackAnalyzer.firstRiseBar(dropCurve) == nil, "Outro at 24")
        let riseCurve = [Float](repeating: 0.3, count: 8) + [Float](repeating: 1, count: 16)
        precondition(TrackAnalyzer.firstRiseBar(riseCurve) == 8 && TrackAnalyzer.outroBar(riseCurve) == nil, "Rise at 8")
        precondition(TrackAnalyzer.phraseBoundaries([Float](repeating: 0.8, count: 32)).isEmpty, "Flat song has no phrases")
        let breakdown = [Float](repeating: 1, count: 16) + [Float](repeating: 0.5, count: 8) + [Float](repeating: 1, count: 8)
        precondition(TrackAnalyzer.phraseBoundaries(breakdown) == [16, 24] && TrackAnalyzer.outroBar(breakdown) == nil, "Break isn't an outro")
        // Vocals: a held pad doesn't count, a line that comes and goes does.
        let pad = [Float](repeating: 0.5, count: 80)
        precondition(TrackAnalyzer.vocalPresence(voice: pad, total: pad) == 0, "Steady pad isn't a vocal")
        let line = (0..<80).map { Float($0 % 8 < 4 ? 0.5 : 0.05) }
        precondition(TrackAnalyzer.vocalPresence(voice: line, total: line) >= TrackAnalyzer.vocalThreshold, "Moving line is a vocal")
        precondition(TrackAnalyzer.vocalPresence(voice: line.map { $0 * 0.1 }, total: line) < TrackAnalyzer.vocalThreshold, "Quiet band isn't a vocal")
        precondition(TrackAnalyzer.vocalPresence(voice: [], total: []) == 0, "Empty bar")
        // A 600 Hz voice in 0.25 s syllables, from 10 s to 16 s over the 120 BPM clicks, raises only those bars.
        let clicks = clickTrack(bpm: 120, lead: 2, length: 20, tail: 3)
        var voiced = clicks
        for i in voiced.indices {
            let time = Double(i) / Double(sr)
            guard time >= 10, time < 16 else { continue }
            voiced[i] += Float(0.4 * abs(sin(Double.pi * time / 0.25)) * sin(2 * Double.pi * 600 * time))
        }
        guard let alone = TrackAnalyzer.analyze(clicks), let withVoice = TrackAnalyzer.analyze(voiced) else { fatalError("No voice result") }
        precondition(withVoice.barVocal.allSatisfy(\.isFinite), "Finite vocals: \(withVoice.barVocal)")
        /// The voice can move the bar grid, so bars are matched by their start.
        func vocal(_ result: TrackAnalyzer.Result, at start: Double) -> Float {
            guard let found = result.barVocal.indices.first(where: { abs(result.barTime($0) - start) < 0.1 }) else { fatalError("No bar at \(start)") }
            return result.barVocal[found]
        }
        for start in [10.0, 12, 14] {
            precondition(vocal(withVoice, at: start) - vocal(alone, at: start) > 0.2, "Sung bar at \(start)")
        }
        for start in [4.0, 6, 18] {
            precondition(abs(vocal(withVoice, at: start) - vocal(alone, at: start)) < 0.05, "Unsung bar at \(start)")
        }
    }
}
