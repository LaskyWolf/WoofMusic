//
//  PlaybackManager.swift
//  Trop
//
//  Created by 686udjie on 29/06/2026.
//

import Foundation

/// Resolves streams and hands off to PlayerController, trying the client fallback chain.
actor PlaybackManager {
    static let shared = PlaybackManager()

    private var inflightResolutions: [String: Task<PlaybackResult, Error>] = [:]

    nonisolated func resolutionKey(videoId: String, forDownload: Bool) -> String {
        forDownload ? "\(videoId):download" : videoId
    }

    private init() {}

    /// Resolve a video and start playback. Returns the result used, or throws.
    /// `NowPlaying.isLoadingTrack` stays on until mpv reports the file loaded.
    /// With `startsPaused` the song loads and waits for Play.
    /// On the main actor, like its callers: no pause can come between their check and this, and be lost.
    @MainActor
    @discardableResult
    func resolveAndPlay(videoId: String, startsPaused: Bool = false) async throws -> PlaybackResult {
        NowPlaying.shared.isLoadingTrack = true
        PlayerController.shared.pausedWhileLoading = startsPaused
        do {
            return try await resolveAndPlayUnflagged(videoId: videoId)
        } catch {
            NowPlaying.shared.isLoadingTrack = false
            throw error
        }
    }

    private func resolveAndPlayUnflagged(videoId: String) async throws -> PlaybackResult {
        if let localPath = await DownloadManager.shared.localURL(for: videoId) {
            return await playDownloaded(localPath, videoId: videoId)
        }

        // Its file is missing, and YouTube doesn't have the song.
        guard !LocalSong.isLocal(videoId) else { throw LocalSong.NotOnYouTube() }

        if let cached = await Self.cachedStream(videoId) {
            await playCached(cached, videoId: videoId)
            return cached
        }

        // A preload of this song is already resolving: play its result instead
        // of resolving twice. If it fails, the play resolves on its own below.
        if let preload = inflightResolutions[videoId], let result = try? await preload.value {
            await playNetworkResult(result, videoId: videoId)
            return result
        }

        // Own key: a resolve-only preload of the same id must not swallow the play.
        let key = "\(videoId):play"
        if let existing = inflightResolutions[key] {
            return try await existing.value
        }

        let task = Task { [self] in
            try await resolveAndPlayFromNetwork(videoId: videoId)
        }
        inflightResolutions[key] = task
        defer { clearInflight(key: key) }
        return try await task.value
    }

    /// Plays the downloaded file, with the queue's song for its title and artwork.
    private func playDownloaded(_ localPath: URL, videoId: String) async -> PlaybackResult {
        let song = await queueSong(for: videoId)
        let artist = song?.artists.map(\.name).joined(separator: ", ")
        if await isStillCurrent(videoId) {
            await PlayerController.shared.play(
                url: localPath.absoluteString,
                title: song?.title,
                artist: artist,
                videoId: videoId,
                duration: song.map { TimeInterval($0.duration) },
                artists: song?.artists ?? [],
                thumbnailUrl: song?.thumbnailUrl
            )
            await publishMusicVideoType(song?.musicVideoType)
        }
        return PlaybackResult(
            streamUrl: localPath.absoluteString,
            itag: 0,
            mimeType: "audio/mp4",
            bitrate: 0,
            audioQuality: "local",
            videoId: videoId,
            title: song?.title,
            author: artist,
            duration: song?.duration,
            expiresInSeconds: Int.max,
            clientName: "local",
            musicVideoType: nil,
            hasVideoContent: false,
            muxedStreamUrl: nil,
            loudnessDb: nil
        )
    }

    /// A stream resolved earlier and still valid. One that SwiftyTube serves from this iPhone (SABR)
    /// can stop early, so it's left to `StreamFallback`, which checks it.
    private static func cachedStream(_ videoId: String) async -> PlaybackResult? {
        guard let cached = await StreamCache.shared.get(videoId: videoId),
              URL(string: cached.streamUrl)?.host != "127.0.0.1" else { return nil }
        return cached
    }

    /// Plays a stream resolved earlier and still valid.
    private func playCached(_ cached: PlaybackResult, videoId: String) async {
        let queueSong = await queueSong(for: videoId)
        if await isStillCurrent(videoId) {
            await PlayerController.shared.play(
                url: cached.streamUrl,
                title: queueSong?.title ?? cached.title,
                artist: queueSong.flatMap(Self.artistLine) ?? cached.author,
                videoId: videoId,
                duration: cached.duration.flatMap { $0 > 0 ? TimeInterval($0) : nil },
                artists: queueSong?.artists ?? [],
                loudnessDb: cached.loudnessDb,
                thumbnailUrl: queueSong?.thumbnailUrl,
                isLive: cached.isLive
            )
        }
        await publishMusicVideoType(cached.musicVideoType ?? queueSong?.musicVideoType)
    }

    /// Runs the client fallback chain for playback. Only called once per
    /// videoId by `resolveAndPlay`, which owns the in-flight dedup entry.
    private func resolveAndPlayFromNetwork(videoId: String) async throws -> PlaybackResult {
        var request = StreamResolveRequest.playback(videoId: videoId)
        if await isUpload(videoId) { request.chain = ClientFallbackChain.uploads }
        request.options.audioQuality = SettingsStore.shared.audioQuality
        let result = try await StreamFallback.resolveFirstValid(
            request,
            using: InnerTubeClient.tropShared,
            providers: .tropLive
        )
        await playNetworkResult(result, videoId: videoId)
        return result
    }

    /// A slow resolve must not replace a song the user picked after it.
    private func isStillCurrent(_ videoId: String) async -> Bool {
        let current = await MainActor.run { () -> String? in
            let np = NowPlaying.shared
            return np.queueSongs.indices.contains(np.queueIndex) ? np.queueSongs[np.queueIndex].videoId : nil
        }
        // Every play sets the queue first, so an empty one means playback was stopped.
        return current == videoId
    }

    private func playNetworkResult(_ result: PlaybackResult, videoId: String) async {
        guard await isStillCurrent(videoId) else { return }
        let queueSong = await queueSong(for: videoId)
        await PlayerController.shared.play(
            url: result.streamUrl,
            title: queueSong?.title ?? result.title,
            artist: queueSong.flatMap(Self.artistLine) ?? result.author,
            videoId: videoId,
            duration: result.duration.flatMap { $0 > 0 ? TimeInterval($0) : nil },
            artists: queueSong?.artists ?? [],
            loudnessDb: result.loudnessDb,
            thumbnailUrl: queueSong?.thumbnailUrl,
            isLive: result.isLive
        )
        await publishMusicVideoType(result.musicVideoType ?? queueSong?.musicVideoType)
    }

    /// The queue song's artists, nil when it has none. The stream only knows the channel ("Release - Topic").
    private static func artistLine(_ song: SongItem) -> String? {
        song.artists.isEmpty ? nil : song.artists.map(\.name).joined(separator: ", ")
    }

    /// Only the account that uploaded a file can play it, through the signed-in web client.
    private func isUpload(_ videoId: String) async -> Bool {
        if await queueSong(for: videoId)?.musicVideoType == MusicUploads.musicVideoType { return true }
        let saved: SongEntity? = (try? await DatabaseService.shared.fetchOne(SongEntity.self, key: videoId)) ?? nil
        return saved?.isUploaded == true
    }

    private func clearInflight(key: String) {
        inflightResolutions.removeValue(forKey: key)
    }

    /// Queue song for resolve-time metadata (artists, artwork, video type).
    /// One MainActor hop instead of one per field, so the snapshot is
    /// consistent even if the queue changes mid-resolve.
    private func queueSong(for videoId: String) async -> SongItem? {
        await MainActor.run {
            NowPlaying.shared.queueSongs.first { $0.videoId == videoId }
        }
    }

    private func publishMusicVideoType(_ type: String?) async {
        await MainActor.run { NowPlaying.shared.musicVideoType = type }
    }

    /// Stable per-launch session id for PoToken minting.
    static let sessionId: String = UUID().uuidString
    /// Resolve a video without playing. Useful for previews / testing.
    func resolve(videoId: String, preferredFormat: Format? = nil, forDownload: Bool = false) async throws -> PlaybackResult {
        guard !LocalSong.isLocal(videoId) else { throw LocalSong.NotOnYouTube() }
        if !forDownload, let cached = await Self.cachedStream(videoId) {
            return cached
        }

        let key = resolutionKey(videoId: videoId, forDownload: forDownload)
        if let existing = inflightResolutions[key] {
            return try await existing.value
        }

        let task = Task { [self] in
            try await resolveFromNetwork(videoId: videoId, preferredFormat: preferredFormat, forDownload: forDownload)
        }
        inflightResolutions[key] = task
        defer { clearInflight(key: key) }
        return try await task.value
    }

    private func resolveFromNetwork(videoId: String, preferredFormat: Format?, forDownload: Bool) async throws -> PlaybackResult {
        var request = forDownload ? StreamResolveRequest.download(videoId: videoId) : .playback(videoId: videoId)
        if await isUpload(videoId) { request.chain = ClientFallbackChain.uploads }
        request.options.preferredFormat = preferredFormat
        request.options.audioQuality = SettingsStore.shared.audioQuality
        request.options.downloadQuality = SettingsStore.shared.downloadQuality
        return try await StreamFallback.resolveFirstValid(
            request,
            using: InnerTubeClient.tropShared,
            providers: .tropLive
        )
    }
}
