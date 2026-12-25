//
//  NowPlaying.swift
//  Trop
//
//  Created by 686udjie on 2/07/2026.
//

import Combine
import Foundation
import Observation
import Nuke
import SwiftUI

@Observable
@MainActor
final class NowPlaying {
    static let shared = NowPlaying()

    var title = ""
    var artist = ""
    var albumTitle = ""
    var videoId: String?
    var artists: [YTArtist] = []
    /// True when the song changed through a crossfade or AutoMix: the player
    /// dissolves the old cover into the new one instead of sliding.
    var coverDissolves = false
    /// The progress timer runs only while playing; pause and seek publish the
    /// position themselves.
    var isPlaying = false {
        didSet {
            guard isPlaying != oldValue else { return }
            if isPlaying { startTimer() } else { stopTimer() }
        }
    }
    /// True from the moment a song is requested until its audio is loaded.
    var isLoadingTrack = false
    /// The full player's Radio Bloom animation follows this.
    var radioBloom = RadioBloomEvent()
    var currentTime: TimeInterval = 0
    var duration: TimeInterval = 0
    var progress: Float {
        duration > 0 ? Float(currentTime / duration) : 0
    }
    var thumbnailImage: Image?
    var thumbnailUIImage: UIImage?
    /// The song `thumbnailUIImage` belongs to; it lags behind `videoId` while the new cover loads.
    var thumbnailVideoId: String?
    var thumbnailVersion = 0
    var dominantColors: [Color] = [Color(red: 0.15, green: 0.15, blue: 0.2), Color(red: 0.05, green: 0.05, blue: 0.08)]

    var accentColor: Color? {
        guard videoId != nil, let primary = dominantColors.first else { return nil }
        return primary
    }

    var queueSongs: [SongItem] = [] {
        didSet { queueNeedsSave = true }
    }
    /// The encoded queue is rewritten only after the songs change, not on
    /// every index move.
    @ObservationIgnored private var queueNeedsSave = true
    var queueIndex = 0
    private var playNextEnd: Int?
    /// The queue came from a radio, so Infinite Radio keeps it going.
    private(set) var isRadio = false
    /// More songs are on their way to the queue's end.
    private(set) var isExtendingQueue = false

    var isShuffleOn = false
    var isRepeatOn = false

    var musicVideoType: String?

    private var originalQueue: [SongItem]?
    private var originalIndex: Int = 0

    /// The queue order rules live in `PlayQueue`. The fields stay separate stored
    /// properties so views observe each one; unchanged values aren't written back.
    var queue: PlayQueue {
        get { PlayQueue(songs: queueSongs, index: queueIndex, playNextEnd: playNextEnd, original: originalQueue) }
        set {
            if newValue.songs != queueSongs { queueSongs = newValue.songs }
            if newValue.index != queueIndex { queueIndex = newValue.index }
            if newValue.playNextEnd != playNextEnd { playNextEnd = newValue.playNextEnd }
            if newValue.original != originalQueue { originalQueue = newValue.original }
        }
    }

    var hasNext: Bool { nextIndex != nil }

    var hasPrevious: Bool { previousIndex != nil }

    /// The songs Next and Previous go to. Offline they pass over the ones that aren't downloaded.
    /// Next also passes over blocked songs.
    private var nextIndex: Int? {
        PlayQueue.playableIndex(in: queueSongs, after: queueIndex, step: 1) { $0.isPlayable && !BlockList.shared.blocks($0) }
    }

    private var previousIndex: Int? {
        PlayQueue.playableIndex(in: queueSongs, after: queueIndex, step: -1) { $0.isPlayable }
    }

    /// The current song and its queue neighbours, the pages the track swipe slides between.
    var currentSong: SongItem? {
        queueSongs.indices.contains(queueIndex) ? queueSongs[queueIndex] : nil
    }

    var previousSong: SongItem? {
        previousIndex.map { queueSongs[$0] }
    }

    var nextSong: SongItem? {
        nextIndex.map { queueSongs[$0] }
    }

    var isBarPresented: Bool {
        videoId != nil
    }

    var timer: Timer?
    var lastManualSkipTime: Date?
    private var isResolvingNext = false
    /// Timestamps of the last mid-play failure per videoId, to bound retries.
    private var lastFailureAt: [String: Date] = [:]
    /// Songs that failed to start one after the other.
    private var failuresInARow = 0
    /// Position the progress timer last saw move, and since when it stands still.
    var stallWatch: (position: TimeInterval, since: Date)?
    /// Seconds a playing song may stand still before its stream is reloaded.
    static let stallTimeout: TimeInterval = 8

