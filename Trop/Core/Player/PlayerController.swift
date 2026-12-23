//
//  PlayerController.swift
//  Trop
//
//  Created by 686udjie on 28/06/2026.
//

import Foundation
import Libmpv
import MediaPlayer
import Combine
import AVFoundation
import UIKit
import os

// MARK: - PlayerController

@MainActor
final class PlayerController {
    static let shared = PlayerController()

    nonisolated(unsafe) var _mpv: OpaquePointer?
    /// Second mpv instance that plays the next song during a crossfade.
    /// Created on first use; swapped with `_mpv` halfway through the fade.
    nonisolated(unsafe) private var _spare: OpaquePointer?
    /// While true, the outgoing song's end finishes the crossfade instead of
    /// advancing the queue.
    nonisolated(unsafe) var isCrossfading = false
    /// True once the spare deck has opened its audio output. When such a
    /// deck goes idle, mpv deactivates the shared audio session.
    nonisolated(unsafe) var spareHasAudio = false
    /// Serial queue for all mpv property read/write calls
    let mpvAccessQueue = DispatchQueue(label: "com.686udjie.PlayerController.mpvAccess")

    nonisolated(unsafe) var eventLoopThread: Thread?

    nonisolated(unsafe) var isRunning = false
    /// Read on the mpv event thread and written on the main actor; Strings
    /// can tear when raced, so both sit behind a lock.
    nonisolated private let videoIds = OSAllocatedUnfairLock<(current: String?, pending: String?)>(
        initialState: (nil, nil)
    )
    nonisolated var currentVideoId: String? {
        get { videoIds.withLock { $0.current } }
        set { videoIds.withLock { $0.current = newValue } }
    }
    nonisolated var pendingVideoId: String? {
        get { videoIds.withLock { $0.pending } }
        set { videoIds.withLock { $0.pending = newValue } }
    }
    var currentLoudnessDb: Double?
    /// The playing stream is live: mpv's duration is only what it has buffered, so none is shown.
    var isLiveStream = false
    /// Beat length the playing deck's echo filter was built for; nil when
    /// the song's tempo was unknown when it started.
    private(set) var currentEchoDelay: Double?
    /// False once mpv rejects the AutoMix bass or effect filters; see `applyPlaybackSettings`.
    private(set) var hasBassFilter = true
    private(set) var hasEffectFilters = true
    private var hasLoggedChainFailure = false
    var pendingURL: String?
    nonisolated(unsafe) var desiredPlaying = false
    var wasPlayingBeforeInterruption = false

    let playState = CurrentValueSubject<State, Never>(.stopped)
    var nowPlayingInfo = [String: Any]()
    /// mpv applies a seek asynchronously, so `time-pos` keeps the old value
    /// for a moment. Until it catches up, progress reports the seek target
    /// instead, so the timeline doesn't jump back and forth.
    var pendingSeek: (target: TimeInterval, deadline: Date)?
    /// Where to continue once a finished song is loaded again: the user moved
    /// the timeline after it ended and then pressed play.
    var resumeAfterLoad: (videoId: String, time: TimeInterval)?
    /// Pause or play pressed since a song was requested: it starts in that state.
    var pausedWhileLoading = false
    /// mpv's number for the last file it was told to load. Each one is higher than the one before it.
    var lastEntry: Int64 = 0
    /// Bumped by every `play()`. A call that finds it changed after an await
    /// was overtaken by a newer one and must not load its song.
    private var playGeneration = 0
    /// Position, time and queue length of the last progress sent to the lock
    /// screen, which counts forward from there by itself while playing.
    var lastProgressPush: (position: TimeInterval, at: Date, queueCount: Int)?
    /// Position written by the last progress update and when, so the lyrics
    /// can count forward from it instead of asking mpv every frame.
    var lastProgress: (position: TimeInterval, at: Date)?

    var currentTime: TimeInterval { doubleProperty("time-pos") }

