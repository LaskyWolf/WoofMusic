//
//  NowPlaying+Artwork.swift
//  Trop
//

import Combine
import Foundation
import Observation
import Nuke
import SwiftUI

extension NowPlaying {
    nonisolated static func artworkURL(for videoId: String) -> String {
        ArtworkURLs.fallback(for: videoId)
    }


    func loadThumbnail(videoId: String, thumbnailUrl: String? = nil) {
        guard videoId != lastLoadedVideoId else { return }
        lastLoadedVideoId = videoId
        // Safety net: callers that resolve without song metadata pass nil.
        // The queue usually still knows this track's artwork — use it rather
        // than falling back to the low-res ytimg default.
        var thumb = thumbnailUrl
        if thumb == nil {
            thumb = queueSongs.first { $0.videoId == videoId }?.thumbnailUrl
        }

        Task {
            // For downloaded songs, try to extract embedded artwork from the local file first.
            let localURL = await DownloadManager.shared.localURL(for: videoId)
            guard lastLoadedVideoId == videoId else { return }
            if let localURL {
                loadArtworkFromLocalFile(localURL, videoId: videoId, thumbnailUrl: thumb)
                return
            }
            loadThumbnailFromCDN(videoId: videoId, thumbnailUrl: thumb)
        }
    }

    private func loadArtworkFromLocalFile(_ fileURL: URL, videoId: String, thumbnailUrl: String?) {
        Task {
            var artworkImage = await DownloadCovers.embeddedImage(in: fileURL)
            if artworkImage == nil, let cover = DownloadCovers.shared.fileURL(for: videoId) {
                artworkImage = try? await ArtworkLoader.image(for: cover)
            }

            await MainActor.run {
                guard lastLoadedVideoId == videoId else { return }
                // Older downloads embedded a small row thumbnail; prefer the
                // CDN cover unless the embedded one is player-sized.
                if let artworkImage {
                    publishArtwork(artworkImage, videoId: videoId)
                    let isSharp = min(artworkImage.size.width, artworkImage.size.height) * artworkImage.scale >= 600
                    if isSharp || Connectivity.shared.isOffline { return }
                }
                loadThumbnailFromCDN(videoId: videoId, thumbnailUrl: thumbnailUrl)
            }
        }
    }


    /// Publishes a loaded image as the current artwork (cropped square).
    /// Cropping and color extraction run off the main thread; the newest
    /// request wins, so a slow crop can't replace a better image.
    private func publishArtwork(_ image: UIImage, videoId: String) {
        artworkRequest &+= 1
        let request = artworkRequest
        Task {
            let (cropped, colors) = await Task.detached(priority: .userInitiated) { () -> (UIImage, [Color]) in
                let cropped = image.centerCroppedSquare()
                return (cropped, cropped.extractDominantColors())
            }.value
            guard request == artworkRequest, lastLoadedVideoId == videoId else { return }
            thumbnailUIImage = cropped
            thumbnailVideoId = videoId
            thumbnailImage = Image(uiImage: cropped)
            thumbnailVersion &+= 1
            dominantColors = colors
            SettingsStore.shared.artworkAccent = colors.first
            PlayerController.shared.updateNowPlayingArtwork()
        }
    }

    private func loadThumbnailFromCDN(videoId: String, thumbnailUrl: String? = nil) {
        // Best source first: the track's own artwork upgraded to full
        // resolution, then ytimg step-downs, then the guaranteed hqdefault.
        let urls = DownloadCovers.remoteURLs(for: videoId, thumbnailUrl: thumbnailUrl)
        guard !urls.isEmpty else {
            showPlaceholderArtwork()
            return
        }

        // Phase 1: instant paint from the best cached candidate. A lesser
        // cached variant must not shadow a better one — Phase 2 upgrades.
        let painted = urls.lazy.enumerated()
            .compactMap { index, url in ArtworkLoader.cachedImage(for: url).map { (index, $0) } }
            .first
        if let painted { publishArtwork(painted.1, videoId: videoId) }
        let paintedIndex = painted?.0

        // Phase 2: fetch candidates better than the painted one (or all of
        // them when nothing was painted). First success wins and swaps in.
        let better = Array(urls.prefix(paintedIndex ?? urls.count))
        guard !better.isEmpty else { return }
        if paintedIndex == nil {
            thumbnailImage = nil
            thumbnailUIImage = nil
        }
        Task {
            if await fetchFirstArtwork(better, videoId: videoId) { return }
            await MainActor.run {
                if paintedIndex == nil, lastLoadedVideoId == videoId { showPlaceholderArtwork() }
            }
        }
    }

    /// Publishes the first of `urls` that loads. False when none did, or the song changed meanwhile.
    private func fetchFirstArtwork(_ urls: [URL], videoId: String) async -> Bool {
        for url in urls {
            guard lastLoadedVideoId == videoId else { return false }
            guard let image = try? await ArtworkLoader.image(for: url) else { continue }
            await MainActor.run {
                guard self.lastLoadedVideoId == videoId else { return }
                self.publishArtwork(image, videoId: videoId)
            }
            return true
        }
        return false
    }

    private func showPlaceholderArtwork() {
        thumbnailImage = Image(systemName: "music.note")
        thumbnailUIImage = nil
        thumbnailVersion &+= 1
        resetDominantColors()
    }
}
