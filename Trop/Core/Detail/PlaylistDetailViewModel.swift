//
//  PlaylistDetailViewModel.swift
//  Trop
//
//  Loads the playlist page for PlaylistDetailView.
//

import SwiftUI
import GRDB

@MainActor
@Observable
final class PlaylistDetailViewModel {
    let playlistId: String
    var playlist: PlaylistDetailInfo?
    var isLoading = true
    var error: Error?

    let autoRoute: AutoPlaylistRoute?
    var autoSongSort: LibrarySongSort = .recentlyAdded
    var autoTopPeriod: TopPeriod = .allTime
    /// Bumped by each auto-playlist load, so an older load that finishes late
    /// can't overwrite the result of a newer sort or period choice.
    @ObservationIgnored private var autoLoadGeneration = 0
    /// Shared-playlist header from the last visit, shown until the network load lands.
    let cachedHeader: PlaylistHeaderSnapshot?
    /// Saved only on this iPhone.
    private(set) var isLocal = false
    /// Why the last change to the songs failed.
    var editError: String?
    /// True from a move that failed until the page shows the saved order again.
    private(set) var isRestoringOrder = false
    /// Moves are saved one at a time and in order, because each one names the row next to it.
    @ObservationIgnored private var lastMove: Task<Void, Never>?
    @ObservationIgnored private var moveCount = 0
    /// Whether YouTube's order was compared with the page's since it loaded. See `keepOrder`.
    @ObservationIgnored private var hasCheckedOrder = false

    init(playlistId: String) {
        self.playlistId = playlistId
        self.autoRoute = nil
        self.cachedHeader = PlaylistHeaderCache.snapshot(for: playlistId)
    }

    init(autoPlaylistRoute: AutoPlaylistRoute) {
        self.playlistId = ""
        self.autoRoute = autoPlaylistRoute
        self.cachedHeader = nil
    }

    /// Collaborators can add and remove songs. Falls back to the cached header
    /// so the edit buttons don't wait for the network.
    var isCollaborative: Bool {
        playlist?.isCollaborative ?? cachedHeader?.isCollaborative ?? false
    }

    /// Fetches every playlist page from InnerTube and parses the response.
    /// Prependes "VL" to the playlistId if not already present (required by the browse endpoint).
    func load() async {
        if let route = autoRoute {
            await loadAutoPlaylist(route: route)
            return
        }
        // A song moved during the request would jump back, so then it loads again.
        var moves: Int
        repeat {
            await lastMove?.value
            moves = moveCount
            await fetch()
        } while moves != moveCount
    }

    private func fetch() async {
        let moves = moveCount
        // Reloads keep the current page on screen instead of a spinner.
        if playlist == nil { isLoading = true }
        error = nil

        let saved = try? await DatabaseService.shared.fetchOne(PlaylistEntity.self, key: playlistId)
        // Check if this is a local-only playlist
        isLocal = saved != nil && saved?.browseId == nil
        if let saved, isLocal {
            await loadLocalPlaylist(entity: saved, moves: moves)
            return
        }

        // Show the copy saved by the last visit while the network request runs.
        if playlist == nil, let saved, let info = try? await localInfo(entity: saved), !info.songs.isEmpty {
            playlist = info
            isLoading = false
        }

        do {
            try await fetchRemote(moves: moves, savedThumbnail: saved?.thumbnailUrl)
        } catch {
            // Leaving the page cancels the load: keep isLoading so the next appear retries.
            if error.isCancellation { return }
            // A saved copy stays on screen when the refresh fails.
            if playlist == nil { self.error = error }
            isLoading = false
        }
    }

    /// Loads the playlist from YouTube, shows it, then saves it.
    private func fetchRemote(moves: Int, savedThumbnail: String?) async throws {
        let browseId = playlistId.hasPrefix("VL") ? playlistId : "VL\(playlistId)"
        let (firstPage, rows) = try await SyncBridge.playlistDetail.fetchPlaylistRows(playlistId: playlistId)
        guard moves == moveCount else { return }
        var parsed = PlaylistPageParser.parse(firstPage: firstPage, rows: rows, playlistId: playlistId)
        // Keep the saved cover when the header has none, so the art doesn't switch to a mosaic.
        if parsed.thumbnailUrl == nil { parsed.thumbnailUrl = playlist?.thumbnailUrl ?? savedThumbnail }

        // Show the playlist first, then save it: 200+ rows take a while to write.
        playlist = parsed
        hasCheckedOrder = false
        isLoading = false
        PlaylistHeaderCache.store(parsed, for: playlistId)
        // Its own task: leaving the page must not roll back a save in progress.
        await Task { await persist(parsed, rows: rows, browseId: browseId) }.value
    }

