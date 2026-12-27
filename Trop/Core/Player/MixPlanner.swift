//
//  MixPlanner.swift
//  Trop
//

import Foundation

/// Decides where a transition between two songs starts and how it runs,
/// from the analysis of the outgoing song's end and the incoming song's
/// start. Pure math, tested by `MixPlannerTests`.
enum MixPlanner {
    struct Mix: Equatable {
        /// Outgoing position where the transition starts, in seconds.
        var fadeStart: Double
        var fadeLength: Double
        /// Incoming position the transition starts from.
        var inStart: Double
        /// Incoming playback speed during the transition (1 = unchanged).
        var speed: Double
        /// Beat-matched mix (AutoMix): its length in beats and the outgoing
        /// beat length in seconds. Nil for a timed crossfade.
        var beats: Int?
        var beatPeriod: Double?
        /// Mix progress (0...1) until which the incoming song is held down
        /// because both songs sing over each other. Nil when neither does.
        var duckUntil: Double?
        /// Whether the two keys mix well; nil when a key is unknown.
        var keysCompatible: Bool?

        var isBeatMatched: Bool { beats != nil }
    }

    /// Largest tempo change a crossfade applies quietly, and the largest an
    /// AutoMix applies (about what a DJ pitch fader allows).
    static let maxTempoNudge = 0.06
    static let maxTempoMatch = 0.08
    static let maxIntroSkip = 10.0
    /// Intro an AutoMix may skip to land the incoming song's first strong
    /// phrase on the end of the mix.
    static let maxPhraseSkip = 30.0
    /// AutoMix lengths to try, longest first. Multiples of 8 so the bass
    /// swap halfway lands on a bar line.
    static let mixBeats = [32, 16, 8]
    /// Bars the mix start may move earlier to begin where nobody sings.
    static let maxVocalShift = 4
    /// Incoming level (linear) while both songs sing.
    static let duckLevel = 0.5

    /// Smart Crossfade: a timed equal-power fade that ends where the outgoing
    /// song goes quiet and starts on one of its beats. Without analysis it
    /// falls back to a plain fade that ends with the song.
    static func smart(
        duration: Double,
        fadeLength: Double,
        tail: TrackAnalyzer.Result?,
        tailStart: Double,
        head: TrackAnalyzer.Result?
    ) -> Mix {
        let outEnd = min(duration, tail.map { tailStart + $0.soundEnd } ?? duration)
        let earliest = duration * 0.5
        var fadeStart = max(earliest, outEnd - fadeLength)
        if let tail, let period = tail.beatPeriod {
            let beat = snap(fadeStart, gridStart: tailStart + tail.firstBeat, step: period, rounding: .down)
            if beat >= earliest { fadeStart = beat }
        }

        var inStart = 0.0
        if let head {
            inStart = head.soundStart
            if let period = head.beatPeriod {
                inStart = snap(head.soundStart, gridStart: head.firstBeat, step: period, rounding: .up)
            }
            if inStart > maxIntroSkip { inStart = 0 }
        }

        var speed = 1.0
        if let outBPM = tail?.bpm, let inBPM = head?.bpm, abs(outBPM / inBPM - 1) <= maxTempoNudge {
            speed = outBPM / inBPM
        }
        inStart = max(0, inStart)
        // Both singing over each other: the incoming song is held down until the outgoing line ends.
        var duckUntil: Double?
        if let tail, let head,
           let end = tail.lastVocalEnd(in: (fadeStart - tailStart)..<(fadeStart - tailStart + fadeLength)),
           head.hasVocals(in: inStart..<(inStart + fadeLength * speed)) {
            duckUntil = min(0.85, (end + tailStart - fadeStart) / fadeLength)
        }
        return Mix(fadeStart: fadeStart, fadeLength: fadeLength, inStart: inStart, speed: speed, duckUntil: duckUntil)
    }

    /// `inBPM`, halved or doubled when that is closer to `outBPM`: a beat tracker often hears a song
    /// at half or double its tempo, and a 70 BPM song mixes into a 140 BPM one beat for every other beat.
    static func matchingBPM(_ outBPM: Double, _ inBPM: Double) -> Double {
        [inBPM, inBPM * 2, inBPM / 2].min { abs(outBPM / $0 - 1) < abs(outBPM / $1 - 1) } ?? inBPM
    }

