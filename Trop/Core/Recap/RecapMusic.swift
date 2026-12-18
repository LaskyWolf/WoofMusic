//
//  RecapMusic.swift
//  Trop
//

import AVFoundation
import Foundation

/// The month's top song, playing under the Recap's slides on a player of its own,
/// so the queue stays as it was. The song that was playing pauses, and plays again on `stop()`.
@MainActor
final class RecapMusic {
    private let player = AVPlayer()
    private var loop: NSObjectProtocol?
    private var task: Task<Void, Never>?
    private var pausedSong = false
    private var songId: String?

    /// How loud the music gets, beside the system volume.
    private static let loudest: Float = 0.8
    /// Brings the music up over a second and a half.
    private static let fadeSteps = 15
    private static let fadeStepNanoseconds: UInt64 = 100_000_000
    // ponytail: a third of the way in stands for the chorus; the
    // track analyzer could find the real one if this misses often.
    private static let startFraction = 0.33

    init() {
        player.volume = 0
        player.allowsExternalPlayback = false
    }

    /// Pauses the song that is playing. Called as the Recap opens.
    func pauseSong() {
        guard !PlayerController.shared.isPaused else { return }
        pausedSong = true
        PlayerController.shared.setPaused(true)
    }

    /// Plays `songId`, unless it is already the one playing.
    func play(songId: String) {
        guard songId != self.songId else { return }
        self.songId = songId
        task?.cancel()
        task = Task { [weak self] in
            guard let url = await Self.url(for: songId), !Task.isCancelled, let self else { return }
            let item = AVPlayerItem(url: url)
            self.player.replaceCurrentItem(with: item)
            if let length = try? await item.asset.load(.duration), length.isNumeric {
                _ = await self.player.seek(to: CMTimeMultiplyByFloat64(length, multiplier: Self.startFraction))
            }
            guard !Task.isCancelled else { return }
            self.loop = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    _ = await self?.player.seek(to: .zero)
                    self?.player.play()
                }
            }
            self.player.play()
            for step in 1...Self.fadeSteps {
                try? await Task.sleep(nanoseconds: Self.fadeStepNanoseconds)
                guard !Task.isCancelled else { return }
                self.player.volume = Self.loudest * Float(step) / Float(Self.fadeSteps)
            }
        }
    }

    /// Stops the music and plays the song it paused. Called as the Recap closes.
    func stop() {
        task?.cancel()
        task = nil
        songId = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        if let loop { NotificationCenter.default.removeObserver(loop) }
        loop = nil
        if pausedSong {
            pausedSong = false
            PlayerController.shared.setPaused(false)
        }
    }

    /// The downloaded file, else a stream iOS can play: the download resolve prefers AAC.
    private static func url(for songId: String) async -> URL? {
        if let local = await DownloadManager.shared.localURL(for: songId) { return local }
        do {
            let result = try await PlaybackManager.shared.resolve(videoId: songId, forDownload: true)
            return URL(string: result.streamUrl)
        } catch {
            Log.player.notice("No Recap music for \(songId): \(error)")
            return nil
        }
    }
}
