//
//  MusicVideos.swift
//  Trop
//

import AVFoundation
import Observation
import SwiftUI

/// Knows which songs are music videos, and finds the other version of the song in the player:
/// a song's video, or the song a video belongs to.
@MainActor
@Observable
final class MusicVideos {
    static let shared = MusicVideos()

    private static let songType = "MUSIC_VIDEO_TYPE_ATV"
    /// YouTube Music's search filters.
    private static let songFilter = "EgWKAQIIAWoMEA4QChADEAQQCRAF"
    static let videoFilter = "EgWKAQIQAWoMEA4QChADEAQQCRAF"

    private var counterparts: [String: SongItem] = [:]
    /// The types of songs whose row didn't have one, such as saved songs.
    private var types: [String: String] = [:]
    @ObservationIgnored private var searched: Set<String> = []
    /// Off while the cover of a video without a song is preferred.
    private var showsPicture = true

    private init() {}

    private var isAllowed: Bool { !SettingsStore.shared.hideVideos && !Connectivity.shared.isOffline }

    private func videoType(of song: SongItem) -> String? { song.musicVideoType ?? types[song.videoId] }

    private func isVideo(_ song: SongItem) -> Bool {
        videoType(of: song).map { SongItem.videoTypes.contains($0) } ?? song.isMusicVideo
    }

    /// Whether the song is a video, or has one.
    func hasVideo(_ song: SongItem) -> Bool {
        isAllowed && (isVideo(song) || counterparts[song.videoId] != nil)
    }

    /// Whether the player shows this song's video instead of its cover.
    func showsVideo(_ song: SongItem) -> Bool {
        isAllowed && showsPicture && isVideo(song)
    }

    /// Shows or hides the current song's video. A song and its video can be timed differently,
    /// so switching between them also changes the sound.
    func toggle() {
        guard let song = NowPlaying.shared.currentSong else { return }
        if let other = counterparts[song.videoId], showsVideo(song) || !isVideo(song) {
            showsPicture = true
            NowPlaying.shared.replaceCurrent(with: other)
        } else {
            showsPicture.toggle()
        }
    }

    /// Looks up the song's type when its row didn't have one, then its other version.
    func find(for song: SongItem) async {
        let id = song.videoId
        guard isAllowed, !LocalSong.isLocal(id), !searched.contains(id) else { return }
        guard await loadType(of: song) else { return }
        let isVideo = self.isVideo(song)
        // Podcasts and uploads have no other version.
        guard isVideo || videoType(of: song) == Self.songType else { return }
        guard let others = await searchOthers(for: song, isVideo: isVideo) else { return }
        searched.insert(id)
        guard let other = others.first(where: { isMatch($0, of: song, isVideo: isVideo) }) else { return }
        pair(song, with: other)
    }

    /// Reads the song's type when its row didn't have one.
    /// False when YouTube has none, or the task ended while it waited.
    private func loadType(of song: SongItem) async -> Bool {
        guard videoType(of: song) == nil else { return true }
        let response = try? await InnerTubeClient.tropShared.playerResponse(
            videoId: song.videoId, client: .webRemix, as: PlayerResponse.self
        )
        guard !Task.isCancelled, let found = response?.videoDetails?.musicVideoType else { return false }
        types[song.videoId] = found
        return true
    }

    /// The available results of the other kind: songs for a video, videos for a song.
    /// Nil when the search failed or the task ended while it waited.
    private func searchOthers(for song: SongItem, isVideo: Bool) async -> [SongItem]? {
        let query = "\(SongTitle.display(song.title)) \(song.artistNamesDisplay)"
        guard let answer = try? await InnerTubeClient.tropShared.search(
            query: query, params: isVideo ? Self.songFilter : Self.videoFilter, client: .webRemix
        ), !Task.isCancelled else { return nil }
        return SearchParser.parseSearchResults(from: answer).flatMap(\.items).compactMap { item in
            guard case .song(let other) = item, other.isAvailable, other.isMusicVideo != isVideo else { return nil }
            return other
        }
    }

    /// `VideoMatch` takes the song first and the video second.
    private func isMatch(_ other: SongItem, of song: SongItem, isVideo: Bool) -> Bool {
        isVideo
            ? VideoMatch.isSameSong(other.matchTrack, video: song.matchTrack)
            : VideoMatch.isSameSong(song.matchTrack, video: other.matchTrack)
    }

    /// Remembers each version as the other's counterpart.
    private func pair(_ song: SongItem, with found: SongItem) {
        var other = found
        var original = song
        original.musicVideoType = videoType(of: song)
        // It stands in for the song in this queue, so it keeps its place there.
        other.playlistId = song.playlistId
        counterparts[song.videoId] = other
        counterparts[other.videoId] = original
        searched.insert(other.videoId)
    }
}

/// A music video's picture. mpv plays the sound, and the picture follows its time.
@MainActor
@Observable
final class MusicVideoPicture {
    @ObservationIgnored let player: AVPlayer
    private(set) var isReady = false
    private(set) var hasFailed = false
    @ObservationIgnored private var isSeeking = false

