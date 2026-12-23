//
//  Crossfade+Planning.swift
//  Trop
//

import Foundation
import ffmpegkit

/// Which transition to play between two songs, and why one was skipped.
extension Crossfade {
    func makePlan(from current: String, to next: String, duration: Double, token: UUID) async {
        let resolveStart = Date()
        guard let source = await Self.source(for: next), let outURL = player.activePath else {
            if token == planToken {
                failPlan(for: current, to: next, outcome: "next song could not be resolved",
                         log: "no source for the next song")
            }
            return
        }
        let resolveSeconds = Int(Date().timeIntervalSince(resolveStart).rounded())
        let analysisStart = Date()
        async let tail = Self.analyze(url: outURL, seconds: Self.tailSeconds, fromEnd: true)
        async let head = Self.analyze(url: source.url, seconds: Self.headSeconds, fromEnd: false)
        let (outInfo, inInfo) = await (tail, head)
        guard token == planToken else { return }
        let analysisSeconds = Int(Date().timeIntervalSince(analysisStart).rounded())

        let tailStart = max(0, duration - Self.tailSeconds)
        let wantsAutoMix = songSettings?.autoMix == true
        let now = player.currentTime
        let timing = "resolve \(resolveSeconds)s, analysis \(analysisSeconds)s"
        let (mix, fallback) = pickMix(duration: duration, tailStart: tailStart, tail: outInfo, head: inInfo,
                                      wantsAutoMix: wantsAutoMix, now: now, timing: timing)
        if wantsAutoMix, normalEndings.allowsAnother, let outInfo, let inInfo,
           let clash = MixPlanner.tooHard(mix, tail: outInfo, head: inInfo) {
            endNormally(current, before: next, reason: "\(Self.autoMixBlocker(tail: outInfo, head: inInfo)), \(clash)")
            return
        }
        if mix.fadeStart < now + Self.minLead {
            failPlan(for: current, to: next,
                     outcome: "finished too late (\(timing)), \(Int(duration - now))s left",
                     log: "too late, \(Int(duration - now))s left in the song")
            return
        }
        if let fallback { Log.player.warning("AutoMix fell back to a crossfade: \(fallback)") }
        let style = chooseStyle(for: mix, duration: duration, tailStart: tailStart,
                                tail: outInfo, head: inInfo, wantsAutoMix: wantsAutoMix)
        let summary = Self.summary(of: mix, style: style, tail: outInfo, head: inInfo) +
            ", resolved in \(resolveSeconds)s, analysed in \(analysisSeconds)s"
        Log.player.info("Transition plan: \(summary)")
        record(summary)
        plan = Plan(
            fromId: current, toId: next, url: source.url, loudness: source.loudness,
            mix: mix, style: style, echoDelay: inInfo?.beatPeriod, duration: duration, fallback: fallback
        )
        phase = .planned
    }

    /// AutoMix when it is on and fits, otherwise a smart crossfade, with why AutoMix was given up.
    private func pickMix(
        duration: Double, tailStart: Double, tail: TrackAnalyzer.Result?, head: TrackAnalyzer.Result?,
        wantsAutoMix: Bool, now: Double, timing: String
    ) -> (mix: MixPlanner.Mix, fallback: String?) {
        var autoMix = wantsAutoMix
            ? MixPlanner.autoMix(duration: duration, tail: tail, tailStart: tailStart, head: head)
            : nil
        var fallback = wantsAutoMix && autoMix == nil ? Self.autoMixBlocker(tail: tail, head: head) : nil
        // Analysis took too long (slow stream, first decode): a mix begun
        // past its start would jump to its end. A plain fade may still fit.
        if let late = autoMix, late.fadeStart < now + Self.minLead {
            fallback = "finished too late for the mix (\(timing))"
            autoMix = nil
        }
        let mix = autoMix ?? MixPlanner.smart(
            duration: duration,
            fadeLength: songSettings?.seconds ?? 6,
            tail: tail,
            tailStart: tailStart,
            head: head
        )
        return (mix, fallback)
    }