    /// A synced playlist needs the row ids from YouTube, which the saved copy doesn't have.
    func canMove(_ song: SongItem) -> Bool {
        !isRestoringOrder && (isLocal || (song.setVideoId != nil && !Connectivity.shared.isOffline))
    }

    /// Moves a song on the page, then saves the new order.
    func moveSong(from source: IndexSet, to destination: Int) {
        guard !isRestoringOrder, let landing = PlaylistReorder.landing(from: source, to: destination),
              let before = playlist?.songs, before.indices.contains(landing) else { return }
        var songs = before
        songs.move(fromOffsets: source, toOffset: destination)
        let action = isLocal ? nil : PlaylistReorder.action(for: landing, in: songs.map(\.setVideoId))
        guard isLocal || action != nil else { return }
        playlist?.songs = songs

        moveCount += 1
        let move = moveCount
        let order = songs.map(\.videoId)
        let rowIds = songs.map(\.setVideoId)
        let previous = lastMove
        lastMove = Task {
            await previous?.value
            // A move made after one that failed started from an order that was never saved, so it's dropped.
            if !isRestoringOrder { await saveMove(action, rowIds: rowIds, order: order, restoring: before) }
            if isRestoringOrder, move == moveCount {
                await fetch()
                isRestoringOrder = false
            }
        }
    }

    /// Sends a move to YouTube and saves the order. On failure the page goes back to `before`.
    private func saveMove(_ action: [String: Any]?, rowIds: [String?], order: [String], restoring before: [SongItem]) async {
        do {
            if let action {
                try await PlaylistSongEdits.edit(playlistId, [action])
                if !hasCheckedOrder { try await keepOrder(rowIds) }
            }
            try await SyncBridge.store.savePlaylistOrder(order, playlistId: playlistId)
        } catch {
            Log.playlistDetail.error("Failed to move a song in \(self.playlistId): \(error)")
            editError = error.localizedDescription
            // The last order that was saved. The page loads again below, if there's a connection.
            playlist?.songs = before
            isRestoringOrder = true
        }
    }

    /// YouTube can show a playlist sorted, such as newest first, and keep another order for moves.
    /// A move can bring that one back, so after the first move this puts the page's order on YouTube.
    private func keepOrder(_ rowIds: [String?]) async throws {
        let (firstPage, rows) = try await SyncBridge.playlistDetail.fetchPlaylistRows(playlistId: playlistId)
        let saved = PlaylistPageParser.parse(firstPage: firstPage, rows: rows, playlistId: playlistId).songs.map(\.setVideoId)
        let repairs = PlaylistReorder.repairs(of: saved, toMatch: rowIds)
        // One request, so an interruption can't leave it half done between requests.
        if !repairs.isEmpty { try await PlaylistSongEdits.edit(playlistId, repairs) }
        hasCheckedOrder = true
    }

    /// Saves songs to the song table so they become searchable in the library
    /// and the playlist opens instantly next time.
    private func persist(_ parsed: PlaylistDetailInfo, rows: [[String: Any]], browseId: String) async {
        let pid = playlistId
        let songs = parsed.songs
        let setVideoIds = PlaylistPageParser.setVideoIds(rows)
        let title = parsed.title
        do {
            try await DatabaseService.shared.write { db in
                let existing = try PlaylistEntity.fetchOne(db, key: pid)
                var entity = PlaylistEntity.merging(
                    existing: existing,
                    id: pid,
                    browseId: browseId,
                    name: title,
                    remoteSongCount: songs.count,
                    thumbnailUrl: parsed.thumbnailUrl
                )
                // Library sync can't tell owned playlists apart; the detail header can.
                if parsed.isEditable { entity.isEditable = true }
                try entity.save(db)

                try db.execute(sql: "DELETE FROM playlist_song_map WHERE playlist_id = ?", arguments: [pid])
                for (index, song) in songs.enumerated() {
                    let existingSong = try SongEntity.fetchOne(db, key: song.videoId)
                    var songEntity = SongEntity.merging(
                        existing: existingSong,
                        id: song.videoId,
                        title: song.title,
                        artistName: song.artists.first?.name,
                        albumName: song.album,
                        duration: song.duration,
                        thumbnailUrl: song.thumbnailUrl
                    )
                    songEntity.isUnavailable = !song.isAvailable
                    try songEntity.save(db)

                    let map = PlaylistSongMap(
                        id: nil,
                        playlistId: pid,
                        songId: song.videoId,
                        position: index,
                        setVideoId: setVideoIds[song.videoId]
                    )
                    try map.insert(db, onConflict: .ignore)
                }
            }
        } catch {
            Log.playlistDetail.error("Failed to save playlist \(pid): \(error)")
        }
        await DownloadedCollections.shared.refresh()
    }