    /// How far apart the two tempos are (0.08 is 8 %), after halving or doubling. Nil without a steady beat.
    static func tempoGap(_ tail: TrackAnalyzer.Result, _ head: TrackAnalyzer.Result) -> Double? {
        guard let outBPM = tail.bpm, let inBPM = head.bpm else { return nil }
        return abs(outBPM / matchingBPM(outBPM, inBPM) - 1)
    }

    /// Tempo gap no effect hides: both rhythms are heard against each other.
    static let farTempo = 0.2

    /// Why two songs are too hard to mix, so the first plays to its end: their beats can't be matched
    /// and something else clashes too. Nil when they mix. `mix` is the timed fade they would get.
    static func tooHard(_ mix: Mix, tail: TrackAnalyzer.Result, head: TrackAnalyzer.Result) -> String? {
        let gap = tempoGap(tail, head)
        if let gap, gap <= maxTempoMatch { return nil }
        var clashes: [String] = []
        if let gap, gap > farTempo { clashes.append("tempos far apart") }
        if keyCompatibility(tail, head) == false { clashes.append("keys clash") }
        if mix.duckUntil != nil { clashes.append("both sing") }
        return clashes.isEmpty ? nil : clashes.joined(separator: ", ")
    }

    /// AutoMix: a beat-matched transition of 8 to 32 beats that starts on an
    /// outgoing downbeat, brings the incoming song in on its own downbeat at
    /// the outgoing tempo, and ends before the outgoing song goes quiet.
    /// It starts where the outgoing song's outro begins when one is heard,
    /// avoids starting over a sung bar, and lands the incoming song's first
    /// strong phrase on the end of the mix. Clashing keys or vocals on both
    /// sides shorten the mix. Nil when either song has no steady beat or the
    /// tempos are too far apart; the caller then uses `smart`.
    static func autoMix(
        duration: Double,
        tail: TrackAnalyzer.Result?,
        tailStart: Double,
        head: TrackAnalyzer.Result?
    ) -> Mix? {
        guard let tail, let head, let tempo = matchedTempo(tail, head) else { return nil }
        let speed = tempo.outBPM / tempo.inBPM
        let period = 60 / tempo.outBPM
        let bar = period * Double(TrackAnalyzer.beatsPerBar)
        let outEnd = min(duration, tailStart + tail.soundEnd)
        let firstDownbeat = tailStart + tail.downbeat
        let earliest = max(firstDownbeat, duration * 0.5)
        let outro = TrackAnalyzer.outroBar(tail.barEnergy).map { tailStart + tail.barTime($0) }
        let inBar = 60 / tempo.inBPM * Double(TrackAnalyzer.beatsPerBar)

        let keysCompatible = keyCompatibility(tail, head)
        let options = mixOptions(keysCompatible: keysCompatible)

        for beats in options {
            let length = Double(beats) * period
            guard let fitted = fadeStart(
                length: length, outro: outro, earliest: earliest, outEnd: outEnd,
                firstDownbeat: firstDownbeat, bar: bar
            ) else { continue }
            let start = avoidingVocals(fitted, tail: tail, tailStart: tailStart, bar: bar, earliest: earliest)
            let inStart = incomingStart(head: head, inBar: inBar, length: length, speed: speed)

            // Both singing over each other: a shorter mix, or the last resort
            // of holding the incoming song down until the outgoing line ends.
            let clash = vocalClash(
                tail: tail, head: head, tailStart: tailStart, start: start,
                inStart: inStart, length: length, speed: speed
            )
            if clash != nil, beats != options.last { continue }
            // Released over 2 beats, so it is back up before the mix ends.
            let duckUntil = clash.map { min(1 - 2 / Double(beats), ($0 + tailStart - start) / length) }
            return Mix(
                fadeStart: start, fadeLength: length, inStart: inStart, speed: speed, beats: beats,
                beatPeriod: period, duckUntil: duckUntil, keysCompatible: keysCompatible
            )
        }
        return nil
    }

