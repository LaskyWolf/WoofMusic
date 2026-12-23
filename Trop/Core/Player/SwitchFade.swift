//
//  SwitchFade.swift
//  Trop
//

import Foundation

/// The short crossfade when another song is picked while one plays.
///
/// The new song loads on the spare deck, which becomes the playing one at once.
/// The old song plays on until the new one has loaded, then the two are mixed.
/// `Crossfade` handles the transition at the end of a song instead.
@MainActor
final class SwitchFade {
    static let shared = SwitchFade()

    static let seconds = 3.0
    /// Two picks this close together skip the fade.
    static let doubleTapWindow: TimeInterval = 0.5

    private var lastPick: (id: String, date: Date)?
    /// The picked song hasn't started to load yet.
    private var isPickWaiting = false
    /// The picked song loads without a fade.
    private var cutsPick = false

    private var outgoing: MpvDeck?
    private var task: Task<Void, Never>?
    /// How loud the playing deck is, 0...1. Below 1 only while it fades in.
    private var level = 1.0
    /// How loud the old song was when the fade began.
    private var startLevel = 1.0

    private var player: PlayerController { .shared }

    /// Both gains `progress` (0...1) into a fade: equal power, so the loudness doesn't dip.
    nonisolated static func gains(at progress: Double, from startLevel: Double) -> (outgoing: Double, incoming: Double) {
        let t = min(1, max(0, progress))
        return (startLevel * cos(t * .pi / 2), sin(t * .pi / 2))
    }

    /// The user picked song `id`. A second pick within `doubleTapWindow` skips the fade.
    /// False when it is the same song again: that one plays on instead of starting over.
    func pick(_ id: String, at date: Date = Date(), isOn: Bool? = nil) -> Bool {
        let isOn = isOn ?? SettingsStore.shared.fadeOnSwitch
        let last = lastPick.flatMap { isOn && date.timeIntervalSince($0.date) < Self.doubleTapWindow ? $0 : nil }
        if last?.id == id {
            cutsPick = isPickWaiting
            end()
            return false
        }
        lastPick = (id, date)
        isPickWaiting = true
        cutsPick = last != nil
        return true
    }

    /// Song `id` starts to load: whether it was picked with a double tap. Asked once per pick.
    func takeCut(for id: String?) -> Bool {
        guard let id, id == lastPick?.id else { return false }
        defer {
            isPickWaiting = false
            cutsPick = false
        }
        return cutsPick
    }

    /// The decks have swapped: `deck` still plays the old song.
    func begin(outgoing deck: MpvDeck) {
        outgoing = deck
        startLevel = level
        level = 0
    }

    /// The new song has loaded: mixes it in.
    func incomingLoaded() {
        guard let outgoing, task == nil else { return }
        task = Task { [weak self] in
            let start = Date()
            while !Task.isCancelled, let self, let incoming = self.player.activeDeck {
                let progress = Date().timeIntervalSince(start) / Self.seconds
                let gains = Self.gains(at: progress, from: self.startLevel)
                self.level = gains.incoming
                self.player.deck(outgoing, set: "volume", Crossfade.mpvVolume(gains.outgoing))
                self.player.deck(incoming, set: "volume", Crossfade.mpvVolume(gains.incoming))
                if progress >= 1 {
                    self.end()
                    return
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    /// Ends the fade at once, with only the new song left.
    func end() {
        guard outgoing != nil else { return }
        silenceOutgoing()
        level = 1
        if let active = player.activeDeck { player.deck(active, set: "volume", "100") }
    }

    /// Another song was picked mid-fade: the one fading in stays as loud as it is, and fades out from there.
    func handOver() {
        guard outgoing != nil else { return }
        silenceOutgoing()
    }

    /// The next song loads without a fade, at full volume.
    func skip() {
        level = 1
    }

    /// Pause, never stop: a stopped mpv goes idle and switches off the app's audio session.
    private func silenceOutgoing() {
        task?.cancel()
        task = nil
        if let outgoing {
            player.deck(outgoing, set: "pause", "yes")
            player.deck(outgoing, set: "volume", "100")
        }
        outgoing = nil
    }
}