    var duration: TimeInterval { isLiveStream ? 0 : doubleProperty("duration") }

    /// Whether it really plays: it isn't loading, seeking, buffering or paused.
    var isAudible: Bool {
        withMpv { mpv in
            var isIdle = Int32(1)
            mpv_get_property(mpv, "core-idle", MPV_FORMAT_FLAG, &isIdle)
            return isIdle == 0
        } ?? false
    }

    /// A number property of the playing deck; 0 when unset or not ready.
    private func doubleProperty(_ name: String) -> Double {
        withMpv { mpv in
            var val = Double(0)
            mpv_get_property(mpv, name, MPV_FORMAT_DOUBLE, &val)
            return val
        } ?? 0
    }

    enum State: Equatable { case stopped, playing, paused }

    private init() {
        assertAudioSession()
        setupRemoteCommands()
        observeInterruptions()
        observeAudioSessionReset()
        startMpv()
    }

    deinit {
        isRunning = false
        if let mpv = _mpv { mpv_wakeup(mpv) }
        if let spare = _spare { mpv_wakeup(spare) }
    }

    nonisolated func withMpv<T: Sendable>(_ body: @escaping @Sendable (OpaquePointer) -> T) -> T? {
        var result: T?
        mpvAccessQueue.sync {
            guard let handle = _mpv else { return }
            result = body(handle)
        }
        return result
    }
}

// MARK: - Playback

extension PlayerController {
    @MainActor
    func play(
        url: String,
        title: String? = nil,
        artist: String? = nil,
        videoId: String? = nil,
        duration: TimeInterval? = nil,
        artists: [YTArtist] = [],
        loudnessDb: Double? = nil,
        thumbnailUrl: String? = nil,
        isLive: Bool = false
    ) async {
        playGeneration &+= 1
        let generation = playGeneration
        SwitchFade.shared.handOver()
        Crossfade.shared.reset(reason: "a new song started")
        currentLoudnessDb = loudnessDb
        currentEchoDelay = nil
        guard let url = URL(string: url) else {
            Log.player.error("Invalid playback URL")
            return
        }

        showTitle(title, artist: artist, videoId: videoId, artists: artists, thumbnailUrl: thumbnailUrl)

        let isNewSong = currentVideoId != nil && videoId != currentVideoId
        guard await startTracking(videoId, isNewSong: isNewSong, generation: generation) else { return }
        if CastController.shared.isCasting {
            let resume = resumeAfterLoad
            resumeAfterLoad = nil
            let startAt = resume?.videoId == videoId ? resume?.time ?? 0 : 0
            await playOnCast(url: url, videoId: videoId, duration: duration, thumbnailUrl: thumbnailUrl, startAt: startAt)
            return
        }
        let podcastId = await PlaybackSpeed.show(ofEpisode: videoId)
        guard generation == playGeneration else { return }
        let speedValue = Self.fmt(PlaybackSpeed.shared.select(videoId: videoId, podcastId: podcastId))

        guard withMpv({ _ in true }) ?? false else {
            Log.player.info("mpv not ready yet, parking URL for deferred load")
            pendingURL = url.absoluteString
            pendingVideoId = videoId
            lastEntry = 0
            return
        }

        let fades = await beginSwitchFade(to: videoId, isNewSong: isNewSong, generation: generation)
        guard generation == playGeneration else { return }
        applyPlaybackSettings()

        isLiveStream = isLive
        pendingVideoId = videoId
        Log.player.info(
            "TRANSITION play videoId=\(videoId ?? "nil") isNewSong=\(isNewSong)"
        )
        loadFile(url, speed: speedValue, volume: fades ? "0" : "100")
        showStart(duration: duration)
    }