    var lastLoadedVideoId: String?
    @ObservationIgnored var artworkRequest = 0

    private static let queueKey = "nowPlaying.queue"
    private static let queueIndexKey = "nowPlaying.queueIndex"
    private static let playNextEndKey = "nowPlaying.playNextEnd"
    private static let isRadioKey = "nowPlaying.isRadio"
    private static let shuffleKey = "nowPlaying.shuffle"
    private static let repeatKey = "nowPlaying.repeat"

    private init() {
        restoreQueueIfNeeded()
    }

    deinit {
        Task { @MainActor [weak self] in self?.stopTimer() }
    }

    // MARK: - Persistent queue

    private func restoreQueueIfNeeded() {
        guard SettingsStore.shared.persistQueue,
              let data = UserDefaults.standard.data(forKey: Self.queueKey),
              let songs = try? JSONDecoder().decode([SongItem].self, from: data),
              !songs.isEmpty else { return }
        let defaults = UserDefaults.standard
        // integer(forKey:) returns 0 even when the key is missing, so read it as an object.
        queue = .restored(
            songs,
            index: defaults.object(forKey: Self.queueIndexKey) as? Int,
            playNextEnd: defaults.object(forKey: Self.playNextEndKey) as? Int
        )
        isRadio = defaults.bool(forKey: Self.isRadioKey)
        isShuffleOn = UserDefaults.standard.bool(forKey: Self.shuffleKey)
        isRepeatOn = UserDefaults.standard.bool(forKey: Self.repeatKey)
        // Shows the song in the mini player, where Play loads it. After `init`: the services this wakes read `shared`.
        // ponytail: the song starts over; save its position too if people miss it.
        Task {
            guard videoId == nil, let currentSong else { return }
            update(with: currentSong)
        }
    }

