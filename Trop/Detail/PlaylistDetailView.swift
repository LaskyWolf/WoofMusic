//
//  PlaylistDetailView.swift
//  Trop
//
//  Created by 686udjie on 03/07/2026.
//

import SwiftUI
import GRDB

// MARK: - View Model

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
            let browseId = playlistId.hasPrefix("VL") ? playlistId : "VL\(playlistId)"
            let (firstPage, rows) = try await SyncBridge.playlistDetail.fetchPlaylistRows(playlistId: playlistId)
            guard moves == moveCount else { return }
            var parsed = Self.parsePlaylistDetail(firstPage: firstPage, rows: rows, playlistId: playlistId)
            // Keep the saved cover when the header has none, so the art doesn't switch to a mosaic.
            if parsed.thumbnailUrl == nil { parsed.thumbnailUrl = playlist?.thumbnailUrl ?? saved?.thumbnailUrl }

            // Show the playlist first, then save it: 200+ rows take a while to write.
            playlist = parsed
            hasCheckedOrder = false
            isLoading = false
            PlaylistHeaderCache.store(parsed, for: playlistId)
            // Its own task: leaving the page must not roll back a save in progress.
            await Task { await persist(parsed, rows: rows, browseId: browseId) }.value
        } catch {
            // Leaving the page cancels the load: keep isLoading so the next appear retries.
            if error.isCancellation { return }
            // A saved copy stays on screen when the refresh fails.
            if playlist == nil { self.error = error }
            isLoading = false
        }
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
            if !isRestoringOrder {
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
            if isRestoringOrder, move == moveCount {
                await fetch()
                isRestoringOrder = false
            }
        }
    }

    /// YouTube can show a playlist sorted, such as newest first, and keep another order for moves.
    /// A move can bring that one back, so after the first move this puts the page's order on YouTube.
    private func keepOrder(_ rowIds: [String?]) async throws {
        let (firstPage, rows) = try await SyncBridge.playlistDetail.fetchPlaylistRows(playlistId: playlistId)
        let saved = Self.parsePlaylistDetail(firstPage: firstPage, rows: rows, playlistId: playlistId).songs.map(\.setVideoId)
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
        let setVideoIds = Self.setVideoIds(rows)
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
        isLoading = true
        error = nil
        do {
            let entities: [SongEntity]
            let title: String
            switch route {
            case .likedSongs:
                title = "Liked Songs"
                entities = try await DatabaseService.shared.fetchAllLikedSongs(sort: autoSongSort)
            case .topSongs(let limit):
                title = "My Top \(limit)"
                await SyncBridge.mutations.repairOrphanSongs()
                if autoTopPeriod == .allTime {
                    entities = try await DatabaseService.shared.fetchTopSongs(limit: limit)
                } else {
                    entities = try await DatabaseService.shared.fetchTopSongs(limit: limit, from: autoTopPeriod.dateFrom, to: Date())
                }
            }
            guard generation == autoLoadGeneration else { return }
            var songs = entities.toSongItems()

            // Fill durations already cached. Rows resolve the rest themselves
            // (SongRowView's DurationResolver), so the list doesn't wait on the network.
            for i in songs.indices where songs[i].duration <= 0 {
                if let cached = DurationCache.get(songs[i].videoId), cached > 0 {
                    songs[i].duration = cached
                }
            }

            let totalDuration = songs.reduce(0) { $0 + $1.duration }

            playlist = PlaylistDetailInfo(
                title: title,
                authorName: nil,
                authorBrowseId: nil,
                authorAvatarUrl: nil,
                descriptionText: nil,
                songCount: songs.count,
                duration: totalDuration,
                thumbnailUrl: nil,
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
}

// MARK: - Parser

extension PlaylistDetailViewModel {
    /// Parses InnerTube browse JSON into a PlaylistDetailInfo.
    /// Extracts header metadata (title, author, song count, duration, thumbnail, description)
    /// from musicDetailHeaderRenderer on the first page, and songs from the
    /// track rows collected across every continuation page.
    /// Branch count is inherent to tolerant InnerTube JSON parsing.
    /// videoId → playlistSetVideoId, the per-row id YouTube needs to remove a song.
    static func setVideoIds(_ rows: [[String: Any]]) -> [String: String] {
        var ids: [String: String] = [:]
        for row in rows {
            guard let renderer = row["musicResponsiveListItemRenderer"] as? [String: Any],
                  let item = renderer["playlistItemData"] as? [String: Any],
                  let videoId = item["videoId"] as? String,
                  let setVideoId = item["playlistSetVideoId"] as? String else { continue }
            ids[videoId] = ids[videoId] ?? setVideoId
        }
        return ids
    }

    static func parsePlaylistDetail(firstPage json: [String: Any], rows: [[String: Any]], playlistId: String) -> PlaylistDetailInfo {
        var title = "Unknown Playlist"
        var authorName: String?
        var authorBrowseId: String?
        var authorAvatarUrl: String?
        var descriptionText: String?
        var songCount = 0
        var duration = 0
        var thumbnailUrl: String?
        var songs: [SongItem] = []

        let firstTabSectionInner = BrowseLens.firstSectionItem(json)
        let firstTabSection = firstTabSectionInner
            .flatMap { $0["itemSectionRenderer"] as? [String: Any] }
            .flatMap { ($0["contents"] as? [[String: Any]])?.first }
            ?? firstTabSectionInner

        let headerRenderer: [String: Any]? =
            firstTabSection?["musicResponsiveHeaderRenderer"] as? [String: Any]
            ?? (firstTabSection?["musicEditablePlaylistDetailHeaderRenderer"] as? NSDictionary)
                .flatMap { ($0 as? [String: Any]) }
                .flatMap { ($0["header"] as? NSDictionary) as? [String: Any] }
                .flatMap {
                    ($0["musicDetailHeaderRenderer"] as? [String: Any])
                        ?? $0["musicResponsiveHeaderRenderer"] as? [String: Any]
                }
            ?? (json["header"] as? [String: Any]).flatMap {
                $0["musicDetailHeaderRenderer"] as? [String: Any]
                ?? $0["musicResponsiveHeaderRenderer"] as? [String: Any]
            }

        if let detailHeader = headerRenderer {
            title = InnerTubeJSON.runsText(detailHeader["title"] as? [String: Any]) ?? title
            thumbnailUrl = InnerTubeJSON.musicThumbnailURL(detailHeader)

            descriptionText = detailHeader["description"]
                .flatMap { $0 as? [String: Any] }
                .flatMap { InnerTubeJSON.runsText($0) }

            // Author from straplineTextOne
            if let strapline = detailHeader["straplineTextOne"] as? [String: Any],
               let runs = strapline["runs"] as? [[String: Any]],
               let firstRun = runs.first,
               let text = firstRun["text"] as? String {
                authorName = text
                authorBrowseId = (firstRun["navigationEndpoint"] as? [String: Any])
                    .flatMap { $0["browseEndpoint"] as? [String: Any] }
                    .flatMap { $0["browseId"] as? String }
            }

            // Author from facepile (editable/self-authored playlists)
            if authorName == nil,
               let facepile = detailHeader["facepile"] as? [String: Any],
               let stack = facepile["avatarStackViewModel"] as? [String: Any] {
                authorName = (stack["text"] as? [String: Any])?["content"] as? String
                authorBrowseId = (stack["rendererContext"] as? [String: Any])
                    .flatMap { $0["commandContext"] as? [String: Any] }
                    .flatMap { $0["onTap"] as? [String: Any] }
                    .flatMap { $0["innertubeCommand"] as? [String: Any] }
                    .flatMap { $0["browseEndpoint"] as? [String: Any] }
                    .flatMap { $0["browseId"] as? String }
                if let avatars = stack["avatars"] as? [[String: Any]],
                   let firstAvatar = avatars.first,
                   let vm = firstAvatar["avatarViewModel"] as? [String: Any],
                   let image = vm["image"] as? [String: Any],
                   let sources = image["sources"] as? [[String: Any]],
                   let firstSource = sources.first,
                   let url = firstSource["url"] as? String {
                    authorAvatarUrl = url
                } else {
                    Log.parser.debug("facepile found but failed to extract avatar URL")
                    Log.parser.debug("facepile stack keys: \(stack.keys)")
                    if let avatars = stack["avatars"] {
                        Log.parser.debug("avatars type: \(type(of: avatars))")
                    }
                }
            }

            // Author from subtitle runs (fallback)
            if authorName == nil,
               let subtitle = detailHeader["subtitle"] as? [String: Any],
               let runs = subtitle["runs"] as? [[String: Any]] {
                for run in runs {
                    guard let text = run["text"] as? String else { continue }
                    let trimmed = text.trimmingCharacters(in: .whitespaces)
                    if trimmed.isEmpty || trimmed == "•" { continue }
                    if let navEndpoint = run["navigationEndpoint"] as? [String: Any],
                       let bind = navEndpoint["browseEndpoint"] as? [String: Any],
                       let bid = bind["browseId"] as? String {
                        authorName = trimmed; authorBrowseId = bid; break
                    } else if authorName == nil {
                        authorName = trimmed
                    }
                }
            }

            // Song count / duration from secondSubtitle
            if let secondSubtitle = detailHeader["secondSubtitle"] as? [String: Any],
               let runs = secondSubtitle["runs"] as? [[String: Any]] {
                for run in runs {
                    guard let text = run["text"] as? String else { continue }
                    let trimmed = text.trimmingCharacters(in: .whitespaces)
                    if trimmed.contains("song") || trimmed.contains("Song") ||
                       trimmed.contains("track") || trimmed.contains("Track") ||
                       trimmed.contains("video") || trimmed.contains("Video") {
                        if let count = trimmed.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap(Int.init).first {
                            songCount = count
                        }
                    } else if let parsed = DurationFormat.parseClock(trimmed) ?? DurationFormat.parseSpoken(trimmed) {
                        // "1:14:05", "30 minutes" or "1 hour, 14 minutes"
                        duration = parsed
                    }
                }
            }
        }

        // --- Songs ---
        // Rows were collected across every continuation page by the caller;
        // continuation markers are already stripped.
        let ownerAvatarUrl = (headerRenderer?["facepile"] as? [String: Any])
            .flatMap { $0["avatarStackViewModel"] as? [String: Any] }
            .flatMap { ($0["avatars"] as? [[String: Any]])?.first }
            .flatMap { $0["avatarViewModel"] as? [String: Any] }
            .flatMap { ($0["image"] as? [String: Any])?["sources"] as? [[String: Any]] }
            .flatMap { $0.first?["url"] as? String }
        let panelEndpoint = (((headerRenderer?["facepile"] as? [String: Any])?["avatarStackViewModel"] as? [String: Any])?["rendererContext"] as? [String: Any])
            .flatMap { $0["commandContext"] as? [String: Any] }
            .flatMap { $0["onTap"] as? [String: Any] }
            .flatMap { $0["innertubeCommand"] as? [String: Any] }
            .flatMap { $0["showEngagementPanelEndpoint"] as? [String: Any] }
        let panelParams = (panelEndpoint?["globalConfiguration"] as? [String: Any])?["params"] as? String
        // Same check as ytmusicapi's parse_playlist_header_meta.
        let isCollaborative = (panelEndpoint?["identifier"] as? [String: Any])?["tag"] as? String == "PAplaylist_collaborate"
        let avatarUrls = ((headerRenderer?["facepile"] as? [String: Any])?["avatarStackViewModel"] as? [String: Any])
            .flatMap { $0["avatars"] as? [[String: Any]] }?
            .compactMap { avatar in
                ((((avatar["avatarViewModel"] as? [String: Any])?["image"] as? [String: Any])?["sources"] as? [[String: Any]])?.first)?["url"] as? String
            } ?? []
        for itemDict in rows {
            if let renderer = itemDict["musicResponsiveListItemRenderer"] as? [String: Any],
               var song = SongItem.from(renderer) {
                song.addedBy = PlaylistContributor.from(renderer, ownerAvatarUrl: ownerAvatarUrl)
                song.setVideoId = (renderer["playlistItemData"] as? [String: Any])?["playlistSetVideoId"] as? String
                songs.append(song)
            }
        }

        // Use actual song data for total duration (more precise than header)
        if songCount == 0 { songCount = songs.count }
        let songDuration = songs.reduce(0) { $0 + $1.duration }
        if songDuration > 0 {
            duration = songDuration
        }

        return PlaylistDetailInfo(
            title: title,
            authorName: authorName,
            authorBrowseId: authorBrowseId,
            authorAvatarUrl: authorAvatarUrl,
            descriptionText: descriptionText,
            songCount: songCount,
            duration: duration,
            thumbnailUrl: thumbnailUrl,
            playlistId: playlistId,
            songs: songs,
            collaboratorAvatarUrls: isCollaborative || avatarUrls.count > 1 ? avatarUrls : [],
            collaboratorsPanelParams: panelParams,
            isEditable: firstTabSection?["musicEditablePlaylistDetailHeaderRenderer"] != nil
                || (json["header"] as? [String: Any])?["musicEditablePlaylistDetailHeaderRenderer"] != nil,
            isCollaborative: isCollaborative
        )
    }
}

// MARK: - View

struct PlaylistDetailView: View {
    let playlistId: String
    @State private var viewModel: PlaylistDetailViewModel
    @State private var playlistEntity: PlaylistEntity?
    @State private var showAddSongs = false
    @State private var deleteError: String?
    @State private var selection = SongSelection()

    @Environment(\.dismiss) private var dismiss
    /// Compact in phone landscape, where the header moves to a side column.
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    init(playlistId: String) {
        self.playlistId = playlistId
        _viewModel = State(initialValue: PlaylistDetailViewModel(playlistId: playlistId))
    }

    init(autoPlaylistRoute: AutoPlaylistRoute) {
        self.playlistId = ""
        _viewModel = State(initialValue: PlaylistDetailViewModel(autoPlaylistRoute: autoPlaylistRoute))
    }

    var isEditable: Bool {
        (playlistEntity?.isEditable == true || viewModel.playlist?.isEditable == true) && viewModel.autoRoute == nil
    }

    /// Renaming, the cover, sync and deleting belong to the owner. On a shared
    /// playlist that is the author; collaborators can only change the songs.
    var ownsPlaylist: Bool {
        guard isEditable else { return false }
        guard viewModel.isCollaborative else { return true }
        return viewModel.playlist?.authorName == AccountState.shared.accountName
    }

    /// Owners and collaborators can add, remove and move songs; only owners delete the playlist.
    var canEditSongs: Bool {
        isEditable || (viewModel.isCollaborative && viewModel.autoRoute == nil)
    }

    var body: some View {
        DetailStateContainer(
            isLoading: viewModel.isLoading,
            error: viewModel.error,
            data: viewModel.playlist,
            noun: "playlist",
            isList: true,
            retry: { await viewModel.load() }
        ) { playlist in
            playlistContent(for: playlist)
        }
        .scrollingBackdrop(url: coverUrl)
        .detailSideHeader(url: coverUrl) {
            if let playlist = viewModel.playlist, !viewModel.isLoading { header(for: playlist) }
        }
        .detailBarTitle(
            viewModel.playlist?.title ?? "",
            pinnedTitle: selection.isActive ? "\(selection.selected.count) selected" : nil
        )
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: selection.selected)
        .toolbar { toolbarContent }
        .sheet(isPresented: $showAddSongs) {
            AddSongToPlaylistView(playlistId: playlistId) {
                await viewModel.load()
            }
        }
        .task {
            guard viewModel.isLoading else { return }
            await fetchEntity()
            await viewModel.load()
            await fetchEntity()
        }
        .alert("Couldn't delete playlist", isPresented: Binding(
            get: { deleteError != nil },
            set: { if !$0 { deleteError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(deleteError ?? "")
        }
        .alert("Couldn't change playlist", isPresented: Binding(
            get: { viewModel.editError != nil },
            set: { if !$0 { viewModel.editError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.editError ?? "")
        }
    }

    // MARK: - Multi-select

    private var songs: [SongItem] { viewModel.playlist?.songs ?? [] }

    private var coverUrl: String? {
        viewModel.playlist?.thumbnailUrl ?? songs.first.flatMap {
            DownloadCovers.shared.address(for: $0.videoId, url: $0.thumbnailUrl)
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if selection.isActive {
            SongSelectionToolbar(
                selection: selection,
                songs: songs,
                onRemove: canEditSongs ? { picked in Task { await removeSongs(picked) } } : nil
            )
        } else {
            ToolbarItemGroup(placement: .primaryAction) {
                if !songs.isEmpty {
                    Button("Select", systemImage: "checkmark.circle") { selection.begin() }
                }
                if canEditSongs {
                    Button("Add Songs", systemImage: "plus") { showAddSongs = true }
                }
            }
        }
    }

    private func fetchEntity() async {
        guard !playlistId.isEmpty else { return }
        playlistEntity = try? await DatabaseService.shared.fetchOne(PlaylistEntity.self, key: playlistId)
    }

    private func deletePlaylist() async {
        do {
            try await PlaylistRemoval.remove(playlistId: playlistId, owned: ownsPlaylist)
            dismiss()
        } catch {
            Log.playlistDetail.error("Failed to delete playlist: \(error)")
            deleteError = error.localizedDescription
        }
    }

    @ViewBuilder
    private func playlistContent(for playlist: PlaylistDetailInfo) -> some View {
        if verticalSizeClass != .compact {
            header(for: playlist)
                .padding(.bottom, 8)
                .bareListRow()
        }

        if viewModel.autoRoute != nil {
            sortControls
                .bareListRow()
        }

        if playlist.songs.isEmpty {
            DetailEmptyLabel(text: "No songs found")
                .frame(maxWidth: .infinity)
                .bareListRow()
        } else {
            songList(for: playlist)
        }
    }

    @ViewBuilder
    private func header(for playlist: PlaylistDetailInfo) -> some View {
        VStack(spacing: 10) {
            DetailHeaderCard(meta: kindLine(for: playlist), title: playlist.title) {
                cover(for: playlist)
            } secondary: {
                if !playlist.collaboratorAvatarUrls.isEmpty || playlist.authorName != nil {
                    PlaylistPeopleChip(playlist: playlist)
                        .padding(.top, 4)
                }
                DownloadedSongsLabel(songs: playlist.songs)
            } buttons: {
                PlaylistActionsMenu(
                    playlist: playlist,
                    onSync: { Task { await viewModel.load(); await fetchEntity() } },
                    isOwned: ownsPlaylist,
                    onDelete: viewModel.autoRoute == nil ? { Task { await deletePlaylist() } } : nil
                ) {
                    HeaderRoundIcon(systemImage: "ellipsis")
                        .accessibilityLabel("More options")
                }

                HeaderPlayButtons(onShuffle: { shufflePlay(playlist) }, onPlay: { playAll(playlist) })
            }

            // Description (only if fetched, no fallback)
            if let desc = playlist.descriptionText, !desc.isEmpty {
                Text(desc)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, DesignTokens.screenHPadding + 4)
            }
        }
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity)
    }

    /// Playlist art, else a mosaic or the first song's art, else a gradient.
    @ViewBuilder
    private func cover(for playlist: PlaylistDetailInfo) -> some View {
        // The mosaic shows four tiles at most: stop there instead of walking every song.
        let songArtwork = Array(playlist.songs.lazy
            .compactMap { DownloadCovers.shared.address(for: $0.videoId, url: $0.thumbnailUrl) }
            .prefix(4))
        if let url = playlist.thumbnailUrl ?? (songArtwork.count >= 4 ? nil : songArtwork.first) {
            AsyncImageView(url: url)
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.cardRadius, style: .continuous))
        } else if songArtwork.count >= 4 {
            ArtworkMosaicView(urls: songArtwork, size: DesignTokens.artLarge)
        } else {
            RoundedRectangle(cornerRadius: DesignTokens.cardRadius, style: .continuous)
                .fill(LinearGradient(colors: [.blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(
                    Image(systemName: "music.note.list")
                        .font(.system(size: 40))
                        .foregroundColor(.white.opacity(0.8))
                )
        }
    }

    @ViewBuilder
    private var sortControls: some View {
        HStack {
            Spacer()
            switch viewModel.autoRoute {
            case .likedSongs:
                Picker("Sort", selection: Binding(
                    get: { viewModel.autoSongSort },
                    set: { viewModel.autoSongSort = $0 }
                )) {
                    ForEach(LibrarySongSort.allCases) { sort in
                        Text(sort.displayName).tag(sort)
                    }
                }
                .pickerStyle(.menu)
                .onChange(of: viewModel.autoSongSort) {
                    Task { await viewModel.load() }
                }
            case .topSongs:
                Picker("Period", selection: Binding(
                    get: { viewModel.autoTopPeriod },
                    set: { viewModel.autoTopPeriod = $0 }
                )) {
                    ForEach(TopPeriod.allCases) { period in
                        Text(period.displayName).tag(period)
                    }
                }
                .pickerStyle(.menu)
                .onChange(of: viewModel.autoTopPeriod) {
                    Task { await viewModel.load() }
                }
            case nil:
                EmptyView()
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func songList(for playlist: PlaylistDetailInfo) -> some View {
        let rows = SongListRow.rows(playlist.songs)
        return ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
            let song = row.song
            HStack(spacing: 0) {
                SongRowView(
                    song: song,
                    artSize: DesignTokens.artSmall, artRadius: DesignTokens.cardRadius,
                    onTap: { selection.isActive ? selection.toggle(song) : playSong(song, in: playlist) },
                    onNavigate: { AppRouter.shared.open($0) },
                    isSelecting: selection.isActive,
                    isSelected: selection.selected.contains(song.videoId),
                    onSelect: { selection.begin(with: song) },
                    onRemove: canEditSongs ? { Task { await removeSongs([song]) } } : nil
                )
                if canMove(song) {
                    ReorderGrip(title: song.title) {
                        viewModel.moveSong(from: [index], to: max(index - 1, 0))
                    } onMoveDown: {
                        viewModel.moveSong(from: [index], to: min(index + 2, rows.count))
                    }
                }
            }
            .songSelectionEdge(selection, row: row)
            .bareListRow()
            .moveDisabled(!canMove(song))
        }
        .onMove(perform: canEditSongs && !selection.isActive ? { viewModel.moveSong(from: $0, to: $1) } : nil)
    }

    private func canMove(_ song: SongItem) -> Bool {
        canEditSongs && !selection.isActive && viewModel.canMove(song)
    }

    private func removeSongs(_ songs: [SongItem]) async {
        for song in songs {
            let maps = (try? await DatabaseService.shared.fetchAll(
                PlaylistSongMap.self,
                sql: "SELECT * FROM playlist_song_map WHERE playlist_id = ? AND song_id = ? LIMIT 1",
                arguments: [playlistId, song.videoId]
            )) ?? []
            // A song added to a playlist on this iPhone has no row id, and needs none.
            guard let setVideoId = song.setVideoId ?? maps.first?.setVideoId ?? (viewModel.isLocal ? "" : nil) else { continue }
            do {
                try await PlaylistSongEdits.remove(songId: song.videoId, setVideoId: setVideoId, from: playlistId)
            } catch {
                Log.playlistDetail.error("Failed to remove \(song.videoId) from \(playlistId): \(error)")
                viewModel.editError = error.localizedDescription
            }
        }
        await viewModel.load()
    }

    // MARK: - Actions

    private func playAll(_ playlist: PlaylistDetailInfo) {
        PlaybackQueue.play(playlist.songs, log: Log.playlistDetail, context: "playAll")
    }

    private func shufflePlay(_ playlist: PlaylistDetailInfo) {
        PlaybackQueue.playShuffled(playlist.songs, log: Log.playlistDetail, context: "shufflePlay")
    }

    private func playSong(_ song: SongItem, in playlist: PlaylistDetailInfo) {
        PlaybackQueue.play(song, in: playlist.songs, log: Log.playlistDetail, context: "playSong")
    }

    // MARK: - Helpers

    /// Builds the kind line, like "Playlist · 50 songs · 3:25:10".
    private func kindLine(for playlist: PlaylistDetailInfo) -> String {
        var parts = ["Playlist"]
        if playlist.songCount > 0 { parts.append("\(playlist.songCount) song\(playlist.songCount != 1 ? "s" : "")") }
        if playlist.duration > 0 { parts.append(playlist.duration.formattedDuration) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Add Song to Playlist Sheet

struct AddSongToPlaylistView: View {
    let playlistId: String
    let onDone: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var songs: [SongEntity] = []
    @State private var searchText = ""
    @State private var isLoading = true
    @State private var addingIds = Set<String>()
    @State private var addError: String?

    private var filteredSongs: [SongEntity] {
        if searchText.isEmpty { return songs }
        let q = searchText.lowercased()
        return songs.filter {
            $0.title.lowercased().contains(q) ||
            ($0.artistName?.lowercased().contains(q) ?? false)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView("Loading songs...")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if songs.isEmpty {
                    ContentUnavailableView(
                        "No songs found",
                        systemImage: "music.note",
                        description: Text("Songs you like will appear here")
                    )
                } else {
                    List {
                        ForEach(filteredSongs, id: \.id) { song in
                            HStack(spacing: 12) {
                                AsyncImageView(url: song.thumbnailUrl, videoId: song.id)
                                    .frame(width: 40, height: 40)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(song.title)
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                        .lineLimit(1)
                                    if let artist = song.artistName {
                                        Text(artist)
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                    }
                                }

                                Spacer()

                                if addingIds.contains(song.id) {
                                    ProgressView()
                                } else {
                                    Button("Add") {
                                        Task { await addSong(song) }
                                    }
                                    .font(.subheadline)
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                }
                            }
                            .padding(.vertical, 2)
                            .listRowSeparator(.hidden)
                        }
                    }
                    .searchable(text: $searchText, prompt: "Search songs")
                }
            }
            .navigationTitle("Add Songs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                await loadSongs()
            }
            .alert("Couldn't add song", isPresented: Binding(
                get: { addError != nil },
                set: { if !$0 { addError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(addError ?? "")
            }
        }
    }

    private func loadSongs() async {
        defer { isLoading = false }
        do {
            // Fetch songs that have actual titles
            songs = try await DatabaseService.shared.fetchAll(
                SongEntity.self,
                sql: "SELECT * FROM song WHERE title != '' ORDER BY create_date DESC LIMIT 200"
            )
        } catch {
            if error.isCancellation { return }
            Log.addSong.error("Failed to load songs: \(error)")
        }
    }

    private func addSong(_ song: SongEntity) async {
        addingIds.insert(song.id)
        do {
            try await PlaylistSongEdits.add(songId: song.id, to: playlistId)
            await onDone()
            dismiss()
        } catch {
            Log.addSong.error("Failed to add song: \(error)")
            addError = error.localizedDescription
        }
        addingIds.remove(song.id)
    }
}

// MARK: - People chip

/// Who made the playlist, in one glass capsule: overlapping avatars (owner
/// first and crowned, at most 3) and a name. A solo playlist links to its
/// author's page; a shared one opens a sheet listing everyone with their role.
private struct PlaylistPeopleChip: View {
    let playlist: PlaylistDetailInfo

    @State private var people: [PlaylistCollaborator] = []
    @State private var hasLoadedPeople = false
    @State private var showPeople = false
    /// Profile picked in the sheet, opened once the sheet is gone.
    @State private var pickedChannel: String?

    private var isShared: Bool { !playlist.collaboratorAvatarUrls.isEmpty }

    /// Owner and head count saved by the last visit's collaborators list.
    private var saved: PlaylistHeaderSnapshot? { PlaylistHeaderCache.snapshot(for: playlist.playlistId) }

    private var avatarUrls: [String?] {
        if isShared { return playlist.collaboratorAvatarUrls.map { Optional($0) } }
        return [playlist.authorAvatarUrl]
    }

    /// Shared playlist with no owner name yet, from the list or a past visit.
    private var isPlaceholder: Bool {
        isShared && people.isEmpty && saved?.ownerName == nil && !hasLoadedPeople
    }

    private var label: String {
        guard isShared else { return playlist.authorName ?? "" }
        guard let owner = people.first?.name ?? saved?.ownerName else {
            // Redacted while loading; shown as text only when the list failed.
            return hasLoadedPeople ? "Shared playlist" : "Owner + 1"
        }
        // The facepile can hold fewer avatars than people; the fetched list is exact.
        let total = max(people.count, saved?.peopleCount ?? 0, playlist.collaboratorAvatarUrls.count)
        return total > 1 ? "\(owner) + \(total - 1)" : owner
    }

    var body: some View {
        Group {
            if isShared, let params = playlist.collaboratorsPanelParams {
                Button { showPeople = true } label: { chip(tappable: true) }
                    .accessibilityLabel("\(label), shared playlist")
                    .sheet(isPresented: $showPeople, onDismiss: openPickedChannel) { peopleSheet }
                    .task(id: params) {
                        let fetched = await PlaylistCollaborators.fetch(params: params)
                        withAnimation(.easeInOut(duration: 0.2)) {
                            people = fetched
                            hasLoadedPeople = true
                        }
                        if let owner = fetched.first?.name {
                            PlaylistHeaderCache.storePeople(owner: owner, count: fetched.count, for: playlist.playlistId)
                        }
                    }
            } else if !isShared, let authorId = playlist.authorBrowseId {
                NavigationLink(value: DetailRoute.artist(browseId: authorId)) { chip(tappable: false) }
            } else {
                chip(tappable: false)
            }
        }
        // Same press as the header's round buttons, for both kinds of chip.
        .buttonStyle(ZoomPressStyle(scale: 0.92))
    }

    private func chip(tappable: Bool) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: -6) {
                ForEach(Array(avatarUrls.prefix(3).enumerated()), id: \.offset) { index, url in
                    avatar(url, size: 20)
                        .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 1.5))
                        // The facepile lists the owner first.
                        .overlay { if isShared && index == 0 { OwnerCrown(size: 20) } }
                }
            }
            Text(label)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .redacted(reason: isPlaceholder ? .placeholder : [])
                .contentTransition(.opacity)
            if tappable {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.leading, 4)
        .padding(.trailing, 10)
        .padding(.vertical, 4)
        .glassEffect(.regular, in: Capsule())
    }

    /// The facepile URL for the person at `index` when the facepile lists
    /// everyone, so the sheet shows the images the chip already loaded.
    private func avatarUrl(for person: PlaylistCollaborator, at index: Int) -> String? {
        let facepile = playlist.collaboratorAvatarUrls
        return facepile.count == people.count ? facepile[index] : person.avatarUrl
    }

    private var peopleSheet: some View {
        NavigationStack {
            List {
                ForEach(Array(people.enumerated()), id: \.offset) { index, person in
                    Button {
                        pickedChannel = person.channelId
                        showPeople = false
                    } label: {
                        personRow(person, at: index)
                    }
                    .disabled(person.channelId == nil)
                    .accessibilityHint(person.channelId == nil ? "" : "Opens their profile")
                }
            }
            .overlay {
                if people.isEmpty {
                    if hasLoadedPeople {
                        Text("Couldn't load the people on this playlist.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ProgressView()
                    }
                }
            }
            .navigationTitle("Collaborators")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private func personRow(_ person: PlaylistCollaborator, at index: Int) -> some View {
        HStack(spacing: 12) {
            avatar(avatarUrl(for: person, at: index), size: 36)
                .overlay { if person.isOwner { OwnerCrown(size: 36) } }
            Text(person.name)
                .foregroundStyle(.primary)
                .lineLimit(1)
            if person.name == AccountState.shared.accountName {
                Text("(you)")
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(person.isOwner ? "Owner" : "Editor")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if person.channelId != nil {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .contentShape(Rectangle())
    }

    private func openPickedChannel() {
        guard let channel = pickedChannel else { return }
        pickedChannel = nil
        AppRouter.shared.open(.artist(browseId: channel))
    }

    @ViewBuilder
    private func avatar(_ url: String?, size: CGFloat) -> some View {
        if let url {
            AsyncImageView(url: url)
                .frame(width: size, height: size)
                .clipShape(Circle())
        } else {
            Image(systemName: "person.circle.fill")
                .resizable()
                .foregroundStyle(.secondary)
                .frame(width: size, height: size)
        }
    }
}

/// `CollaboratorIcon`'s crown for a SwiftUI avatar of side `size`: same
/// tilt, colour and place (centred on the top edge, near the left).
private struct OwnerCrown: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "crown.fill")
            .resizable()
            .scaledToFit()
            .foregroundStyle(Color(.systemYellow))
            .frame(width: size * 0.59, height: size * 0.47)
            .rotationEffect(.radians(-0.5))
            .position(x: size * 0.18, y: 0)
            .accessibilityHidden(true)
    }
}

enum CollaboratorIcon {
    /// Round picture for a menu row; the owner gets a tilted gold crown on the top left.
    static func make(avatar: UIImage?, crowned: Bool) -> UIImage {
        let canvas = CGSize(width: 44, height: 44)
        let face = CGRect(x: 5, y: 8, width: 34, height: 34)
        return UIGraphicsImageRenderer(size: canvas).image { context in
            context.cgContext.saveGState()
            UIBezierPath(ovalIn: face).addClip()
            if let avatar {
                avatar.draw(in: face)
            } else {
                UIColor.systemGray3.setFill()
                UIRectFill(face)
            }
            context.cgContext.restoreGState()
            guard crowned,
                  let crown = UIImage(systemName: "crown.fill")?.withTintColor(.systemYellow, renderingMode: .alwaysOriginal)
            else { return }
            context.cgContext.translateBy(x: 11, y: 8)
            context.cgContext.rotate(by: -0.5)
            crown.draw(in: CGRect(x: -10, y: -8, width: 20, height: 16))
        }
    }
}
