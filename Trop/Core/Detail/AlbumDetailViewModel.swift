//
//  AlbumDetailViewModel.swift
//  Trop
//
//  Loads the album page for AlbumDetailView.
//

import SwiftUI

@MainActor
@Observable
final class AlbumDetailViewModel {
    let browseId: String
    var album: AlbumDetailInfo?
    var isLoading = true
    var error: Error?
    var isSaved = false

    private let innerTube = InnerTubeClient.tropShared

    init(browseId: String) {
        self.browseId = browseId
    }

    /// Fetches album browse page from InnerTube and parses the response.
    func load() async {
        Log.albumDetailViewModel.debug("Loading album browseId=\(browseId)")
        isLoading = true
        error = nil

        do {
            let json = try await innerTube.browse(browseId: browseId)
            Log.albumDetailViewModel.debug("Got browse response, parsing...")
            let parsed = AlbumPageParser.parse(json, browseId: browseId)
            album = parsed
            Log.albumDetailViewModel.debug("Parsed album: \(parsed.title), \(parsed.songs.count) songs")
            isLoading = false
            if !parsed.songs.isEmpty {
                let songIds = parsed.songs.filter(\.isAvailable).map(\.videoId)
                // Its own task: leaving the page must not roll back the save.
                Task { await DownloadedCollections.shared.saveSongs(songIds, ofAlbum: browseId) }
            }
            await refreshSavedState()
        } catch {
            // Leaving the page cancels the load: keep isLoading so the next appear retries.
            if error.isCancellation { return }
            Log.albumDetailViewModel.error("Failed: \(error)")
            self.error = error
            isLoading = false
        }
    }

    func refreshSavedState() async {
        let entity = try? await DatabaseService.shared.fetchOne(AlbumEntity.self, key: browseId)
        isSaved = entity?.bookmarkedAt != nil
    }

    func toggleSave() async {
        guard let album else { return }
        let currentlySaved = isSaved
        isSaved = !currentlySaved
        do {
            if currentlySaved {
                try await SyncBridge.mutations.unsaveAlbum(browseId: browseId)
            } else {
                try await SyncBridge.mutations.saveAlbum(
                    browseId: browseId,
                    title: album.title,
                    thumbnailUrl: album.thumbnailUrl,
                    playlistId: album.playlistId,
                    songCount: album.songCount,
                    duration: album.duration
                )
            }
        } catch {
            Log.albumDetailViewModel.error("Toggle save failed: \(error)")
        }
        await refreshSavedState()
    }
}