    /// The most detail it loads. A cropped picture is enlarged, so it needs more.
    /// Mobile data gets a lighter picture.
    private static let fullHD = CGSize(width: 1920, height: 1080)
    private static let hd = CGSize(width: 1280, height: 720)
    private static let sd = CGSize(width: 854, height: 480)
    /// Seconds apart from the sound: closer than the first is in time, and further
    /// than the second jumps. In between, the picture runs a little faster or slower.
    private static let inTime = 0.04
    private static let maxDrift = 0.7
    private static let maxPausedDrift = 0.1
    private static let maxCorrection = 0.1

    private init(url: URL, isCropped: Bool) {
        let item = AVPlayerItem(url: url)
        item.preferredMaximumResolution = isCropped ? Self.fullHD : Self.hd
        item.preferredMaximumResolutionForExpensiveNetworks = isCropped ? Self.hd : Self.sd
        player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.allowsExternalPlayback = false
        player.audiovisualBackgroundPlaybackPolicy = .pauses
    }

    /// These clients give HLS, which iOS plays by itself.
    static func load(_ videoId: String, isCropped: Bool) async -> MusicVideoPicture? {
        for client in [YouTubeClient.visionOS, .iOS] {
            let response = try? await InnerTubeClient.tropShared.playerResponse(videoId: videoId, client: client, as: PlayerResponse.self)
            guard !Task.isCancelled else { return nil }
            guard let response, response.isPlayable,
                  let url = response.streamingData?.hlsManifestUrl.flatMap(URL.init(string:)) else { continue }
            return MusicVideoPicture(url: url, isCropped: isCropped)
        }
        Log.nowPlaying.notice("No HLS video for \(videoId)")
        return nil
    }

    func follow(_ time: TimeInterval, isPlaying: Bool) {
        guard let item = player.currentItem, item.status == .readyToPlay else {
            if player.currentItem?.status == .failed, !hasFailed { hasFailed = true }
            return
        }
        if !isReady { isReady = true }
        let drift = time - player.currentTime().seconds
        if !isSeeking, abs(drift) > (isPlaying ? Self.maxDrift : Self.maxPausedDrift) {
            seek(to: time)
        }
        guard isPlaying else {
            player.pause()
            return
        }
        setRate(correcting: drift)
    }

    private func seek(to time: TimeInterval) {
        isSeeking = true
        player.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.isSeeking = false }
        }
    }

    /// Runs the picture a little faster or slower until it meets the sound.
    private func setRate(correcting drift: TimeInterval) {
        let correction = abs(drift) < Self.inTime ? 0 : min(max(drift / 2, -Self.maxCorrection), Self.maxCorrection)
        let rate = Float(PlaybackSpeed.shared.rate * (1 + correction))
        if abs(player.rate - rate) > 0.005 { player.rate = rate }
    }
}

/// Covers the song's cover with its music video, once it's ready.
struct MusicVideoView: View {
    let videoId: String
    /// Fills its frame and crops the rest. Otherwise the whole picture shows.
    let fillsFrame: Bool
    /// Off while something covers the video, or the app is in the background.
    let isActive: Bool

    private let np = NowPlaying.shared
    @State private var picture: MusicVideoPicture?
    @State private var isUnavailable = false

    private static let followInterval = Duration.milliseconds(500)

    /// The song's sound is what is playing now.
    private var isInPlayer: Bool { np.videoId == videoId && !np.isLoadingTrack }

    var body: some View {
        ZStack {
            if let picture {
                VideoLayer(player: picture.player, fillsFrame: fillsFrame)
                    .opacity(picture.isReady ? 1 : 0)
                    .animation(.easeOut(duration: 0.25), value: picture.isReady)
            }
        }
        // In the middle of a picture that fills its frame: the Immersive one fades out at the bottom.
        .overlay(alignment: fillsFrame ? .center : .bottom) { failureLabel }
        .allowsHitTesting(false)
        .task(id: videoId) {
            isUnavailable = false
            let loaded = await MusicVideoPicture.load(videoId, isCropped: fillsFrame)
            guard !Task.isCancelled else { return }
            picture = loaded
            isUnavailable = loaded == nil
        }
        // Starts again whenever one of these changes, so the picture pauses and plays with the sound.
        .task(id: [isActive, np.isPlaying, isInPlayer, picture != nil]) { await followSound() }
        .onDisappear {
            picture?.player.replaceCurrentItem(with: nil)
            picture = nil
        }
    }

    @ViewBuilder private var failureLabel: some View {
        if isUnavailable || picture?.hasFailed == true {
            Text("The video couldn't load")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.black.opacity(0.7), in: .capsule)
                .padding(.bottom, 12)
        }
    }

    private func followSound() async {
        while !Task.isCancelled {
            if isInPlayer {
                picture?.follow(playbackClock(), isPlaying: isActive && np.isPlaying)
            } else {
                picture?.player.pause()
            }
            // The app can't keep working on it in the background.
            if !isActive { return }
            try? await Task.sleep(for: Self.followInterval)
        }
    }
}

private struct VideoLayer: UIViewRepresentable {
    let player: AVPlayer
    let fillsFrame: Bool

    final class LayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
    }

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.backgroundColor = .black
        update(view)
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) { update(view) }

    private func update(_ view: LayerView) {
        guard let layer = view.layer as? AVPlayerLayer else { return }
        layer.videoGravity = fillsFrame ? .resizeAspectFill : .resizeAspect
        if layer.player !== player { layer.player = player }
    }
}
