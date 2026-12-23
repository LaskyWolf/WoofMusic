//
//  PlaylistSongEdits.swift
//  Trop
//

import Foundation
import GRDB

/// Adds, removes and moves songs on a playlist. `browse/edit_playlist` wants the bare
/// playlist id, but library rows store the browse id (VL…), and
/// `MutationService` forwards that id unchanged. Synced playlists therefore go
/// straight to `editPlaylist` with the prefix stripped; local playlists keep
/// using `MutationService`. Callers reload the playlist afterwards, which
/// rewrites the local song list.
enum PlaylistSongEdits {
    static func add(songId: String, to playlistId: String) async throws {
        guard try await isSynced(playlistId) else {
            // Not MutationService: it saves every song at position 0, above songs moved by hand.
            try await SyncBridge.store.appendToPlaylist(songId: songId, playlistId: playlistId)
            return
        }
        guard !LocalSong.isLocal(songId) else { throw LocalSong.NotOnYouTube() }
        // Not `edit`: YouTube also refuses a song that's already there, and then there's nothing to do.
        _ = try await InnerTubeClient.tropShared.editPlaylist(
            playlistId: bareId(playlistId),
            actions: PlaylistEditAction.dictionaries([.addVideo(videoId: songId)])
        )
        // Saved now, so the song counts as added before the playlist is opened again. A playlist
        // that was never opened has no saved songs: one alone would pass for the whole list.
        guard try await !SyncBridge.store.likedPlaylistSongIdsOrdered(playlistId: playlistId).isEmpty else { return }
        try await SyncBridge.store.appendToPlaylist(songId: songId, playlistId: playlistId)
    }

    /// Adds the songs that aren't in the playlist yet. A synced playlist gets them in a few edits,
    /// not one per song. Throws when some can't be added; the others are.
    static func add(songIds: [String], to playlistId: String) async throws {
        guard songIds.count > 1, try await isSynced(playlistId) else {
            for id in songIds { try await add(songId: id, to: playlistId) }
            return
        }
        // YouTube refuses the whole edit when one song is already there, or in it twice.
        // A playlist made just now may not open yet.
        let present = (try? await onlineRowIds(playlistId)).map { Set($0.keys) }
        var seen = present ?? []
        let missing = songIds.filter { !LocalSong.isLocal($0) && seen.insert($0).inserted }
        let hasSavedSongs = try await !SyncBridge.store.likedPlaylistSongIdsOrdered(playlistId: playlistId).isEmpty
        for start in stride(from: 0, to: missing.count, by: songsPerEdit) {
            let batch = missing[start..<min(start + songsPerEdit, missing.count)]
            try await edit(playlistId, PlaylistEditAction.dictionaries(batch.map { .addVideo(videoId: $0) }))
            guard hasSavedSongs || present?.isEmpty == true else { continue }
            for id in batch { try await SyncBridge.store.appendToPlaylist(songId: id, playlistId: playlistId) }
        }
        if songIds.contains(where: LocalSong.isLocal) { throw LocalSong.NotOnYouTube() }
    }

    private static let songsPerEdit = 50

    /// Removes a song without knowing its row id: a synced playlist's is looked up on YouTube when it isn't saved.
    static func remove(songId: String, from playlistId: String) async throws {
        var rowId = try await SyncBridge.store.fetchMapEntry(playlistId: playlistId, songId: songId)?.setVideoId
        if rowId == nil, try await isSynced(playlistId) {
            rowId = try await onlineRowIds(playlistId)[songId]
            guard rowId != nil else {
                // It's already gone from YouTube Music.
                try await SyncBridge.store.deleteMapEntry(playlistId: playlistId, songId: songId)
                return
            }
        }
        try await remove(songId: songId, setVideoId: rowId ?? "", from: playlistId)
    }

    /// The row id of each song of a playlist on YouTube Music.
    static func onlineRowIds(_ playlistId: String) async throws -> [String: String] {
        let (_, rows) = try await SyncBridge.playlistDetail.fetchPlaylistRows(playlistId: playlistId)
        return PlaylistPageParser.setVideoIds(rows)
    }

    /// The playlists that hold every one of these songs, as saved on this iPhone.
    static func playlists(containing songIds: [String]) async throws -> Set<String> {
        let ids = Set(songIds)
        guard !ids.isEmpty else { return [] }
        return try await DatabaseService.shared.read { db in
            var found: [String: Int] = [:]
            for chunk in DatabaseService.chunked(Array(ids)) {
                let rows = try String.fetchAll(
                    db,
                    sql: "SELECT playlist_id FROM playlist_song_map WHERE song_id IN (\(DatabaseService.placeholders(count: chunk.count)))",
                    arguments: StatementArguments(chunk)
                )
                for id in rows { found[id, default: 0] += 1 }
            }
            return Set(found.filter { $0.value == ids.count }.keys)
        }
    }

    static func remove(songId: String, setVideoId: String, from playlistId: String) async throws {
        guard try await isSynced(playlistId) else {
            try await SyncBridge.mutations.removeFromPlaylist(playlistId: playlistId, songId: songId, setVideoId: setVideoId)
            return
        }
        try await edit(playlistId, PlaylistEditAction.dictionaries([.removeVideo(setVideoId: setVideoId)]))
        try await SyncBridge.store.deleteMapEntry(playlistId: playlistId, songId: songId)
    }

    /// Sends changes to a synced playlist. YouTube can refuse one in an answer that looks fine except for its status.
    static func edit(_ playlistId: String, _ actions: [[String: Any]]) async throws {
        let answer = try await InnerTubeClient.tropShared.editPlaylist(playlistId: bareId(playlistId), actions: actions)
        if answer["status"] as? String == "STATUS_FAILED" { throw RefusedEdit() }
    }

    struct RefusedEdit: LocalizedError {
        var errorDescription: String? { "YouTube Music didn't accept the change. Try again." }
    }

    static func bareId(_ playlistId: String) -> String {
        playlistId.hasPrefix("VL") ? String(playlistId.dropFirst(2)) : playlistId
    }

    /// Same rule as the detail page: only a saved row without a browse id is local.
    private static func isSynced(_ playlistId: String) async throws -> Bool {
        let saved = try await DatabaseService.shared.fetchOne(PlaylistEntity.self, key: playlistId)
        return saved == nil || saved?.browseId != nil
    }
}