    /// Both tempos, the incoming one halved or doubled to match, when an
    /// AutoMix can bridge them. Nil without a steady beat on either side.
    private static func matchedTempo(
        _ tail: TrackAnalyzer.Result, _ head: TrackAnalyzer.Result
    ) -> (outBPM: Double, inBPM: Double)? {
        guard let outBPM = tail.bpm, let headBPM = head.bpm else { return nil }
        let inBPM = matchingBPM(outBPM, headBPM)
        guard abs(outBPM / inBPM - 1) <= maxTempoMatch else { return nil }
        return (outBPM, inBPM)
    }

    /// Whether the two keys mix well; nil when either key is unknown.
    private static func keyCompatibility(_ tail: TrackAnalyzer.Result, _ head: TrackAnalyzer.Result) -> Bool? {
        guard let outKey = tail.key, let inKey = head.key else { return nil }
        return outKey.isCompatible(with: inKey)
    }

    /// Mix lengths to try. Clashing keys skip the longest, which would
    /// let the clash ring out the longest.
    private static func mixOptions(keysCompatible: Bool?) -> [Int] {
        guard keysCompatible == false else { return mixBeats }
        return Array(mixBeats.dropFirst())
    }

    /// Where a mix of `length` seconds starts: on the outro when it fits,
    /// otherwise on the last downbeat that still ends before the outgoing
    /// song goes quiet. Nil when the mix doesn't fit after `earliest`.
    private static func fadeStart(
        length: Double, outro: Double?, earliest: Double, outEnd: Double,
        firstDownbeat: Double, bar: Double
    ) -> Double? {
        if let outro, outro >= earliest, outro + length <= outEnd { return outro }
        let latestStart = outEnd - length
        guard latestStart >= earliest else { return nil }
        let start = snap(latestStart, gridStart: firstDownbeat, step: bar, rounding: .down)
        guard start >= earliest else { return nil }
        return start
    }

    /// `start`, stepped back up to a few bars to where the outgoing song
    /// doesn't sing. Unchanged when it is already free or no earlier bar is.
    private static func avoidingVocals(
        _ start: Double, tail: TrackAnalyzer.Result, tailStart: Double, bar: Double, earliest: Double
    ) -> Double {
        func sings(_ time: Double) -> Bool {
            tail.hasVocals(in: (time - tailStart)..<(time - tailStart + bar))
        }
        guard sings(start) else { return start }
        for shift in 1...maxVocalShift {
            let candidate = start - Double(shift) * bar
            guard candidate >= earliest else { break }
            if !sings(candidate) { return candidate }
        }
        return start
    }

    /// Incoming position the mix starts from. The incoming song's first
    /// strong phrase lands on the end of the mix, or on its halfway bar when
    /// its intro is too short. Never inside the leading silence.
    private static func incomingStart(
        head: TrackAnalyzer.Result, inBar: Double, length: Double, speed: Double
    ) -> Double {
        let firstBar = snap(head.soundStart, gridStart: head.downbeat, step: inBar, rounding: .up)
        let defaultIn = firstBar > maxIntroSkip ? head.downbeat : firstBar
        guard let rise = TrackAnalyzer.firstRiseBar(head.barEnergy).map({ head.barTime($0) }) else {
            return max(0, defaultIn)
        }
        let aligned = [rise - length * speed, rise - length * speed / 2]
        let fit = aligned.first { $0 >= firstBar - 1e-6 && $0 <= maxPhraseSkip }
        return max(0, fit ?? defaultIn)
    }

    /// End of the outgoing song's last sung line inside the mix, relative to
    /// the outgoing analysis, when the incoming song also sings over it.
    private static func vocalClash(
        tail: TrackAnalyzer.Result, head: TrackAnalyzer.Result, tailStart: Double, start: Double,
        inStart: Double, length: Double, speed: Double
    ) -> Double? {
        guard let outVocals = tail.lastVocalEnd(in: (start - tailStart)..<(start - tailStart + length)),
              head.hasVocals(in: inStart..<(inStart + length * speed)) else { return nil }
        return outVocals
    }

    // MARK: AutoMix styles

