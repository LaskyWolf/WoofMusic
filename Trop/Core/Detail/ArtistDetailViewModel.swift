//
//  ArtistDetailViewModel.swift
//  Trop
//
//  Loads the artist page for ArtistDetailView.
//

import Nuke
import SwiftUI

@MainActor
@Observable
final class ArtistDetailViewModel {
    let browseId: String
    var artist: ArtistDetailInfo?
    var isLoading = true
    var error: Error?
    /// A cached page is on screen but older than `ArtistDetailCache.lifetime`.
    var isStale = false

    private let innerTube = InnerTubeClient.tropShared

    init(browseId: String) {
        self.browseId = browseId
        // A recent visit shows at once, without the loading skeleton.
        if let cached = ArtistDetailCache.entry(for: browseId) {
            artist = cached.info
            isLoading = false
            isStale = !cached.isFresh
        }
    }

    /// No page yet, or a cached one due for a refresh.
    var needsLoad: Bool { isLoading || isStale }

    /// Fetches artist browse page from InnerTube and parses the response.
    /// With a cached page on screen it refreshes silently and keeps it on failure.
    func load() async {
        if artist == nil { isLoading = true }
        error = nil

        do {
            let json = try await innerTube.browse(browseId: browseId)
            let parsed = ArtistPageParser.parse(json, browseId: browseId)
            Self.preloadHeroArtwork(for: parsed.thumbnailUrl)
            artist = parsed
            ArtistDetailCache.store(parsed)
        } catch {
            // Leaving the page cancels the load: keep the flags so the next appear retries.
            if error.isCancellation { return }
            if artist == nil { self.error = error }
        }
        isLoading = false
        isStale = false
    }
}

extension ArtistDetailViewModel {
    /// Warms Nuke's cache before the artist screen appears, avoiding a second
    /// visible loading state for the immersive header artwork.
    private static func preloadHeroArtwork(for thumbnailUrl: String?) {
        guard let artworkURL = ArtworkURLs.sized(thumbnailUrl, width: 1200, height: 1200),
              let url = URL(string: artworkURL) else {
            return
        }

        ArtworkLoader.warm(url)
    }
}
