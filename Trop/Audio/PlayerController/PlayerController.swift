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

    nonisolated(unsafe) private var _mpv: OpaquePointer?
    /// Second mpv instance that plays the next song during a crossfade.
    /// Created on first use; swapped with `_mpv` halfway through the fade.
    nonisolated(unsafe) private var _spare: OpaquePointer?
    /// While true, the outgoing song's end finishes the crossfade instead of
    /// advancing the queue.
    nonisolated(unsafe) var isCrossfading = false
    /// True once the spare deck has opened its audio output. When such a
    /// deck goes idle, mpv deactivates the shared audio session.
    nonisolated(unsafe) private var spareHasAudio = false
    /// Serial queue for all mpv property read/write calls
    let mpvAccessQueue = DispatchQueue(label: "com.686udjie.PlayerController.mpvAccess")

    nonisolated(unsafe) private var eventLoopThread: Thread?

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
    /// Beat length the playing deck's echo filter was built for; nil when
    /// the song's tempo was unknown when it started.
    private(set) var currentEchoDelay: Double?
    /// False once mpv rejects the AutoMix bass or effect filters; see `applyPlaybackSettings`.
    private(set) var hasBassFilter = true
    private(set) var hasEffectFilters = true
    private var hasLoggedChainFailure = false
    var pendingURL: String?
    nonisolated(unsafe) var desiredPlaying = false
    private var wasPlayingBeforeInterruption = false

    let playState = CurrentValueSubject<State, Never>(.stopped)
    var nowPlayingInfo = [String: Any]()
    /// mpv applies a seek asynchronously, so `time-pos` keeps the old value
    /// for a moment. Until it catches up, progress reports the seek target
    /// instead, so the timeline doesn't jump back and forth.
    private var pendingSeek: (target: TimeInterval, deadline: Date)?
    /// Where to continue once a finished song is loaded again: the user moved
    /// the timeline after it ended and then pressed play.
    private(set) var resumeAfterLoad: (videoId: String, time: TimeInterval)?
    /// Pause or play pressed since a song was requested: it starts in that state.
    var pausedWhileLoading = false
    /// mpv's number for the last file it was told to load. Each one is higher than the one before it.
    private var lastEntry: Int64 = 0
    /// Bumped by every `play()`. A call that finds it changed after an await
    /// was overtaken by a newer one and must not load its song.
    private var playGeneration = 0
    /// Position, time and queue length of the last progress sent to the lock
    /// screen, which counts forward from there by itself while playing.
    private var lastProgressPush: (position: TimeInterval, at: Date, queueCount: Int)?
    /// Position written by the last progress update and when, so the lyrics
    /// can count forward from it instead of asking mpv every frame.
    private(set) var lastProgress: (position: TimeInterval, at: Date)?

    var currentTime: TimeInterval { doubleProperty("time-pos") }

    var duration: TimeInterval { doubleProperty("duration") }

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
        thumbnailUrl: String? = nil
    ) async {
        playGeneration &+= 1
        let generation = playGeneration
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

        applyPlaybackSettings()

        pendingVideoId = videoId
        Log.player.info(
            "TRANSITION play videoId=\(videoId ?? "nil") isNewSong=\(isNewSong)"
        )
        loadFile(url, speed: speedValue)
        showStart(duration: duration)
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
    private func loadFile(_ url: URL, speed: String) {
        let loadArguments = ["loadfile", url.absoluteString, "replace"]
        let pauseValue = desiredPlaying ? "no" : "yes"
        let load = withMpv { mpv -> (result: Int32, entry: Int64) in
            mpv_set_property_string(mpv, "pause", pauseValue)
            mpv_set_property_string(mpv, "volume", "100")
            mpv_set_property_string(mpv, "speed", speed)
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
            let gain = max(-12, min(12, -14 - loudness))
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

// MARK: - mpv lifecycle & event loop

extension PlayerController {
    fileprivate func startMpv() {
        mpvAccessQueue.async { [weak self] in
            guard let self else { return }
            _ = setenv("MVK_CONFIG_LOG_LEVEL", "1", 1)
            guard let mpv = Self.createHandle() else { return }
            self._mpv = mpv
            Log.player.info("mpv handle published — event loop starting")

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.applyPlaybackSettings()
                if let url = self.pendingURL {
                    self.pendingURL = nil
                    Log.player.info("mpv ready: loading deferred stream")
                    let pauseValue = self.desiredPlaying ? "no" : "yes"
                    let speedValue = Self.fmt(PlaybackSpeed.shared.rate)
                    _ = self.withMpv { mpv in
                        mpv_set_property_string(mpv, "pause", pauseValue)
                        mpv_set_property_string(mpv, "speed", speedValue)
                        return ["loadfile", url, "replace"].withUnsafeCArg { mpv_command(mpv, $0) }
                    }
                }
            }

            self.eventLoopThread = self.startEventLoop(mpv)
        }
    }

    nonisolated private static func createHandle() -> OpaquePointer? {
        guard let mpv = mpv_create() else {
            Log.player.error("mpv_create failed")
            return nil
        }
        applyMpvStartupOptions(mpv)
        Log.player.info("mpv initializing...")
        let initResult = mpv_initialize(mpv)
        guard initResult >= 0 else {
            let errStr = String(cString: mpv_error_string(initResult))
            Log.player.error("mpv_initialize failed: \(initResult) (\(errStr))")
            mpv_destroy(mpv)
            return nil
        }
        Log.player.info("mpv initialized successfully")
        applyPostInitProperties(mpv)
        applyObservedProperties(mpv)
        return mpv
    }

    nonisolated private func startEventLoop(_ mpv: OpaquePointer) -> Thread {
        let thread = Thread { [weak self] in
            guard let self else { return }
            self.isRunning = true
            self.eventLoop(mpv)
        }
        thread.name = "com.686udjie.PlayerController.eventLoop"
        thread.start()
        return thread
    }

    nonisolated private static func applyMpvStartupOptions(_ mpv: OpaquePointer) {
        mpv_set_option_string(mpv, "vo", "null")
        mpv_set_option_string(mpv, "vid", "no")
        mpv_set_option_string(mpv, "force-window", "no")
        mpv_set_option_string(mpv, "msg-level", "all=error")

        #if targetEnvironment(simulator)
        mpv_set_option_string(mpv, "hwdec", "no")
        mpv_set_option_string(mpv, "audio-exclusive", "no")
        #else
        mpv_set_option_string(mpv, "hwdec", "videotoolbox")
        mpv_set_option_string(mpv, "audio-exclusive", "yes")
        #endif

        mpv_set_option_string(mpv, "keep-open", "no")
        mpv_set_option_string(mpv, "cache", "yes")
        mpv_set_option_string(mpv, "cache-secs", "120")
        mpv_set_option_string(mpv, "demuxer-max-bytes", "200M")
        mpv_set_option_string(mpv, "gapless-audio", "yes")
    }

    nonisolated private static func applyPostInitProperties(_ mpv: OpaquePointer) {
        if let caPath = Bundle.main.path(forResource: "cacert", ofType: "pem") {
            mpv_set_property_string(mpv, "tls-ca-file", caPath)
            Log.player.info("mpv tls-ca-file set: \(caPath)")
        } else {
            Log.player.warning("mpv cacert.pem not found in main bundle")
        }
        let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15" +
            " (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
        mpv_set_property_string(mpv, "user-agent", userAgent)
    }

    nonisolated private static func applyObservedProperties(_ mpv: OpaquePointer) {
        mpv_observe_property(mpv, 0, "duration", MPV_FORMAT_DOUBLE)
    }

    nonisolated fileprivate func eventLoop(_ mpv: OpaquePointer) {
        // The file that the next events are about.
        var entry: Int64 = 0
        while isRunning {
            // Blocks until an event; deinit calls mpv_wakeup to end the loop.
            guard let event = mpv_wait_event(mpv, -1) else { continue }
            if event.pointee.event_id == MPV_EVENT_START_FILE, let data = event.pointee.data {
                entry = data.load(as: mpv_event_start_file.self).playlist_entry_id
            }
            // The crossfade deck reports to the crossfade only.
            guard mpv == _mpv else {
                handleDeckEvent(event)
                continue
            }
            switch event.pointee.event_id {
            case MPV_EVENT_NONE:
                break
            case MPV_EVENT_FILE_LOADED:
                handleFileLoaded(mpv, entry: entry)
            case MPV_EVENT_PROPERTY_CHANGE:
                handlePropertyChange(event)
            case MPV_EVENT_START_FILE:
                Log.player.debug("TRANSITION START_FILE")
            case MPV_EVENT_END_FILE:
                handleEndFile(event)
            case MPV_EVENT_IDLE where isCrossfading:
                // The outgoing song ended before the mix swapped decks: going
                // idle closed the audio session under the incoming deck.
                Task { @MainActor in self.restoreAudioOutput() }
            default:
                break
            }
        }
        if _mpv == mpv { _mpv = nil }
        mpv_destroy(mpv)
    }

    nonisolated private func handleDeckEvent(_ event: UnsafeMutablePointer<mpv_event>) {
        switch event.pointee.event_id {
        case MPV_EVENT_FILE_LOADED:
            spareHasAudio = true
            Task { @MainActor in Crossfade.shared.deckLoaded() }
        case MPV_EVENT_IDLE:
            guard spareHasAudio else { return }
            spareHasAudio = false
            Task { @MainActor in self.restoreAudioOutput() }
        case MPV_EVENT_END_FILE:
            guard let data = event.pointee.data,
                  data.load(as: mpv_event_end_file.self).reason == MPV_END_FILE_REASON_ERROR else { return }
            Task { @MainActor in Crossfade.shared.deckFailed() }
        default:
            break
        }
    }

    nonisolated private func handleFileLoaded(_ mpv: OpaquePointer, entry: Int64) {
        let aoPtr = mpv_get_property_string(mpv, "current-ao")
        if let aoPtr { mpv_free(aoPtr) }
        Task { @MainActor [weak self] in
            // A late event of a song that another one replaced, or that was stopped.
            guard let self, entry >= self.lastEntry else { return }
            let loadedId = self.pendingVideoId
            let actuallyPlaying = self.unpauseIfWanted()
            Log.player.debug("TRANSITION FILE_LOADED videoId=\(loadedId ?? "nil") playing=\(actuallyPlaying)")
            self.playState.send(actuallyPlaying ? .playing : .paused)
            NowPlaying.shared.isPlaying = actuallyPlaying
            NowPlaying.shared.isLoadingTrack = false
            Task { await PlaybackStateService.shared.setPlaying(actuallyPlaying) }
            self.markLoaded(loadedId)
            self.assertAudioSession()
            self.setNowPlayingMetadata()
            let checkId = loadedId
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard self.currentVideoId == checkId else { return }
                self.updateNowPlayingArtwork()
                self.updateNowPlayingProgress()
            }
        }
    }

    /// Starts the loaded file when play is wanted; true when it is playing.
    /// On the main actor, like every pause: none can come in between and be undone.
    private func unpauseIfWanted() -> Bool {
        // A song that was loading when casting began stays paused on the phone.
        let shouldPlay = desiredPlaying && !CastController.shared.isCasting
        return withMpv { mpv -> Bool in
            var pauseFlag = Int32(1)
            mpv_get_property(mpv, "pause", MPV_FORMAT_FLAG, &pauseFlag)
            if pauseFlag != 0, shouldPlay {
                var unpause = Int32(0)
                mpv_set_property(mpv, "pause", MPV_FORMAT_FLAG, &unpause)
                mpv_get_property(mpv, "pause", MPV_FORMAT_FLAG, &pauseFlag)
            }
            return pauseFlag == 0
        } ?? false
    }

    /// The loaded song becomes the current one and jumps to a saved position meant for it.
    private func markLoaded(_ loadedId: String?) {
        if let loadedId {
            currentVideoId = loadedId
            pendingVideoId = nil
        }
        // It stays for a song that's still on its way.
        if let resume = resumeAfterLoad, resume.videoId == loadedId || resume.videoId != NowPlaying.shared.videoId {
            resumeAfterLoad = nil
            if resume.videoId == loadedId { seek(to: resume.time) }
        }
    }

    /// A song ended or failed: hand over to the mix, or stop and let `NowPlaying` advance.
    private func fileEnded(videoId: String?, isEof: Bool, isError: Bool) {
        if isError || isEof { NowPlaying.shared.isLoadingTrack = false }
        if isError, videoId != nil {
            Task { await PlaybackStateService.shared.stopTracking() }
        }
        if isEof, isCrossfading, !Crossfade.shared.hasPromoted {
            Crossfade.shared.outgoingEnded()
        } else if isEof {
            Crossfade.shared.finishNow()
            playState.send(.stopped)
            NowPlaying.shared.stopped(videoId: videoId, isEof: true)
        } else if isError {
            currentVideoId = nil
            playState.send(.stopped)
            NowPlaying.shared.stopped(videoId: videoId, isEof: false)
        } else {
            Log.player.debug("END_FILE non-EOF ignored for auto-advance")
        }
    }

    nonisolated private func handlePropertyChange(_ event: UnsafeMutablePointer<mpv_event>) {
        guard let prop = event.pointee.data?.load(as: mpv_event_property.self),
              let namePtr = prop.name else { return }
        let name = String(cString: namePtr)

        if name == "duration", prop.format == MPV_FORMAT_DOUBLE {
            let newDur: Double = prop.data?.load(as: Double.self) ?? 0
            if newDur > 0 {
                Task { @MainActor in
                    NowPlaying.shared.duration = newDur
                    self.setNowPlayingMetadata()
                }
            }
        }
    }

    nonisolated private func handleEndFile(_ event: UnsafeMutablePointer<mpv_event>) {
        guard let data = event.pointee.data else { return }
        let endFile = data.load(as: mpv_event_end_file.self)
        let reason = endFile.reason
        let isEof = reason == MPV_END_FILE_REASON_EOF
        let isError = reason == MPV_END_FILE_REASON_ERROR
        // A stream that fails before FILE_LOADED only has a pending id.
        let stoppedVideoId = isError ? (self.pendingVideoId ?? self.currentVideoId) : self.currentVideoId
        Task { @MainActor [weak self] in
            guard let self else { return }
            let videoId = stoppedVideoId
            Log.player.debug(
                "TRANSITION END_FILE reason=\(reason.rawValue) isEof=\(isEof) isError=\(isError) stoppedVideoId=\(videoId ?? "nil")"
            )
            self.fileEnded(videoId: videoId, isEof: isEof, isError: isError)
        }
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

// MARK: - Audio session / interruption handling

extension PlayerController {
    /// An idle spare deck closed its audio output, and mpv's iOS output
    /// deactivates the audio session when it closes, which stops the playing
    /// deck's output too. Reactivate the session and restart that output.
    func restoreAudioOutput() {
        Log.player.notice("Spare deck went idle; restoring audio output")
        assertAudioSession()
        guard desiredPlaying else { return }
        withMpv { mpv in
            mpv_set_property_string(mpv, "pause", "yes")
            mpv_set_property_string(mpv, "pause", "no")
        }
    }

    func assertAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            if session.category != .playback || session.mode != .default {
                try session.setCategory(.playback, mode: .default, policy: .longFormAudio)
            }
            try session.setActive(true)
        } catch {
            Log.player.error("Failed to assert audio session: \(error)")
        }
    }

    private func observeInterruptions() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleInterruption),
            name: AVAudioSession.interruptionNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleRouteChange),
            name: AVAudioSession.routeChangeNotification,
            object: nil
        )
    }

    @objc private func handleInterruption(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }

        switch type {
        case .began:
            Log.player.info("AUDIO_INTERRUPTION began")
            let wasPlaying = desiredPlaying || playState.value == .playing
            wasPlayingBeforeInterruption = wasPlaying
            if playState.value == .playing {
                Task { @MainActor in
                    self.setPaused(true)
                    self.desiredPlaying = wasPlaying
                    // After `setPaused`, which clears it.
                    self.wasPlayingBeforeInterruption = wasPlaying
                }
            }
        case .ended:
            Log.player.info("AUDIO_INTERRUPTION ended")
            // Whatever iOS suggests, a song the user had paused stays paused.
            Task { @MainActor in
                guard self.wasPlayingBeforeInterruption else { return }
                self.assertAudioSession()
                if self.playState.value != .playing {
                    self.setPaused(false)
                }
                self.wasPlayingBeforeInterruption = false
            }
        @unknown default:
            break
        }
    }

    private func observeAudioSessionReset() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioSessionReset),
            name: AVAudioSession.mediaServicesWereResetNotification,
            object: nil
        )
    }

    @objc private func handleAudioSessionReset() {
        Log.player.notice("AUDIO_SESSION reset")
        Task { @MainActor in
            self.assertAudioSession()
            self.setNowPlayingMetadata()
            if self.desiredPlaying, self.playState.value != .playing {
                self.setPaused(false)
            }
        }
    }

    @objc nonisolated private func handleRouteChange(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else { return }

        Log.player.info("ROUTE_CHANGE reason=\(reason.rawValue)")
        // iOS posts route changes off the main thread; read playState on main.
        guard reason == .oldDeviceUnavailable else { return }
        Task { @MainActor in
            // Unplugging headphones doesn't concern the Cast device.
            if self.playState.value == .playing, !CastController.shared.isCasting { self.togglePlayPause() }
        }
    }
}

