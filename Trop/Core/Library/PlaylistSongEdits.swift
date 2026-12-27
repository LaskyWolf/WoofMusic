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
    /// The song goes at the end, or above the others with Add Songs to Top.
    static func add(songId: String, to playlistId: String) async throws {
        let wantsTop = SettingsStore.shared.addSongsToTop
        guard try await isSynced(playlistId) else {
            // Not MutationService: it saves every song at position 0, above songs moved by hand.
            try await SyncBridge.store.addToPlaylist(songIds: [songId], playlistId: playlistId, onTop: wantsTop)
            return
        }
        guard !LocalSong.isLocal(songId) else { throw LocalSong.NotOnYouTube() }
        var top: String?
        if wantsTop, let page = try? await SyncBridge.playlistDetail.fetchPlaylistRows(playlistId: playlistId, maxPages: 1) {
            top = PlaylistReorder.firstManualRow(firstPage: page.firstPage, rows: page.rows)
        }
        // Not `edit`: YouTube also refuses a song that's already there, and then there's nothing to do.
        let answer = try await InnerTubeClient.tropShared.editPlaylist(
            playlistId: bareId(playlistId),
            actions: PlaylistEditAction.dictionaries([.addVideo(videoId: songId)])
        )
        let isOnTop = await raise(answer, above: &top, in: playlistId)
        // Saved now, so the song counts as added before the playlist is opened again. A playlist
        // that was never opened has no saved songs: one alone would pass for the whole list.
        guard try await !SyncBridge.store.likedPlaylistSongIdsOrdered(playlistId: playlistId).isEmpty else { return }
        try await SyncBridge.store.addToPlaylist(songIds: [songId], playlistId: playlistId, onTop: isOnTop)
    }

    /// Adds the songs that aren't in the playlist yet, in their order. A synced playlist gets them in a few
    /// edits, not one per song. Throws when some can't be added; the others are.
    static func add(songIds: [String], to playlistId: String) async throws {
        if songIds.count == 1 { return try await add(songId: songIds[0], to: playlistId) }
        let wantsTop = SettingsStore.shared.addSongsToTop
        guard try await isSynced(playlistId) else {
            try await SyncBridge.store.addToPlaylist(songIds: songIds, playlistId: playlistId, onTop: wantsTop)
            return
        }
        // YouTube refuses the whole edit when one song is already there, or in it twice.
        // A playlist made just now may not open yet.
        let page = try? await SyncBridge.playlistDetail.fetchPlaylistRows(playlistId: playlistId)
        let present = page.map { Set(PlaylistPageParser.setVideoIds($0.rows).keys) }
        var top = wantsTop ? page.flatMap { PlaylistReorder.firstManualRow(firstPage: $0.firstPage, rows: $0.rows) } : nil
        var seen = present ?? []
        let missing = songIds.filter { !LocalSong.isLocal($0) && seen.insert($0).inserted }
        let hasSavedSongs = try await !SyncBridge.store.likedPlaylistSongIdsOrdered(playlistId: playlistId).isEmpty
        var batches = stride(from: 0, to: missing.count, by: songsPerEdit).map { Array(missing[$0..<min($0 + songsPerEdit, missing.count)]) }
        // Each batch goes above the one before it.
        if top != nil { batches.reverse() }
        for batch in batches {
            let answer = try await edit(playlistId, PlaylistEditAction.dictionaries(batch.map { .addVideo(videoId: $0) }))
            let isOnTop = await raise(answer, above: &top, in: playlistId)
            guard hasSavedSongs || present?.isEmpty == true else { continue }
            try await SyncBridge.store.addToPlaylist(songIds: batch, playlistId: playlistId, onTop: isOnTop)
        }
        if songIds.contains(where: LocalSong.isLocal) { throw LocalSong.NotOnYouTube() }
    }

    private static let songsPerEdit = 50

    /// Moves the songs YouTube just added above the row `top`, which becomes the first of them. False when
    /// they stay at the end: they are in the playlist, so that's no failure.
    private static func raise(_ answer: [String: Any], above top: inout String?, in playlistId: String) async -> Bool {
        let added = PlaylistReorder.addedRows(answer)
        guard let below = top, let first = added.first else { return false }
        do {
            try await edit(playlistId, PlaylistReorder.moves(of: added, above: below))
        } catch {
            Log.playlistDetail.error("Couldn't move the added songs to the top of \(playlistId): \(error)")
            return false
        }
        top = first
        return true
    }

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
    @discardableResult
    static func edit(_ playlistId: String, _ actions: [[String: Any]]) async throws -> [String: Any] {
        let answer = try await InnerTubeClient.tropShared.editPlaylist(playlistId: bareId(playlistId), actions: actions)
        if answer["status"] as? String == "STATUS_FAILED" { throw RefusedEdit() }
        return answer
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
