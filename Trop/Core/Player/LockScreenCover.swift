//
//  LockScreenCover.swift
//  Trop
//

import MediaPlayer
import UIKit

/// The playing song's animated cover, which iOS shows across the whole Lock Screen.
@MainActor
final class LockScreenCover {
    static let shared = LockScreenCover()

    private var videoId: String?
    private var files: AnimatedCovers.Files?

    /// What to add to the Now Playing info. Empty without an animated cover, and on an iPad, which can't show one.
    func entries(for videoId: String?) -> [String: Any] {
        guard let files, videoId == self.videoId, SettingsStore.shared.animatedCovers else { return [:] }
        return [MPNowPlayingInfoProperty3x4AnimatedArtwork: Self.artwork(files)]
    }

    /// Gets the song's cover, then the next song's, so that one is there from its first second.
    func load(for song: SongItem?, next: SongItem?) {
        guard let song, song.videoId != videoId,
              MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys.contains(MPNowPlayingInfoProperty3x4AnimatedArtwork) else { return }
        videoId = song.videoId
        files = nil
        Task {
            if let query = song.animatedCover, let loaded = await AnimatedCovers.shared.files(for: query, .tall),
               videoId == song.videoId {
                files = loaded
                PlayerController.shared.updateNowPlayingArtwork()
            }
            guard videoId == song.videoId, let query = next?.animatedCover else { return }
            _ = await AnimatedCovers.shared.files(for: query, .tall)
        }
    }

    /// `nonisolated`, because iOS calls the handlers on its own thread.
    private nonisolated static func artwork(_ files: AnimatedCovers.Files) -> MPMediaItemAnimatedArtwork {
        MPMediaItemAnimatedArtwork(
            artworkID: files.video.lastPathComponent,
            previewImageRequestHandler: { _, completion in completion(UIImage(contentsOfFile: files.poster.path)) },
            videoAssetFileURLRequestHandler: { _, completion in completion(files.video) }
        )
    }
}