// MARK: - Now Playing info / lock-screen

extension PlayerController {
    func clearNowPlayingMetadata() {
        nowPlayingInfo.removeAll()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func setNowPlayingMetadata() {
        // Activating the session while paused would interrupt other apps' audio.
        if desiredPlaying { assertAudioSession() }
        let np = NowPlaying.shared
        let live = playbackProgress()
        let liveDur = live?.dur ?? 0
        let duration = liveDur > 0 ? liveDur : np.duration
        if duration > 0 { np.duration = duration }
        let livePos = live?.pos ?? 0
        let elapsed = livePos > 0 ? livePos : np.currentTime

        nowPlayingInfo = Self.lockScreenInfo(for: np, duration: duration, elapsed: elapsed)
        publishNowPlaying(nowPlayingInfo, isPlaying: np.isPlaying)
        lastProgressPush = (elapsed, Date(), np.queueSongs.count)
        Log.player.info(
            "NOW_PLAYING_PUBLISH title='\(np.title)' artist='\(np.artist)' " +
            "duration=\(duration) rate=\(nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate] ?? 0) " +
            "artwork=\(np.thumbnailUIImage != nil) keys=\(nowPlayingInfo.keys.count)"
        )
        WidgetSync.shared.refresh()
    }

    /// Everything the lock screen and Control Center show for the current song.
    private static func lockScreenInfo(for np: NowPlaying, duration: Double, elapsed: Double) -> [String: Any] {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: np.title,
            MPMediaItemPropertyArtist: np.artist,
            MPMediaItemPropertyAlbumTitle: np.albumTitle,
            MPNowPlayingInfoPropertyPlaybackRate: playbackRate(np),
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackQueueIndex: np.queueIndex,
            MPNowPlayingInfoPropertyPlaybackQueueCount: np.queueSongs.count
        ]
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        if let image = np.thumbnailUIImage {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        return info
    }

    private static func playbackRate(_ np: NowPlaying) -> Double {
        np.isPlaying ? PlaybackSpeed.shared.rate : 0
    }

    private func publishNowPlaying(_ info: [String: Any], isPlaying: Bool) {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
    }

    func updateNowPlayingArtwork() {
        let np = NowPlaying.shared
        if let image = np.thumbnailUIImage {
            nowPlayingInfo[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
        WidgetSync.shared.refresh()
    }

    /// `onlyIfDrifted`: the 0.25 s progress timer passes true, so the lock
    /// screen is only updated when its own clock is off by a second or more
    /// (seek, stall, song change) or the queue length changed.
    func updateNowPlayingProgress(onlyIfDrifted: Bool = false) {
        // Pause, seek and the end of the queue land here; the widget shows no progress.
        if !onlyIfDrifted { WidgetSync.shared.refresh() }
        let np = NowPlaying.shared
        // While a song loads, mpv may still report the one before it.
        guard let props = playbackProgress(), props.dur > 0, !np.isLoadingTrack else {
            // Nothing is loaded after the last song, and the lock screen must stop counting.
            if !onlyIfDrifted, !nowPlayingInfo.isEmpty {
                nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate] = Self.playbackRate(np)
                nowPlayingInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime] = np.currentTime
                publishNowPlaying(nowPlayingInfo, isPlaying: np.isPlaying)
            }
            return
        }
        let position = positionAfterPendingSeek(props.pos)

        var info = nowPlayingInfo
        info[MPMediaItemPropertyPlaybackDuration] = props.dur
        // Observation notifies on every write, even of an equal value.
        if np.duration != props.dur { np.duration = props.dur }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
        np.currentTime = position
        lastProgress = (position, Date())
        info[MPNowPlayingInfoPropertyPlaybackRate] = Self.playbackRate(np)
        info[MPNowPlayingInfoPropertyPlaybackQueueIndex] = np.queueIndex
        info[MPNowPlayingInfoPropertyPlaybackQueueCount] = np.queueSongs.count
        nowPlayingInfo = info
        let now = Date()
        if onlyIfDrifted, lockScreenClockHolds(position: position, at: now, np: np) { return }
        lastProgressPush = (position, now, np.queueSongs.count)
        publishNowPlaying(info, isPlaying: np.isPlaying)
    }

    /// Length and position of the song playing: on the Cast device while casting, otherwise in mpv.
    private func playbackProgress() -> (dur: Double, pos: Double)? {
        let cast = CastController.shared
        if cast.isCasting {
            // Until the device has the current song, its numbers belong to the one before.
            guard cast.remoteVideoId == NowPlaying.shared.videoId else { return nil }
            let progress = cast.position()
            return (progress.dur, progress.pos)
        }
        return withMpv { mpv in
            var dur = Double(0)
            mpv_get_property(mpv, "duration", MPV_FORMAT_DOUBLE, &dur)
            var pos = Double(0)
            mpv_get_property(mpv, "time-pos", MPV_FORMAT_DOUBLE, &pos)
            return (dur, pos)
        }
    }

    /// The seek target until mpv gets within a second of it or the seek times out.
    private func positionAfterPendingSeek(_ position: Double) -> Double {
        guard let seek = pendingSeek else { return position }
        if abs(position - seek.target) > 1, Date() < seek.deadline { return seek.target }
        pendingSeek = nil
        return position
    }

    /// True when the lock screen's own clock is still within a second of `position` and the queue length is unchanged.
    private func lockScreenClockHolds(position: Double, at now: Date, np: NowPlaying) -> Bool {
        guard np.isPlaying, let last = lastProgressPush, last.queueCount == np.queueSongs.count else { return false }
        return abs(position - last.position - now.timeIntervalSince(last.at) * PlaybackSpeed.shared.rate) < 1
    }
}

// MARK: - Remote commands

extension PlayerController {
    nonisolated static func registerRemoteControlSupport() {
        MainActor.assumeIsolated {
            UIApplication.shared.beginReceivingRemoteControlEvents()
            Log.player.info("REMOTE_COMMANDS launch-time beginReceivingRemoteControlEvents")
        }
    }

