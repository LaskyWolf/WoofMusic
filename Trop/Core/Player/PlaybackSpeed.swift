//
//  PlaybackSpeed.swift
//  Trop
//

import Foundation
import Observation

/// Playback speed of the current item. A podcast episode starts at the speed
/// last picked for its show; anything else starts at 1×. Reloading the same
/// item (resume, repeat) keeps its speed. The pitch goes back to normal with every new item.
@MainActor
@Observable
final class PlaybackSpeed {
    static let shared = PlaybackSpeed()

    static let lowest = 0.5
    static let highest: Double = 3
    static let step = 0.05
    /// Labelled under the dial; VoiceOver moves between them.
    static let presets = [0.75, 1, 1.25, 1.5, 2]
    /// Speeds where the dial gives a haptic notch.
    static let notches = [1, 1.25, 1.5, 2]

    /// An octave down or up.
    static let pitches = -12...12

    private(set) var rate: Double = 1
    /// The key, in semitones from the recording's.
    private(set) var pitch = 0
    /// mpv's factor for `pitch`.
    var pitchFactor: Double { pow(2, Double(pitch) / 12) }
    /// The item `rate` belongs to, and its show when it is a podcast episode.
    @ObservationIgnored private var videoId: String?
    @ObservationIgnored private var podcastId: String?

    nonisolated static let showRatesKey = "playback.podcastSpeeds"
    /// Whether any show's speed is other than 1×.
    nonisolated static var hasChangedShow: Bool {
        let rates = UserDefaults.standard.dictionary(forKey: showRatesKey) as? [String: Double] ?? [:]
        return rates.values.contains { abs($0 - 1) > 0.001 }
    }
    /// Speed per podcast id.
    @ObservationIgnored private var showRates =
        UserDefaults.standard.dictionary(forKey: PlaybackSpeed.showRatesKey) as? [String: Double] ?? [:]

    private init() {}

    /// The show of an episode. Episodes are stored with their show when its page loads.
    static func show(ofEpisode videoId: String?) async -> String? {
        guard let videoId else { return nil }
        let episode: EpisodeEntity? = (try? await DatabaseService.shared.fetchOne(EpisodeEntity.self, key: videoId)) ?? nil
        return episode?.podcastId
    }

    /// Picks the speed for the item about to load and returns it.
    @discardableResult
    func select(videoId: String?, podcastId: String?) -> Double {
        guard videoId == nil || videoId != self.videoId else { return rate }
        self.videoId = videoId
        self.podcastId = podcastId
        pitch = 0
        rate = podcastId.flatMap { showRates[$0] } ?? 1
        return rate
    }

    /// Sets the speed chosen by the user, rounded to `step`, and remembers it for the episode's show.
    func set(_ value: Double) {
        let snapped = Self.snapped(value)
        guard snapped != rate else { return }
        rate = snapped
        PlayerController.shared.setSpeed(snapped)
        guard let podcastId else { return }
        showRates[podcastId] = snapped
        UserDefaults.standard.set(showRates, forKey: Self.showRatesKey)
        if snapped != 1 { SettingsStore.shared.timeBender = true }
    }

    func setPitch(_ semitones: Int) {
        let semitones = min(Self.pitches.upperBound, max(Self.pitches.lowerBound, semitones))
        guard semitones != pitch else { return }
        pitch = semitones
        PlayerController.shared.setPitch(pitchFactor)
    }

    /// "+2", "−3", "0".
    static func pitchLabel(_ semitones: Int) -> String {
        semitones.formatted(.number.sign(strategy: .always(includingZero: false)))
    }

    /// `value` rounded to `step` and kept between `lowest` and `highest`.
    static func snapped(_ value: Double) -> Double {
        // n / 20 rather than n * 0.05, so 1.25 and 1.5 come out exact.
        let stepsPerUnit = (1 / step).rounded()
        return min(highest, max(lowest, (value * stepsPerUnit).rounded() / stepsPerUnit))
    }

    /// "1×", "1.25×".
    static func label(_ rate: Double) -> String {
        rate.formatted(.number.precision(.fractionLength(0...2))) + "×"
    }
}

// MARK: - Dial