    /// How an AutoMix lets the outgoing song go, on top of the bass swap.
    enum Style: String, CaseIterable {
        /// Volume fades only: no effect filters.
        case blend
        /// The outgoing song thins out through a rising high-pass while the
        /// incoming song's low-pass opens.
        case sweep
        /// The outgoing song's last bar feeds an echo on the beat, which
        /// keeps repeating after the song is cut.
        case echo
        /// The outgoing song dissolves into a reverb-like tail.
        case wash
        /// The outgoing song repeats a bar near its end instead of playing on.
        case loop
        /// The three bands change hands one after another, as on a DJ mixer: the incoming highs first,
        /// then its mids, the bass last on the halfway bar while the outgoing song closes down to its bass.
        case swap
        /// The outgoing song builds up (its low end thins, a reverb swells), then drops out and the
        /// incoming song lands at full on the halfway bar.
        case riser
        /// The outgoing song slows to a stop like a switched-off turntable, and the incoming song
        /// starts on the halfway bar.
        case tapeStop = "tape stop"

        /// False for styles that work by volume, looping and speed alone, without mpv's effect filters.
        var needsEffectFilters: Bool { ![.blend, .loop, .tapeStop].contains(self) }
    }

    /// Echo repeats, and how far off the outgoing beat the echo built for
    /// the song may be.
    static let echoRepeats = 4
    static let maxEchoDrift = 0.02
    /// Tempo change above which stretched beats smear and a wash hides them.
    static let washTempoChange = 0.04
    /// Seconds the reverb rings after the outgoing song is cut.
    static let washTail: Double = 1

    /// What the music does around the mix, read from the bar energies.
    struct Cues: Equatable {
        /// The outgoing song gets quieter through the mix.
        var outFalling = false
        /// The outgoing song stays near its loudest through the mix.
        var outHigh = false
        /// The incoming song gets louder from where it comes in to the mix end.
        var inRising = false
        /// The outgoing song's outro lasts 8 bars or more.
        var longOutro = false
    }

    /// The cues for `mix` between `tail` and `head`.
    static func cues(for mix: Mix, tail: TrackAnalyzer.Result, tailStart: Double, head: TrackAnalyzer.Result) -> Cues {
        guard let bar = tail.barLength, let inBar = head.barLength, bar > 0, inBar > 0 else { return Cues() }
        func mean(_ energy: [Float], _ from: Int, _ count: Int) -> Float? {
            let range = max(0, from)..<min(energy.count, max(0, from) + count)
            return range.isEmpty ? nil : energy[range].reduce(0, +) / Float(range.count)
        }
        var cues = Cues()
        let bars = max(1, Int((mix.fadeLength / bar).rounded()))
        let startBar = Int(((mix.fadeStart - tailStart - tail.downbeat) / bar).rounded())
        if let before = mean(tail.barEnergy, startBar - 4, 4), let during = mean(tail.barEnergy, startBar, bars) {
            cues.outFalling = during < before * 0.7
            cues.outHigh = during >= 0.75
        }
        let inBars = max(1, Int((mix.fadeLength * mix.speed / inBar).rounded()))
        let inBar0 = Int(((mix.inStart - head.downbeat) / inBar).rounded())
        if let entry = mean(head.barEnergy, inBar0, 4), let after = mean(head.barEnergy, inBar0 + inBars, 4) {
            cues.inRising = after > entry * 1.3
        }
        if let outro = TrackAnalyzer.outroBar(tail.barEnergy) {
            cues.longOutro = tail.soundEnd - tail.barTime(outro) >= 8 * bar
        }
        return cues
    }

    /// The style of a mix; `.blend` when it isn't beat-matched. `echoPeriod`
    /// is the beat the outgoing song's echo was built for, `room` the
    /// seconds the outgoing song plays on after the mix (a tail needs them).
    /// The music picks: a falling outgoing song gets an echo or a wash, a
    /// loud one meeting a rising one a sweep, a long outro over a steady
    /// beat a loop, clashing keys the tails that hide them. `variety`
    /// rotates between the styles left, skipping the ones in `recent`
    /// (newest first) while others fit.
    static func style(for mix: Mix, echoPeriod: Double?, room: Double, cues: Cues, variety: Int, recent: [Style] = []) -> Style {
        guard let period = mix.beatPeriod else { return .blend }
        let pick = abs(variety)
        // A big tempo change is heard on overlapping songs: these hide it.
        if abs(mix.speed - 1) > washTempoChange {
            return rotate(room >= washTail ? [.wash, .tapeStop] : [.tapeStop], skipping: recent, pick: pick)
        }
        let fits = fittingStyles(for: mix, echoPeriod: echoPeriod, period: period, room: room)
        let styles = preferredStyles(for: mix, cues: cues).filter(fits.contains)
        // Every other mix follows the music, unless it asks only for styles just heard;
        // the rest rotate through every style that fits, so none goes unheard.
        let followsMusic = pick.isMultiple(of: 2) && styles.contains { !recent.contains($0) }
        return rotate(followsMusic ? styles : fits, skipping: recent, pick: pick / 2)
    }