    /// Moves playback to the spare deck while the old song plays on, when the new one should fade in.
    private func beginSwitchFade(to videoId: String?, isNewSong: Bool, generation: Int) async -> Bool {
        guard isNewSong, desiredPlaying, SettingsStore.shared.fadeOnSwitch, playState.value == .playing, isAudible,
              let spare = await spareDeck(), generation == playGeneration,
              // The old song can pause or end while the spare deck starts.
              desiredPlaying, playState.value == .playing, let old = activeDeck, old != spare,
              !SwitchFade.shared.takeCut(for: videoId) else {
            if generation == playGeneration {
                _ = SwitchFade.shared.takeCut(for: videoId)
                SwitchFade.shared.skip()
            }
            return false
        }
        // A cancelled mix can leave the position its song had to start from.
        deck(spare, set: "start", "none")
        mpvAccessQueue.sync { swap(&_mpv, &_spare) }
        spareHasAudio = true
        SwitchFade.shared.begin(outgoing: old)
        return true
    }

    /// Shows the new song from its start, playing or paused as it will load.
    @MainActor
    private func showStart(duration: TimeInterval?) {
        if desiredPlaying { playState.send(.playing) }
        NowPlaying.shared.isPlaying = desiredPlaying
        NowPlaying.shared.currentTime = 0
        NowPlaying.shared.duration = max(0, duration ?? 0)
        setNowPlayingMetadata()
    }

    /// Shows a different song's details while it loads.
    @MainActor
    private func showTitle(
        _ title: String?, artist: String?, videoId: String?, artists: [YTArtist], thumbnailUrl: String?
    ) {
        guard let videoId, let title, videoId != NowPlaying.shared.videoId else { return }
        NowPlaying.shared.update(title: title, artist: artist, videoId: videoId, artists: artists, thumbnailUrl: thumbnailUrl)
    }

    /// Stops counting the last song's play and starts the new one. False when another
    /// `play` started meanwhile. With Persistent Play/Pause a paused player stays paused.
    @MainActor
    private func startTracking(_ videoId: String?, isNewSong: Bool, generation: Int) async -> Bool {
        if isNewSong {
            await PlaybackStateService.shared.stopTracking()
            guard generation == playGeneration else { return false }
        }
        desiredPlaying = !pausedWhileLoading && (SettingsStore.shared.persistentPlayPause ? playState.value != .paused : true)
        assertAudioSession()
        if let videoId {
            await PlaybackStateService.shared.startTracking(videoId: videoId)
            guard generation == playGeneration else { return false }
        }
        return true
    }

    /// Replaces mpv's file. A cancelled crossfade can leave the deck faded or sped up, so both reset.
    @MainActor
    private func loadFile(_ url: URL, speed: String, volume: String) {
        let loadArguments = ["loadfile", url.absoluteString, "replace"]
        let pauseValue = desiredPlaying ? "no" : "yes"
        let pitch = Self.fmt(PlaybackSpeed.shared.pitchFactor)
        let load = withMpv { mpv -> (result: Int32, entry: Int64) in
            mpv_set_property_string(mpv, "pause", pauseValue)
            mpv_set_property_string(mpv, "volume", volume)
            mpv_set_property_string(mpv, "speed", speed)
            mpv_set_property_string(mpv, "pitch", pitch)
            let result = loadArguments.withUnsafeCArg { mpv_command(mpv, $0) }
            // Stays 0, which is before every file, if mpv can't say.
            var entry: Int64 = 0
            mpv_get_property(mpv, "playlist/0/id", MPV_FORMAT_INT64, &entry)
            return (result, entry)
        }
        lastEntry = load?.entry ?? 0
        if load?.result != 0 {
            Log.player.error("mpv_command loadfile failed result=\(load?.result ?? -1)")
        }
    }