    func persistQueueState() {
        // Removing saves nothing, so Incognito allows it: a profile switch relies on it.
        if queueSongs.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.playNextEndKey)
            UserDefaults.standard.removeObject(forKey: Self.queueKey)
            UserDefaults.standard.removeObject(forKey: Self.queueIndexKey)
            UserDefaults.standard.removeObject(forKey: Self.isRadioKey)
            UserDefaults.standard.removeObject(forKey: Self.shuffleKey)
            UserDefaults.standard.removeObject(forKey: Self.repeatKey)
            return
        }
        guard SettingsStore.shared.persistQueue, !SettingsStore.shared.isIncognito else { return }
        if queueNeedsSave, let data = try? JSONEncoder().encode(queueSongs) {
            UserDefaults.standard.set(data, forKey: Self.queueKey)
            queueNeedsSave = false
        }
        UserDefaults.standard.set(playNextEnd, forKey: Self.playNextEndKey)
        UserDefaults.standard.set(queueIndex, forKey: Self.queueIndexKey)
        UserDefaults.standard.set(isRadio, forKey: Self.isRadioKey)
        UserDefaults.standard.set(isShuffleOn, forKey: Self.shuffleKey)
        UserDefaults.standard.set(isRepeatOn, forKey: Self.repeatKey)
    }

    /// `unshuffled` turns shuffle on: it is the order that comes back when shuffle goes off.
    func setQueue(_ songs: [SongItem], startIndex: Int, isRadio: Bool = false, unshuffled: [SongItem]? = nil) {
        queue.set(songs, startIndex: startIndex)
        queue.original = unshuffled
        self.isRadio = isRadio
        SettingsStore.shared.isSleeping = false
        isShuffleOn = unshuffled != nil
        persistQueueState()
    }

    /// Appends to the manually requested next songs, ahead of the regular queue.
    func enqueueNext(_ song: SongItem) {
        queue.enqueueNext(song)
        persistQueueState()
    }

    /// Adds songs at the end of the queue, and of the unshuffled order too.
    func appendToQueue(_ songs: [SongItem]) {
        queue.append(songs)
        persistQueueState()
    }

    /// Infinite Radio: adds songs once only `PlayQueue.radioTail` are left.
    private func extendRadioIfEnding() {
        guard isRadio, SettingsStore.shared.infiniteRadio, queue.isRadioEnding, !isExtendingQueue else { return }
        Task { await extendQueue() }
    }

    /// Adds songs similar to the queue's last one. False when none could be added.
    @discardableResult
    func extendQueue() async -> Bool {
        guard !isExtendingQueue else { return false }
        isExtendingQueue = true
        defer { isExtendingQueue = false }
        // The last song's radio can hold only songs already queued; then the playing one's is tried.
        // YouTube has no radio for a song from Files.
        let seeds = [queueSongs.last, currentSong].compactMap { $0?.videoId }.filter { !LocalSong.isLocal($0) }
        for seed in seeds {
            let last = queueSongs.last?.videoId
            guard let radio = try? await PersonalizationService.shared.fetchRadio(videoId: seed, options: RadioOptions(limit: 50)) else { continue }
            // The queue changed while the radio loaded.
            guard queueSongs.last?.videoId == last else { return false }
            let added = queue.newSongs(in: radio.songs)
            guard !added.isEmpty else { continue }
            appendToQueue(added)
            return true
        }
        return false
    }

    /// Keeps manual additions when an in-flight radio request completes.
    func replaceWithRadio(_ songs: [SongItem], currentIndex: Int) {
        queue.replaceWithRadio(songs, currentIndex: currentIndex)
        isRadio = true
        isShuffleOn = false
        persistQueueState()
        extendRadioIfEnding()
    }

    /// Moves to a queue entry the user picked.
    func moveQueueIndex(to index: Int) {
        queue.move(to: index)
    }

    func removeQueueSong(at index: Int) {
        queue.remove(at: index)
    }

    /// Ensures `queueIndex` points at a valid entry
    func repairQueueIndex() {
        if queueSongs.isEmpty {
            queueIndex = 0
            return
        }
        if let videoId, let idx = queueSongs.firstIndex(where: { $0.videoId == videoId }) {
            queueIndex = idx
        } else {
            queueIndex = min(max(queueIndex, 0), queueSongs.count - 1)
        }
    }

    func upcomingSongs(prefixLimit: Int? = nil) -> [SongItem] {
        let next = queueIndex + 1
        guard queueSongs.indices.contains(next) else { return [] }
        let rest = Array(queueSongs[next...])
        guard let prefixLimit else { return rest }
        return Array(rest.prefix(prefixLimit))
    }

    /// Shuffles upcoming songs, keeping the current one; tapping again re-shuffles.
    func shuffleQueue() {
        playNextEnd = nil
        guard queueSongs.count > 1 else {
            isShuffleOn = true
            return
        }
        if originalQueue == nil {
            originalQueue = queueSongs
            originalIndex = queueIndex
        }
        let prefix = queueIndex > 0 ? Array(queueSongs[0..<queueIndex]) : []
        let current = queueSongs[queueIndex]
        var rest = queueIndex + 1 < queueSongs.count ? Array(queueSongs[(queueIndex + 1)...]) : []
        rest.shuffle()
        queueSongs = prefix + [current] + rest
        queueIndex = prefix.count
        isShuffleOn = true
        persistQueueState()
    }

    /// Restore the original (unshuffled) queue order.
    func disableShuffle() {
        let pending = queue.pendingPlayNext
        playNextEnd = nil
        guard queueSongs.indices.contains(queueIndex) else { return }
        if let orig = originalQueue {
            let currentVideoId = queueSongs[queueIndex].videoId
            queueSongs = orig
            // The shuffled index is meaningless against the original array
            // (radio appends, deletes and reorders change lengths).
            let restored = orig.firstIndex(where: { $0.videoId == currentVideoId }) ?? queueIndex
            queueIndex = min(restored, max(orig.count - 1, 0))
            queue.reinsertPlayNext(pending)
        }
        originalQueue = nil
        isShuffleOn = false
        persistQueueState()
    }

    func moveQueueSongs(from source: IndexSet, to destination: Int) {
        guard !source.isEmpty, queueSongs.indices.contains(source.first ?? -1) else { return }
        playNextEnd = nil
        queueSongs.move(fromOffsets: source, toOffset: destination)
        repairQueueIndex()
        persistQueueState()
    }

    /// Puts another version of the current song in its place: its video, or a video's song.
    /// It goes on from the same time when both are as long, and starts over otherwise.
    /// A paused song stays paused.
    func replaceCurrent(with other: SongItem) {
        guard let current = currentSong, !isResolvingNext else { return }
        let isAsLong = other.duration > 0 && abs(duration - TimeInterval(other.duration)) <= Self.sameLengthTolerance
        queueSongs[queueIndex] = other
        if let index = originalQueue?.firstIndex(where: { $0.videoId == current.videoId }) {
            originalQueue?[index] = other
        }
        PlayerController.shared.resumeOnLoad(videoId: other.videoId, at: isAsLong ? currentTime : 0)
        playCurrentSong(logContext: "replaceCurrent", startsPaused: PlayerController.shared.isPaused)
    }

    /// Seconds two versions can differ by and still be as long.
    private static let sameLengthTolerance: TimeInterval = 2

    func repeatCurrent() {
        guard queueSongs.indices.contains(queueIndex) else { return }
        playCurrentSong(logContext: "repeatCurrent")
    }

    func playNext(automatic: Bool = false) {
        guard let next = nextIndex, !isResolvingNext else { return }
        if !automatic {
            lastManualSkipTime = Date()
            _ = SwitchFade.shared.pick(queueSongs[next].videoId)
        }
        queueIndex = next
        playCurrentSong(logContext: "playNext", skipsOnFailure: automatic)
    }

    /// Moves to the next song after `Crossfade` already started it on the
    /// other deck: updates the screen and queue without loading anything.
    func advanceForCrossfade(to videoId: String) {
        // Songs may have been added in front of it in the moment before the decks swapped.
        guard let index = queueSongs.indices.first(where: { $0 > queueIndex && queueSongs[$0].videoId == videoId }) else { return }
        queueIndex = index
        update(with: queueSongs[queueIndex])
        // After `update`, which clears it: only a mixed transition dissolves the cover.
        coverDissolves = true
        isPlaying = true
        persistQueueState()
    }

    /// "Previous" restarts the song once it has played 5 seconds, or when there's no song before it.
    static func previousRestarts(at time: TimeInterval, hasPrevious: Bool) -> Bool {
        time > 5 || !hasPrevious
    }

    var previousRestarts: Bool { Self.previousRestarts(at: currentTime, hasPrevious: hasPrevious) }

    /// The previous button, lock screen and remote control.
    func restartOrPlayPrevious() {
        if previousRestarts { PlayerController.shared.seek(to: 0) } else { playPrevious() }
    }

    /// The Cast device moved on to its queued song: shows it without loading it again.
    func followCast(to videoId: String) {
        let next = nextIndex.flatMap { queueSongs[$0].videoId == videoId ? $0 : nil }
        guard let index = next ?? queueSongs.firstIndex(where: { $0.videoId == videoId }) else { return }
        queueIndex = index
        update(with: queueSongs[index])
        persistQueueState()
        PlayerController.shared.setNowPlayingMetadata()
        Task {
            await PlaybackStateService.shared.stopTracking()
            await PlaybackStateService.shared.startTracking(videoId: videoId)
            await PlaybackStateService.shared.setPlaying(PlayerController.shared.desiredPlaying)
        }
    }

    func playPrevious() {
        guard let previous = previousIndex, !isResolvingNext else { return }
        lastManualSkipTime = Date()
        playNextEnd = nil
        _ = SwitchFade.shared.pick(queueSongs[previous].videoId)
        queueIndex = previous
        playCurrentSong(logContext: "playPrevious")
    }

    /// Starts the song at `queueIndex`: pushes metadata, persists the queue,
    /// and resolves the stream, clearing `isResolvingNext` afterwards.
    /// Shared by repeatCurrent/playNext/playPrevious and QueueView playback.
    func playCurrentSong(
        logContext: String,
        manageResolvingFlag: Bool = true,
        skipsOnFailure: Bool = false,
        startsPaused: Bool = false,
        afterResolve: (() -> Void)? = nil
    ) {
        guard queueSongs.indices.contains(queueIndex) else { return }
        if manageResolvingFlag {
            isResolvingNext = true
        }
        let song = queueSongs[queueIndex]
        update(with: song)
        persistQueueState()
        Task {
            var outcome: (skipAfter: Error?, isPaused: Bool) = (nil, false)
            do {
                try await PlaybackManager.shared.resolveAndPlay(videoId: song.videoId, startsPaused: startsPaused)
            } catch {
                Log.nowPlaying.error("\(logContext) failed: \(error)")
                outcome = stopAfterFailure(of: song.videoId, error: error, skipsOnFailure: skipsOnFailure)
            }
            if manageResolvingFlag {
                isResolvingNext = false
            }
            if let failure = outcome.skipAfter { skipFailedSong(after: failure, isPaused: outcome.isPaused) }
            afterResolve?()
        }
    }

    /// The player has the song's audio. A link alone isn't enough: YouTube can still refuse it.
    func songLoaded() {
        isLoadingTrack = false
        failuresInARow = 0
    }

    /// Stops a song that failed to start while it is still the current one. Returns the error
    /// to skip past (none for a cancellation, or a single failure that may be retried) and
    /// whether the song was meant to stay paused.
    private func stopAfterFailure(of videoId: String, error: Error, skipsOnFailure: Bool) -> (skipAfter: Error?, isPaused: Bool) {
        guard self.videoId == videoId else { return (nil, false) }
        // Stopping clears it.
        let isPaused = PlayerController.shared.pausedWhileLoading
        // The previous song's audio must not go on under this title. Play tries again.
        PlayerController.shared.stop()
        // One bad song doesn't end the queue.
        let skips = !error.isCancellation && (skipsOnFailure || error is URLError)
        return (skips ? error : nil, isPaused)
    }

    /// Moves past a song that couldn't play. After a network error, or several failures
    /// in a row, only a downloaded song can follow: the others would fail too.
    /// Nothing follows a paused song, because the next one would play.
    func skipFailedSong(after error: Error?, isPaused: Bool = false) {
        // The device that sent this song here still plays it.
        if let currentSong, Devices.shared.arrivalFailed(currentSong.videoId) { return }
        guard !isPaused else {
            // Play tries again.
            PlayerController.shared.stop()
            return
        }
        failuresInARow += 1
        let needsDownload = error is URLError || failuresInARow >= Self.maxFailuresInARow
        let next = PlayQueue.playableIndex(in: queueSongs, after: queueIndex, step: 1) {
            $0.isPlayable && !BlockList.shared.blocks($0) && (!needsDownload || DownloadManager.shared.downloadedIds.contains($0.videoId))
        }
        guard let next, !isResolvingNext else { return }
        queueIndex = next
        playCurrentSong(logContext: "skipFailedSong", skipsOnFailure: true)
    }

    func update(title: String, artist: String?, videoId: String, album: String? = nil, artists: [YTArtist] = [], thumbnailUrl: String? = nil) {
        coverDissolves = false
        self.title = title
        self.artists = artists
        self.artist = cleanArtist(artist ?? "")
        self.albumTitle = album ?? ""
        self.currentTime = 0
        self.duration = 0
        self.videoId = videoId
        self.musicVideoType = nil
        if isPlaying { startTimer() }
        loadThumbnail(videoId: videoId, thumbnailUrl: thumbnailUrl)
        preloadNextTrack()
        extendRadioIfEnding()
    }

    /// Convenience pushing a `SongItem`'s metadata into the player state.
    func update(with song: SongItem) {
        update(
            title: song.title,
            artist: song.artists.map(\.name).joined(separator: ", "),
            videoId: song.videoId,
            album: song.album,
            artists: song.artists,
            thumbnailUrl: song.thumbnailUrl
        )
        // Known before the stream resolves, so the play button shows a
        // podcast's microphone from the first frame.
        musicVideoType = song.musicVideoType
    }

    /// Pre-warms artwork for the previous and upcoming songs so swiping the
    /// mini player bar or the full player's cover shows their art instantly.
    func preloadNeighborArtwork() {
        var urls = upcomingSongs(prefixLimit: 3)
            .compactMap(\.thumbnailUrl)
            .compactMap { URL(string: ArtworkURLs.highRes($0) ?? $0) }
        let neighborIds = queueSongs.indices.compactMap { index -> String? in
            guard index == queueIndex - 1 || (index > queueIndex && index <= queueIndex + 3),
                  !LocalSong.isLocal(queueSongs[index].videoId) else { return nil }
            return queueSongs[index].videoId
        }
        urls.append(contentsOf: neighborIds.compactMap { URL(string: Self.artworkURL(for: $0)) })
        // The previous song's cover, which the mini player shows beside the current one.
        if queueSongs.indices.contains(queueIndex - 1),
           let previous = queueSongs[queueIndex - 1].thumbnailUrl,
           let url = URL(string: ArtworkURLs.highRes(previous) ?? previous) {
            urls.append(url)
        }
        urls.forEach(ArtworkLoader.warm)
    }

    /// Artist string from `artists`, falling back to `artist`.
    var displayArtist: String {
        let fromArray = artistDisplayString(from: artists)
        if !fromArray.isEmpty { return fromArray }
        return artist
    }

    func stopped(videoId: String?, isEof: Bool = true) {
        guard self.videoId == videoId else { return }
        if let skipTime = lastManualSkipTime, Date().timeIntervalSince(skipTime) < 2, isResolvingNext {
            return
        }
        guard isEof else {
            recoverFromPlaybackFailure(videoId: videoId)
            return
        }
        currentTime = duration
        // The device that sent this song here still plays it, so no other one may follow.
        if let videoId, Devices.shared.arrivalFailed(videoId, "The song ended first.") { return }
        if let videoId { markEpisodePlayed(videoId) }
        playAfterEnd(of: videoId)
    }

    /// Long plays and podcast episodes remember that they were heard to the end.
    private func markEpisodePlayed(_ videoId: String) {
        guard duration >= 600 || musicVideoType == "MUSIC_VIDEO_TYPE_PODCAST_EPISODE" else { return }
        Task { await EpisodePlaybackStore.shared.markPlayed(videoId: videoId) }
    }

    /// What follows a finished song: the sleep timer, repeat, the queue, a similar song or nothing.
    private func playAfterEnd(of videoId: String?) {
        if SleepTimer.shared.stopsAtSongEnd {
            SleepTimer.shared.finishAtSongEnd()
            pauseAfterLastSong()
            return
        }
        if isRepeatOn {
            repeatCurrent()
            return
        }
        if hasNext {
            playNext(automatic: true)
        } else if SettingsStore.shared.autoplaySimilar, let endedVideoId = videoId {
            autoplaySimilar(from: endedVideoId)
        } else {
            pauseAfterLastSong()
        }
    }

    /// Pauses but keeps the last song shown in the player: end of queue, or the
    /// sleep timer set to stop at the end of the song.
    private func pauseAfterLastSong() {
        PlayerController.shared.desiredPlaying = false
        isPlaying = false
        stopTimer()
        PlayerController.shared.updateNowPlayingProgress()
        Task { await PlaybackStateService.shared.stopTracking() }
    }

    /// Stops the song and empties the queue, so nothing carries into another profile.
    func stopAndClear() async {
        PlayerController.shared.stop()
        PlayerController.shared.clearNowPlayingMetadata()
        isPlaying = false
        isLoadingTrack = false
        stopTimer()
        await PlaybackStateService.shared.stopTracking()
        setQueue([], startIndex: 0)
        isRepeatOn = false
        videoId = nil
        title = ""
        artist = ""
        artists = []
        currentTime = 0
        duration = 0
    }

    /// Continues playback with a radio queue built from the last song when the
    /// queue runs out and "Autoplay Similar" is enabled.
    private func autoplaySimilar(from videoId: String) {
        Task {
            do {
                let radio = try await PersonalizationService.shared.fetchRadio(videoId: videoId)
                // The user picked another song while the radio loaded.
                guard self.videoId == videoId else { return }
                // A radio starts with the song it is built from, which just ended.
                let songs = radio.songs.filter { $0.isAvailable && $0.videoId != videoId }
                guard !songs.isEmpty else {
                    isPlaying = false
                    return
                }
                self.setQueue(songs, startIndex: 0, isRadio: true)
                let first = songs[0]
                update(with: first)
                try await PlaybackManager.shared.resolveAndPlay(videoId: first.videoId)
                self.persistQueueState()
            } catch {
                Log.nowPlaying.error("Autoplay similar failed: \(error)")
                isPlaying = false
            }
        }
    }

    /// A stream that died mid-play (not EOF, not a manual skip): drop the
    /// possibly-expired cached URL and re-resolve once. Repeated failures for
    /// the same video are only retried after a cooldown to avoid a loop.
    func recoverFromPlaybackFailure(videoId: String?) {
        guard let videoId else {
            isPlaying = false
            return
        }
        let player = PlayerController.shared
        if let last = lastFailureAt[videoId], Date().timeIntervalSince(last) < 30 {
            isPlaying = false
            skipFailedSong(after: nil, isPaused: !player.desiredPlaying)
            return
        }
        lastFailureAt[videoId] = Date()
        isPlaying = false
        // A song that hasn't loaded yet keeps the position it must start from.
        if player.pendingVideoId != videoId {
            player.resumeOnLoad(videoId: videoId, at: currentTime)
        }
        Log.nowPlaying.notice("Stream failed mid-play, re-resolving \(videoId)")
        Task {
            await PlayerConfigStore.shared.notifyStreamRejection()
            await StreamCache.shared.remove(videoId: videoId)
            do {
                // A pause since it failed still counts.
                try await PlaybackManager.shared.resolveAndPlay(videoId: videoId, startsPaused: !player.desiredPlaying)
                // Success – allow future retries for this video
                _ = await MainActor.run { self.lastFailureAt.removeValue(forKey: videoId) }
            } catch {
                Log.nowPlaying.error("Mid-play recovery failed: \(error)")
                if self.videoId == videoId {
                    isPlaying = false
                    if !error.isCancellation { skipFailedSong(after: error, isPaused: player.pausedWhileLoading) }
                }
            }
        }
    }

    private static let maxFailuresInARow = 3

    func resetDominantColors() {
        SettingsStore.shared.artworkAccent = nil
        dominantColors = [Color(red: 0.15, green: 0.15, blue: 0.2), Color(red: 0.05, green: 0.05, blue: 0.08)]
    }

    private func cleanArtist(_ name: String) -> String {
        cleanArtistDisplay(name)
    }
}

