//
//  PlaylistReattach.swift
//  Trop
//

import Foundation

/// Turns sync back on for a playlist you stopped syncing, keeping the song
/// changes made on both sides since then (a three-way merge):
/// - base: the songs when sync was turned off, saved by `saveBase`;
/// - local: the songs on this iPhone now;
/// - remote: the songs on YouTube Music now.
/// Songs added or removed on this iPhone are sent to YouTube Music; changes
/// made there arrive with the next page load. Order isn't merged: the
/// playlist keeps YouTube Music's order, and new songs go at the end.
/// Songs are compared as sets, so a song listed twice counts once.
@MainActor
enum PlaylistReattach {
    private static func baseKey(_ playlistId: String) -> String { "detachedPlaylistBase.\(playlistId)" }

    static func saveBase(_ songIds: [String], playlistId: String) {
        UserDefaults.standard.set(songIds, forKey: baseKey(playlistId))
    }

    /// Sends the local changes to YouTube Music, then marks the playlist synced.
    /// If the request fails the playlist stays local with its songs, and a retry
    /// works out the plan again against the songs online.
    static func reattach(playlistId id: String) async throws {
        let (firstPage, rows) = try await SyncBridge.playlistDetail.fetchPlaylistRows(playlistId: id)
        let remote = PlaylistPageParser.parse(firstPage: firstPage, rows: rows, playlistId: id)
            .songs.map(\.videoId)
        let setVideoIds = PlaylistPageParser.setVideoIds(rows)
        // YouTube Music can't hold songs added from Files: they leave the playlist when it syncs.
        let local = try await SyncBridge.store.likedPlaylistSongIdsOrdered(playlistId: id).filter { !LocalSong.isLocal($0) }
        let base = UserDefaults.standard.stringArray(forKey: baseKey(id)).map { Set($0) }
        let plan = PlaylistReorder.mergePlan(base: base, local: local, remote: Set(remote))

        // The playlist is still local here, so MutationService would only touch
        // the database: edit the playlist online directly, as PlaylistSongEdits does.
        let bareId = PlaylistSongEdits.bareId(id)
        // One request for all changes: editPlaylist takes a list of actions.
        var actions = plan.addToRemote.flatMap { PlaylistEditAction.dictionaries([.addVideo(videoId: $0)]) }
        actions += plan.removeFromRemote.compactMap { setVideoIds[$0] }
            .flatMap { PlaylistEditAction.dictionaries([.removeVideo(setVideoId: $0)]) }
        if !actions.isEmpty {
            do {
                _ = try await InnerTubeClient.tropShared.editPlaylist(playlistId: bareId, actions: actions)
            } catch {
                Log.playlistDetail.error("Reattach: sending \(actions.count) changes to \(id) failed: \(error)")
                throw ReattachError(failed: actions.count)
            }
        }

        try await SyncBridge.store.reattachPlaylist(id: id)
        UserDefaults.standard.removeObject(forKey: baseKey(id))
    }

    struct ReattachError: LocalizedError {
        let failed: Int
        var errorDescription: String? {
            "\(failed) song change\(failed == 1 ? "" : "s") couldn't reach YouTube Music. "
                + "The playlist stays on this iPhone; try again."
        }
    }
}