    func seek(to time: TimeInterval) {
        Crossfade.shared.finishNow()
        pendingSeek = (time, Date().addingTimeInterval(1.5))
        NowPlaying.shared.currentTime = time
        if CastController.shared.isCasting {
            CastController.shared.seek(to: time)
            updateNowPlayingProgress()
            return
        }
        // With nothing loaded the seek fails by design; the position is kept for `setPaused`.
        let isLoaded = playState.value != .stopped
        withMpv { mpv in
            var val = time
            let result = mpv_set_property(mpv, "time-pos", MPV_FORMAT_DOUBLE, &val)
            if result < 0, isLoaded { Log.player.error("seek failed: mpv error \(result)") }
        }
        // The progress timer is stopped while paused.
        updateNowPlayingProgress()
    }

    /// Ends playback with nothing left to resume, and drops a load on its way.
    func stop() {
        playGeneration &+= 1
        pendingURL = nil
        pendingVideoId = nil
        currentVideoId = nil
        resumeAfterLoad = nil
        pausedWhileLoading = false
        desiredPlaying = false
        wasPlayingBeforeInterruption = false
        // No file loaded until now counts any more.
        lastEntry = .max
        Crossfade.shared.reset(reason: "playback stopped")
        if CastController.shared.isCasting { CastController.shared.stop() }
        withMpv { mpv in _ = ["stop"].withUnsafeCArg { mpv_command(mpv, $0) } }
        playState.send(.stopped)
        NowPlaying.shared.isLoadingTrack = false
        NowPlaying.shared.isPlaying = false
        // Its listening time must stop too. The next song starts its own.
        Task { await PlaybackStateService.shared.setPlaying(false) }
    }

    /// The song reloads after a stream error: it goes on from here, not from the start.
    func resumeOnLoad(videoId: String, at time: TimeInterval) {
        resumeAfterLoad = time > 1 ? (videoId, time) : nil
    }

    func setPaused(_ paused: Bool) {
        Crossfade.shared.finishNow()
        let isLoading = NowPlaying.shared.isLoadingTrack
        // Always: while one song resolves, the one before it can load and end `isLoading`. Each new song sets it again.
        pausedWhileLoading = paused
        // A pause during a phone call also counts after it.
        if paused { wasPlayingBeforeInterruption = false }
        // After the queue ends mpv holds no file: unpausing it would play silence.
        if !paused, playState.value == .stopped, pendingVideoId == nil {
            if !isLoading { reloadStoppedSong() }
            return
        }
        if CastController.shared.isCasting {
            desiredPlaying = !paused
            CastController.shared.setPaused(paused)
            playState.send(paused ? .paused : .playing)
            NowPlaying.shared.isPlaying = !paused
            Task { await PlaybackStateService.shared.setPlaying(!paused) }
            updateNowPlayingProgress()
            return
        }
        desiredPlaying = !paused
        let currentlyPaused = playState.value != .playing
        guard currentlyPaused != paused else {
            updateNowPlayingProgress()
            return
        }
        applyPause(paused)
    }

    /// Plays the current song again from where it stopped, unless it had reached its end.
    private func reloadStoppedSong() {
        let np = NowPlaying.shared
        if let videoId = np.videoId, np.duration > 0, np.currentTime < np.duration - 1 {
            resumeAfterLoad = (videoId, np.currentTime)
        }
        np.playCurrentSong(logContext: "resume")
    }

    private func applyPause(_ paused: Bool) {
        withMpv { mpv in
            var flag: Int32 = paused ? 1 : 0
            mpv_set_property(mpv, "pause", MPV_FORMAT_FLAG, &flag)
        }
        playState.send(paused ? .paused : .playing)
        NowPlaying.shared.isPlaying = !paused
        Task { await PlaybackStateService.shared.setPlaying(!paused) }
        if !paused { assertAudioSession() }
        updateNowPlayingProgress()
    }

    /// Whether it's paused. While a song loads, whether it will start paused.
    var isPaused: Bool {
        NowPlaying.shared.isLoadingTrack ? pausedWhileLoading : playState.value != .playing
    }

    func togglePlayPause() { setPaused(!isPaused) }

    /// How loud the playing deck is, 0...1.
    func setVolume(_ level: Double) {
        guard let activeDeck else { return }
        deck(activeDeck, set: "volume", Crossfade.mpvVolume(level))
    }

