//
//  MusicVideoPicture.swift
//  Trop
//

import AVFoundation
import Foundation
import Observation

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