// MARK: - Module-level artist name cleaner

/// Builds a clean, comma-separated artist string from an artist array, dropping
/// names that clean down to empty (junk/blank entries) so no dangling separator
/// is left behind.
func artistDisplayString(from artists: [YTArtist]) -> String {
    artists
        .map { cleanArtistDisplay($0.name) }
        .filter { !$0.isEmpty }
        .joined(separator: ", ")
}

/// Built once: the player reads artist names on every redraw.
private let trailingYearRegex = try? NSRegularExpression(pattern: "\\s*[\\(\\[]\\d{4}[\\)\\]]\\s*$")

private let junkArtistLabels: Set<String> = [
    "song", "video", "track", "music", "podcast", "episode",
    "album", "playlist", "released", "year", "plays", "views",
    "downloads", "listeners", "subscribers", "watchers", "likes"
]

private let junkArtistPatterns: [NSRegularExpression] = [
    // Number optionally followed by K/M/B/T and an optional metric word
    "^[\\d,\\.]+[KMBT]?\\s*(views|downloads|listeners|subscribers|plays|watchers|likes?)?$",
    "^\\d{4}$",              // bare year
    "^[\\d,\\.\\s]+[KMBT]?$" // purely numeric / abbreviated counts
].compactMap { try? NSRegularExpression(pattern: $0, options: .caseInsensitive) }