    /// mpv keeps the pitch at any speed (its default scaletempo filter).
    /// Called by `PlaybackSpeed`, which owns the chosen speed.
    func setSpeed(_ rate: Double) {
        // A running mix sets the speed itself; end it like a seek does.
        Crossfade.shared.finishNow()
        Crossfade.shared.stopSpeedEase()
        let value = Self.fmt(rate)
        withMpv { mpv in _ = mpv_set_property_string(mpv, "speed", value) }
        updateNowPlayingProgress()
    }

    /// Changes the key and keeps the speed.
    func setPitch(_ factor: Double) {
        Crossfade.shared.finishNow()
        let value = Self.fmt(factor)
        withMpv { mpv in _ = mpv_set_property_string(mpv, "pitch", value) }
    }

    /// Sets the filter chain. mpv rejects the whole chain (error -9, "property
    /// format") when its FFmpeg build lacks a filter, which would take the
    /// equalizer and loudness filters down with it on every song: then the
    /// chain is set again without the AutoMix effects, then without the bass
    /// filter, and mixes skip what is missing.
    func applyPlaybackSettings() {
        let tiers = [(bass: true, effects: true), (bass: false, effects: true), (bass: true, effects: false), (bass: false, effects: false)]
            .filter { (hasBassFilter || !$0.bass) && (hasEffectFilters || !$0.effects) }
        let chains = tiers.map {
            filterChain(loudness: currentLoudnessDb, echoDelay: currentEchoDelay, includesBass: $0.bass, includesEffects: $0.effects)
        }
        guard let result = setFirstAcceptedChain(chains, gapless: SettingsStore.shared.gaplessPlayback) else { return }
        let accepted = result.accepted < tiers.count ? tiers[result.accepted] : (bass: false, effects: false)
        dropRejectedFilters(bass: accepted.bass, effects: accepted.effects)
        if result.error < 0 { logChainFailure(chains.last, error: result.error) }
    }

    /// Tries each chain in turn; the index of the one mpv took (`chains.count` when none) and the last error.
    private func setFirstAcceptedChain(_ chains: [String], gapless: Bool) -> (accepted: Int, error: Int32)? {
        withMpv { mpv -> (accepted: Int, error: Int32) in
            mpv_set_property_string(mpv, "gapless-audio", gapless ? "yes" : "no")
            var error: Int32 = 0
            for (index, chain) in chains.enumerated() {
                error = mpv_set_property_string(mpv, "af", chain)
                if error >= 0 { return (index, 0) }
            }
            return (chains.count, error)
        }
    }

    /// Logged once: the same settings fail the same way on every song.
    private func logChainFailure(_ chain: String?, error: Int32) {
        guard !hasLoggedChainFailure, let chain else { return }
        hasLoggedChainFailure = true
        Log.player.error("Failed to set af chain '\(chain)': mpv error \(error)")
    }

    /// Remembers which filters mpv lacks, so later chains and mixes leave them out.
    private func dropRejectedFilters(bass: Bool, effects: Bool) {
        if hasEffectFilters, !effects {
            hasEffectFilters = false
            Log.player.notice("mpv rejected the AutoMix effect filters; AutoMix mixes without effects")
        }
        if hasBassFilter, !bass {
            hasBassFilter = false
            Log.player.notice("mpv has no bass filter; AutoMix mixes without the bass dip")
        }
    }

    /// Labels of the filters AutoMix changes live with `af-command` during a mix.
    static let bassFilterLabel = "automixbass"
    static let highPassLabel = "automixhp"
    static let lowPassLabel = "automixlp"
    static let effectsLabel = "automixfx"