    fileprivate func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        Self.handle(center.playCommand, "play") { [weak self] in self?.setPaused(false) }
        Self.handle(center.pauseCommand, "pause") { [weak self] in self?.setPaused(true) }
        Self.handle(center.togglePlayPauseCommand, "togglePlayPause") { [weak self] in self?.togglePlayPause() }
        Self.handle(center.nextTrackCommand, "next") { NowPlaying.shared.playNext() }
        Self.handle(center.previousTrackCommand, "previous") { NowPlaying.shared.restartOrPlayPrevious() }

        center.changePlaybackPositionCommand.removeTarget(nil)
        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = event.positionTime
            Log.player.info("REMOTE_COMMAND seek fired to=\(position)")
            Task { @MainActor [weak self] in self?.seek(to: position) }
            return .success
        }
        observeAppLifecycle()
    }

    /// Replaces the command's handler with `action`, run on the main actor.
    private static func handle(_ command: MPRemoteCommand, _ name: String, action: @escaping @MainActor () -> Void) {
        command.removeTarget(nil)
        command.isEnabled = true
        command.addTarget { _ in
            Log.player.info("REMOTE_COMMAND \(name) fired")
            Task { @MainActor in action() }
            return .success
        }
    }

    /// Keeps the lock screen and the audio session current across background and foreground.
    private func observeAppLifecycle() {
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                // Keep the audio session alive while the screen is locked so
                // auto-advance can keep playing without user interaction.
                if self.desiredPlaying {
                    self.assertAudioSession()
                }
                self.setNowPlayingMetadata()
                self.updateNowPlayingProgress()
            }
            for delaySeconds in [0.6, 3] as [Double] {
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(delaySeconds * 1_000_000_000))
                    guard let self, UIApplication.shared.applicationState != .active else { return }
                    self.setNowPlayingMetadata()
                    self.updateNowPlayingProgress()
                }
            }
        }

        NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.assertAudioSession()
                self.updateNowPlayingProgress()
            }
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