    private func loadLocalPlaylist(entity: PlaylistEntity, moves: Int) async {
        do {
            let info = try await localInfo(entity: entity)
            guard moves == moveCount else { return }
            playlist = info
            isLoading = false
        } catch {
            if error.isCancellation { return }
            self.error = error
            isLoading = false
        }
    }

    /// The playlist as saved in the database: header from the playlist row,
    /// songs from playlist_song_map joined with the song table.
    private func localInfo(entity: PlaylistEntity) async throws -> PlaylistDetailInfo {
        let songs = try await DatabaseService.shared.fetchAll(
            SongEntity.self,
            sql: """
                SELECT s.* FROM song s
                INNER JOIN playlist_song_map m ON m.song_id = s.id
                WHERE m.playlist_id = ?
                ORDER BY m.position, m.id
                """,
            arguments: [playlistId]
        )
        let songItems = songs.toSongItems()
        var info = PlaylistDetailInfo(
            title: entity.name,
            authorName: nil,
            authorBrowseId: nil,
            authorAvatarUrl: nil,
            descriptionText: nil,
            songCount: songItems.count,
            duration: songItems.reduce(0) { $0 + $1.duration },
            thumbnailUrl: entity.thumbnailUrl,
            playlistId: playlistId,
            songs: songItems
        )
        if let cachedHeader { info.apply(cachedHeader) }
        return info
    }

    private func loadAutoPlaylist(route: AutoPlaylistRoute) async {
        autoLoadGeneration += 1
        let generation = autoLoadGeneration
        // A new sort or new songs change the rows in place.
        if playlist == nil { isLoading = true }
        error = nil
        do {
            let (title, entities) = try await autoPlaylistSongs(route)
            guard generation == autoLoadGeneration else { return }
            var songs = entities.toSongItems()
            // Fill durations already cached. Rows resolve the rest themselves
            // (SongRowView's DurationResolver), so the list doesn't wait on the network.
            for i in songs.indices where songs[i].duration <= 0 {
                if let cached = DurationCache.get(songs[i].videoId), cached > 0 {
                    songs[i].duration = cached
                }
            }
            playlist = PlaylistDetailInfo(
                title: title,
                authorName: nil,
                authorBrowseId: nil,
                authorAvatarUrl: nil,
                descriptionText: nil,
                songCount: songs.count,
                duration: songs.reduce(0) { $0 + $1.duration },
                thumbnailUrl: autoRoute == .likedSongs ? LikedCover.address : nil,
                playlistId: "",
                songs: songs
            )
            isLoading = false
        } catch {
            guard generation == autoLoadGeneration, !error.isCancellation else { return }
            self.error = error
            isLoading = false
        }
    }

    /// The title and stored songs of Liked Songs, Uploaded or My Top, in the chosen sort or period.
    private func autoPlaylistSongs(_ route: AutoPlaylistRoute) async throws -> (title: String, songs: [SongEntity]) {
        switch route {
        case .likedSongs:
            return ("Liked Songs", try await DatabaseService.shared.fetchAllLikedSongs(sort: autoSongSort))
        case .uploaded:
            return ("Uploaded", try await DatabaseService.shared.fetchUploadedSongs(sort: autoSongSort))
        case .topSongs(let limit):
            await SyncBridge.mutations.repairOrphanSongs()
            let songs = autoTopPeriod == .allTime
                ? try await DatabaseService.shared.fetchTopSongs(limit: limit)
                : try await DatabaseService.shared.fetchTopSongs(limit: limit, from: autoTopPeriod.dateFrom, to: Date())
            return ("My Top \(limit)", songs)
        }
    }
}