    /// The next song is too hard to mix: this one plays to its end.
    private func endNormally(_ current: String, before next: String, reason: String) {
        record("Transition to \(next)", outcome: "ended normally, too hard to mix: \(reason)")
        Log.player.info("Transition: the song ends normally (\(reason))")
        normalEndings.end(current, before: next)
        phase = .idle
    }

    /// No transition this time: the song ends normally.
    private func failPlan(for current: String, to next: String, outcome: String, log: String) {
        record("Transition to \(next)", outcome: "failed: \(outcome)")
        Log.player.warning("Transition plan failed: \(log); the song ends normally")
        failedFor = current
        phase = .idle
    }

    /// The AutoMix effect for this mix, remembered so the next mixes rest it.
    /// A plain blend without effect filters, or for a crossfade the user didn't ask to AutoMix.
    private func chooseStyle(
        for mix: MixPlanner.Mix, duration: Double, tailStart: Double,
        tail: TrackAnalyzer.Result?, head: TrackAnalyzer.Result?, wantsAutoMix: Bool
    ) -> MixPlanner.Style {
        guard player.hasEffectFilters, mix.isBeatMatched || wantsAutoMix else { return .blend }
        mixCount += 1
        let style: MixPlanner.Style
        if mix.isBeatMatched {
            let room = duration - mix.fadeStart - mix.fadeLength
            var cues = MixPlanner.Cues()
            if let tail, let head { cues = MixPlanner.cues(for: mix, tail: tail, tailStart: tailStart, head: head) }
            style = MixPlanner.style(
                for: mix, echoPeriod: player.currentEchoDelay, room: room, cues: cues, variety: mixCount, recent: recentStyles
            )
        } else {
            // No common beat: still an AutoMix effect, timed by the clock.
            style = MixPlanner.timedStyle(echo: player.currentEchoDelay != nil, variety: mixCount, recent: recentStyles)
        }
        if style != .blend {
            recentStyles.insert(style, at: 0)
            recentStyles = Array(recentStyles.prefix(Self.styleRest))
        }
        return style
    }

    /// One line for the log and Diagnostics: kind, timing, speed, tempo and keys.
    static func summary(
        of mix: MixPlanner.Mix, style: MixPlanner.Style, tail: TrackAnalyzer.Result?, head: TrackAnalyzer.Result?
    ) -> String {
        let keys = "\(tail?.key?.camelot ?? "?") → \(head?.key?.camelot ?? "?")"
        // A crossfade doesn't check the keys itself; the analysis still knows them.
        let compatible = mix.keysCompatible ?? tail?.key.flatMap { out in head?.key.map { out.isCompatible(with: $0) } }
        let keyMatch = compatible.map { $0 ? "compatible" : "clash" } ?? "unknown"
        func short(_ value: Double, _ digits: Int = 1) -> String { String(format: "%.\(digits)f", value) }
        let kind = mix.isBeatMatched ? "AutoMix \(mix.beats ?? 0) beats, style \(style.rawValue),"
            : style != .blend ? "AutoMix timed, style \(style.rawValue)," : "crossfade"
        return "\(kind) " +
            "at \(short(mix.fadeStart))s for \(short(mix.fadeLength))s, next from \(short(mix.inStart))s, " +
            "speed \(short(mix.speed, 3)), bpm \(short(tail?.bpm ?? 0, 0)) → \(short(head?.bpm ?? 0, 0)), " +
            "key \(keys) (\(keyMatch)), duck until \(mix.duckUntil.map { short($0, 2) } ?? "none")"
    }

    /// Why `MixPlanner.autoMix` found no mix, for the log and Diagnostics.
    static func autoMixBlocker(tail: TrackAnalyzer.Result?, head: TrackAnalyzer.Result?) -> String {
        guard let tail else { return "the outgoing song could not be analysed" }
        guard let head else { return "the next song could not be analysed" }
        if tail.bpm == nil { return "no steady beat in the outgoing song" }
        guard let gap = MixPlanner.tempoGap(tail, head) else { return "no steady beat in the next song" }
        if gap > MixPlanner.maxTempoMatch { return "tempo gap of \(Int((gap * 100).rounded()))%" }
        return "no room for a mix before the song goes quiet"
    }
}