    /// Equalizer and loudness-normalization filters for a song with
    /// `loudness`, after the AutoMix filters: a bass filter (flat unless
    /// `bassGain` is set), a high-pass and a low-pass (bypassed), and the
    /// echo and reverb sends of `effectsGraph` (silent).
    func filterChain(
        loudness: Double?,
        bassGain: Double? = nil,
        echoDelay: Double? = nil,
        includesBass: Bool? = nil,
        includesEffects: Bool? = nil
    ) -> String {
        // Always present (flat at 0 dB) so turning AutoMix on or off never
        // rebuilds the filters of the playing song.
        let bass = bassGain ?? 0

        var filters: [String] = []
        if includesBass ?? hasBassFilter {
            filters.append("@\(Self.bassFilterLabel):bass=f=180:g=\(Self.fmt(bass))")
        }
        if includesEffects ?? hasEffectFilters {
            // 1 kHz is valid at any sample rate; `m=0` passes the sound through.
            filters.append("@\(Self.highPassLabel):highpass=f=1000:m=0")
            filters.append("@\(Self.lowPassLabel):lowpass=f=1000:m=0")
            let graph = Self.effectsGraph(echoDelay: echoDelay)
            filters.append("@\(Self.effectsLabel):lavfi=graph=%\(graph.utf8.count)%\(graph)")
        }
        filters += levelFilters(loudness: loudness)
        return filters.joined(separator: ",")
    }

    /// The equalizer, then the loudness normalization, when Settings turn them on.
    private func levelFilters(loudness: Double?) -> [String] {
        let settings = SettingsStore.shared
        var filters: [String] = []
        if settings.equalizerEnabled {
            let entries = zip(equalizerFrequencies, settings.equalizerGains)
                .map { "entry(\(Self.fmt($0.0)),\(Self.fmt($0.1)))" }
                .joined(separator: ";")
            if !entries.isEmpty {
                filters.append("firequalizer=gain_entry=\"\(entries)\"")
            }
        }
        if settings.audioNormalization, let loudness, loudness.isFinite {
            // YouTube gives loudness relative to its target: only louder songs are turned down.
            let gain = min(0, -loudness)
            filters.append("volume=\(Self.fmt(gain))dB")
        }
        return filters
    }

    /// The song split into a dry path and two sends, mixed back together:
    /// an echo repeating on the beat (when the song's tempo is known) and a
    /// reverb-like tail of many short echoes. Both sends start at 0, so the
    /// graph passes the song through until a mix turns them up. `aecho`
    /// delays can't change live, so the echo is built for the song's beat
    /// when it loads. `duration=first` ends with the song, so the tails
    /// never add silence after it.
    nonisolated static func effectsGraph(echoDelay: Double?) -> String {
        let reverb = "[verb]volume@verbsend=0,aecho=0.7:0.7:13|19|29|37:0.5|0.4|0.3|0.2," +
            "aecho=0:0.6:41|67|97|131|173|223|281|353|439|547|677|839:" +
            "0.6|0.5|0.42|0.35|0.29|0.24|0.2|0.17|0.14|0.12|0.1|0.08[wet]"
        guard let echoDelay else {
            return "asplit=2[dry][verb];\(reverb);[dry]volume@dry=1[d];[d][wet]amix=inputs=2:normalize=0:duration=first"
        }
        let repeats = 1...MixPlanner.echoRepeats
        let delays = repeats.map { fmt(echoDelay * 1000 * Double($0)) }.joined(separator: "|")
        let decays = repeats.map { fmt(0.5 * pow(0.6, Double($0 - 1))) }.joined(separator: "|")
        return "asplit=3[dry][echo][verb];[echo]volume@echosend=0,aecho=0:1:\(delays):\(decays)[rep];\(reverb);" +
            "[dry]volume@dry=1[d];[d][rep][wet]amix=inputs=3:normalize=0:duration=first"
    }

    /// Numbers as mpv properties and filter arguments take them.
    nonisolated static func fmt(_ value: Double) -> String {
        String(format: "%.4f", value)
    }
}

// MARK: - Crossfade decks