func cleanArtistDisplay(_ name: String) -> String {
    var tempName = name

    // Strip " - Topic"
    for suffix in [" - Topic", " - topic", " - TOPIC"] where tempName.lowercased().hasSuffix(suffix.lowercased()) {
        tempName = String(tempName.dropLast(suffix.count))
    }

    // Strip trailing year "(2025)" / "[2025]"
    if let r = trailingYearRegex {
        tempName = r.stringByReplacingMatches(
            in: tempName,
            range: NSRange(tempName.startIndex..., in: tempName),
            withTemplate: ""
        )
    }

    // Split on commas, ampersands, and bullet separators (•, ·, |) then drop junk segments
    let separatorSet = CharacterSet(charactersIn: ",&•·|")
    let parts = tempName
        .components(separatedBy: separatorSet)
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }

    let cleanParts = parts.filter { !_isJunkArtistSegment($0) }
    if cleanParts.isEmpty {
        return ""
    }
    return cleanParts.joined(separator: ", ")
}

private func _isJunkArtistSegment(_ segment: String) -> Bool {
    let lower = segment.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if lower.isEmpty || lower == "•" || lower == "·" { return true }

    if junkArtistLabels.contains(lower) { return true }

    let range = NSRange(lower.startIndex..., in: lower)
    return junkArtistPatterns.contains { $0.firstMatch(in: lower, range: range) != nil }
}