    /// Every style the mix leaves room for: a loop needs 4 bars, an echo a beat close to the one it
    /// was built for and room for its tail, a wash or riser room for the reverb.
    private static func fittingStyles(for mix: Mix, echoPeriod: Double?, period: Double, room: Double) -> [Style] {
        var fits: [Style] = [.sweep, .swap, .tapeStop]
        if loopBar(for: mix) != nil { fits.append(.loop) }
        if let echoPeriod, abs(echoPeriod / period - 1) <= maxEchoDrift, room >= echoTail(period: period) {
            fits.append(.echo)
        }
        if room >= washTail { fits += [.wash, .riser] }
        return fits
    }

    /// The styles the music asks for: clashing keys the tails that hide them, a falling outgoing song
    /// an echo or a wash, a loud one meeting a rising one a sweep or a riser, a long outro a loop.
    private static func preferredStyles(for mix: Mix, cues: Cues) -> [Style] {
        if mix.keysCompatible == false { return [.wash, .echo, .tapeStop] }
        if cues.outFalling { return [.echo, .wash] }
        if cues.outHigh, cues.inRising { return [.sweep, .riser] }
        if cues.longOutro { return [.loop] }
        return []
    }

    /// The style of an AutoMix that couldn't match the beats: one that hides two tempos or rides over
    /// them. `echo` when the outgoing song's echo was built for its beat. Skips `recent` as `style`.
    static func timedStyle(echo: Bool, variety: Int, recent: [Style] = []) -> Style {
        let fits: [Style] = [.sweep, .swap, .tapeStop, .wash, .riser] + (echo ? [.echo] : [])
        return rotate(fits, skipping: recent, pick: abs(variety))
    }

    /// `options[pick]`, rotating, among the options not in `recent` (newest
    /// first). When every option was heard, only the newest ones are skipped.
    static func rotate(_ options: [Style], skipping recent: [Style], pick: Int) -> Style {
        for newest in stride(from: recent.count, through: 0, by: -1) {
            let fresh = options.filter { !recent.prefix(newest).contains($0) }
            if !fresh.isEmpty { return fresh[pick % fresh.count] }
        }
        return .blend
    }

    /// Seconds the echo rings after the outgoing song is cut.
    static func echoTail(period: Double) -> Double {
        Double(echoRepeats) * period
    }

    /// The bar the loop style repeats (outgoing seconds) and how many extra
    /// times. The repeats replace the mix's last bars, so the mix keeps its
    /// length. Nil for mixes shorter than 4 bars.
    static func loopBar(for mix: Mix) -> (bar: Range<Double>, repeats: Int)? {
        guard let beats = mix.beats, let period = mix.beatPeriod, beats >= 4 * TrackAnalyzer.beatsPerBar else { return nil }
        let repeats = beats >= 8 * TrackAnalyzer.beatsPerBar ? 2 : 1
        let bar = period * Double(TrackAnalyzer.beatsPerBar)
        let start = mix.fadeStart + mix.fadeLength - bar * Double(repeats + 1)
        return (start..<(start + bar), repeats)
    }

    /// `from` at 0 to `to` at 1, evenly in pitch, the way a filter knob sweeps.
    static func sweep(from: Double, to: Double, progress: Double) -> Double {
        from * pow(to / from, min(1, max(0, progress)))
    }

    /// The grid point (`gridStart + k * step`) nearest `time` in the given
    /// direction.
    static func snap(_ time: Double, gridStart: Double, step: Double, rounding: FloatingPointRoundingRule) -> Double {
        gridStart + ((time - gridStart) / step).rounded(rounding) * step
    }
}