/// An mpv instance handed to `Crossfade`; mpv handles are thread-safe.
struct MpvDeck: @unchecked Sendable, Equatable {
    let handle: OpaquePointer
}

extension PlayerController {
    /// File path or stream URL of the playing song.
    var activePath: String? {
        withMpv { mpv -> String? in
            guard let path = mpv_get_property_string(mpv, "path") else { return nil }
            defer { mpv_free(path) }
            return String(cString: path)
        } ?? nil
    }

    var activeDeck: MpvDeck? {
        mpvAccessQueue.sync { _mpv.map(MpvDeck.init) }
    }

    /// The second instance, created and started on first use.
    func spareDeck() async -> MpvDeck? {
        await withCheckedContinuation { continuation in
            mpvAccessQueue.async { [self] in
                if _spare == nil, let mpv = Self.createHandle() {
                    _spare = mpv
                    _ = startEventLoop(mpv)
                }
                continuation.resume(returning: _spare.map(MpvDeck.init))
            }
        }
    }

    nonisolated func deck(_ deck: MpvDeck, set name: String, _ value: String) {
        mpvAccessQueue.async { _ = mpv_set_property_string(deck.handle, name, value) }
    }

    /// Playback positions of two decks read together, so they can be
    /// compared. `audio-pts` accounts for the audio output delay.
    nonisolated func positions(_ outgoing: MpvDeck, _ incoming: MpvDeck) -> (outgoing: Double, incoming: Double)? {
        mpvAccessQueue.sync {
            func position(_ deck: MpvDeck) -> Double? {
                var value = Double(0)
                if mpv_get_property(deck.handle, "audio-pts", MPV_FORMAT_DOUBLE, &value) >= 0 { return value }
                if mpv_get_property(deck.handle, "time-pos", MPV_FORMAT_DOUBLE, &value) >= 0 { return value }
                return nil
            }
            guard let out = position(outgoing), let inc = position(incoming) else { return nil }
            return (out, inc)
        }
    }

    /// A deck's playback speed, 1 when mpv can't say.
    nonisolated func speed(of deck: MpvDeck) -> Double {
        mpvAccessQueue.sync {
            var value = Double(1)
            _ = mpv_get_property(deck.handle, "speed", MPV_FORMAT_DOUBLE, &value)
            return value
        }
    }

    nonisolated func deck(_ deck: MpvDeck, command args: [String]) {
        mpvAccessQueue.async { _ = args.withUnsafeCArg { mpv_command(deck.handle, $0) } }
    }

    /// Makes the spare deck the playing one. The old deck keeps fading out
    /// as the new spare until `Crossfade` pauses it.
    func promoteSpare(videoId: String, loudness: Double?, echoDelay: Double?) {
        mpvAccessQueue.sync { swap(&_mpv, &_spare) }
        spareHasAudio = true
        currentVideoId = videoId
        pendingVideoId = nil
        currentLoudnessDb = loudness
        isLiveStream = false
        currentEchoDelay = echoDelay
        // The mix eases the new deck to 1×.
        PlaybackSpeed.shared.select(videoId: videoId, podcastId: nil)
        let generation = playGeneration
        Task {
            await PlaybackStateService.shared.stopTracking()
            // A song started meanwhile tracks itself.
            guard generation == playGeneration else { return }
            await PlaybackStateService.shared.startTracking(videoId: videoId)
            // Tracking counts from here: nothing else reports that this deck is playing.
            await PlaybackStateService.shared.setPlaying(desiredPlaying)
        }
    }
}

extension Array where Element == String {
    func withUnsafeCArg<T>(_ body: (UnsafeMutablePointer<UnsafePointer<CChar>?>?) -> T) -> T {
        let cstrings = map { strdup($0) }
        defer { cstrings.forEach { free($0) } }
        var ptrs = cstrings.map { UnsafePointer($0) } + [nil]
        return ptrs.withUnsafeMutableBufferPointer { buf in
            body(buf.baseAddress)
        }
    }
}
