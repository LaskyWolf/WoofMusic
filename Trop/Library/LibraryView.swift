//
//  LibraryView.swift
//  Trop
//
//  Created by 686udjie on 05/07/2026.
//

import Combine
import SwiftUI
import GRDB

struct LibraryView: View {
    @Environment(SettingsStore.self) private var settings
    @State private var artists: [ArtistEntity] = []
    @State private var playlists: [PlaylistEntity] = []
    @State private var albums: [AlbumEntity] = []
    @State private var podcasts: [PodcastEntity] = []
    @State private var isLoading = true
    @State private var selectedFilter: LibraryFilter?
    @State private var showCreateDialog = false
    @State private var playlistToDelete: PlaylistEntity?
    @State private var playlistSongCounts: [String: Int] = [:]
    /// Playlists with every song saved on this iPhone.
    @State private var playlistToRemoveDownloads: PlaylistEntity?

    @Bindable private var router = AppRouter.shared
    /// Shared by this tab's covers and the pages they open, for the zoom transition.
    @Namespace private var coverZoom

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    private var isLandscape: Bool { verticalSizeClass == .compact }

    private let accountState = AccountState.shared

    /// Equal columns, two on a phone and three on iPad; covers fill the column.
    /// Beside landscape's left column, as many as fit: usually four.
    /// Cells align to the top, so one- and two-line titles keep the covers in line.
    private var gridColumns: [GridItem] {
        // Checked first: in landscape a large iPhone has the same width class as an iPad.
        if isLandscape { return [GridItem(.adaptive(minimum: 90), spacing: 16, alignment: .top)] }
        let count = horizontalSizeClass == .regular ? 3 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: count)
    }
    private var isList: Bool { settings.libraryLayout == .list }
    /// Full-width rows shrink less on press than grid cards.
    private var pressScale: CGFloat { isList ? 0.98 : 0.94 }

    enum LibraryFilter: String, CaseIterable {
        case playlists = "Playlists"
        case albums = "Albums"
        case artists = "Artists"
        case podcasts = "Podcasts"

        var icon: String {
            switch self {
            case .playlists: "music.note.list"
            case .albums: "square.stack"
            case .artists: "music.mic"
            case .podcasts: "antenna.radiowaves.left.and.right"
            }
        }
    }

    /// Landscape always shows one section, picked in its left column.
    private var landscapeFilter: LibraryFilter { selectedFilter ?? .playlists }

    var body: some View {
        NavigationStack(path: $router.libraryPath) {
            VStack(spacing: 0) {
                Group {
                    if isLoading {
                        librarySkeleton
                    } else {
                        feedContent
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .tabHeader {
                TabHeaderView(
                    title: "Library",
                    path: $router.libraryPath,
                    onAdd: { showCreateDialog = true }
                ) {
                    // Landscape picks a section in the left column instead.
                    if !isLandscape { filterBar }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .detailRouteDestinations()
            .sheet(isPresented: $showCreateDialog) {
                NewPlaylistSheet(onCreated: { await loadContent() })
            }
            .task {
                // Runs on every appear, so coming back from a playlist deleted there reloads too.
                await loadContent()
                guard accountState.isLoggedIn else { return }
                Task { await SyncBridge.checkAndSyncIfStale() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .libraryDidChange)) { _ in
                Task { await loadContent() }
            }
            .refreshable {
                await SyncBridge.forceFullSync()
                await loadContent()
            }
            .destructiveConfirm(
                playlistToDelete?.isEditable == false ? "Remove from Library" : "Delete Playlist",
                isPresented: .init(
                    get: { playlistToDelete != nil },
                    set: { if !$0 { playlistToDelete = nil } }
                ),
                message: Text(playlistToDelete?.isEditable == false
                    ? "Remove \"\(playlistToDelete?.name ?? "")\" from your library?"
                    : "Are you sure you want to delete \"\(playlistToDelete?.name ?? "")\"?"),
                confirmTitle: playlistToDelete?.isEditable == false ? "Remove" : "Delete"
            ) {
                if let p = playlistToDelete {
                    Task { await deletePlaylist(p) }
                }
            }
            .destructiveConfirm(
                "Remove Downloads?",
                isPresented: .init(
                    get: { playlistToRemoveDownloads != nil },
                    set: { if !$0 { playlistToRemoveDownloads = nil } }
                ),
                message: Text("Remove offline copies of \"\(playlistToRemoveDownloads?.name ?? "")\" from your device? The playlist stays in your library."),
                confirmTitle: "Remove Downloads"
            ) {
                if let p = playlistToRemoveDownloads {
                    Task { await removeDownloads(of: p) }
                }
            }
        }
        .coverZoomNamespace(coverZoom)
    }

    // MARK: - Filter Bar

    private var filterBar: some View {
        FilterChipBar(
            items: LibraryFilter.allCases,
            id: \.self,
            title: \.rawValue,
            isSelected: { selectedFilter == $0 },
            onTap: { filter in
                selectedFilter = selectedFilter == filter ? nil : filter
            }
        )
    }

    // MARK: - Feed Content

    private var feedContent: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if !isLandscape { LibraryShortcuts() }
                LibraryDownloadCard()

                switch isLandscape ? landscapeFilter : selectedFilter {
                case .some(let filter):
                    if isLandscape, count(of: filter) == 0 {
                        ContentUnavailableView("No \(filter.rawValue) Yet", systemImage: filter.icon)
                    } else {
                        section(filter)
                    }
                case nil:
                    ForEach(LibraryFilter.allCases, id: \.self) { section($0) }
                }
            }
            .scrollsToTopOnTabReselect(1) { selectedFilter = nil }
        }
        .scrollIndicators(.automatic)
        .miniPlayerTracksScroll()
        .sideColumn(isShown: isLandscape, width: LibraryShortcuts.columnWidth) {
            VStack(spacing: 0) {
                LibraryShortcuts()
                sectionPicker
            }
            .scrollsToTopOnTabReselect(1)
        }
    }

    @ViewBuilder
    private func section(_ filter: LibraryFilter) -> some View {
        switch filter {
        case .playlists: playlistsSection
        case .albums: if !albums.isEmpty { albumsSection }
        case .artists: if !artists.isEmpty { artistsSection }
        case .podcasts: if !podcasts.isEmpty { podcastsSection }
        }
    }

    private func count(of filter: LibraryFilter) -> Int {
        switch filter {
        case .playlists: playlists.count
        case .albums: albums.count
        case .artists: artists.count
        case .podcasts: podcasts.count
        }
    }

    /// Landscape's list of sections, below the shortcuts.
    private var sectionPicker: some View {
        VStack(spacing: 0) {
            ForEach(LibraryFilter.allCases, id: \.self) { filter in
                let isSelected = filter == landscapeFilter
                Button {
                    Haptics.selection()
                    selectedFilter = filter
                } label: {
                    pickerRow(filter, isSelected: isSelected)
                }
                .buttonStyle(ZoomPressStyle(scale: 0.98))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, DesignTokens.screenHPadding)
        .padding(.bottom, DesignTokens.sectionGap)
    }

    private func pickerRow(_ filter: LibraryFilter, isSelected: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: filter.icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Color(.systemGray), in: .rect(cornerRadius: 7, style: .continuous))
            Text(filter.rawValue)
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Text("\(count(of: filter))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 44)
        .background(isSelected ? Color(.systemGray5) : Color.clear, in: .rect(cornerRadius: 10, style: .continuous))
        .contentShape(.rect)
    }

    // MARK: - Playlists (Auto + User)

    private var playlistsSection: some View {
        librarySection(title: "Playlists", count: playlists.count) {
            ForEach(playlists, id: \.id) { playlist in
                let route = DetailRoute.playlist(playlistId: playlist.id)
                NavigationLink(value: route) {
                    itemCell(
                        url: playlist.thumbnailUrl,
                        title: playlist.name,
                        subtitle: playlistSongCounts[playlist.id].map { "\($0) songs" },
                        isPlaylist: true,
                        zoomRoute: route
                    )
                }
                .buttonStyle(ZoomPressStyle(scale: pressScale))
                .playlistCardMenu(id: playlist.id) {
                    Section {
                        if DownloadedCollections.shared.hasDownloads(playlistId: playlist.id) {
                            Button("Remove Downloads", systemImage: "trash", role: .destructive) {
                                playlistToRemoveDownloads = playlist
                            }
                            .tint(.red)
                        }
                        Button(role: .destructive) {
                            playlistToDelete = playlist
                        } label: {
                            Label(playlist.isEditable ? "Delete" : "Remove from Library", systemImage: "trash")
                        }
                        .tint(.red)
                    }
                }
            }
        }
    }

    // MARK: - Artists

    private var artistsSection: some View {
        librarySection(title: "Artists", count: artists.count) {
            ForEach(artists, id: \.id) { artist in
                NavigationLink(value: DetailRoute.artist(browseId: artist.id)) {
                    if isList {
                        listRow(
                            url: artist.thumbnailUrl,
                            title: artist.name,
                            subtitle: artist.isPodcastChannel ? "Podcast Channel" : "Artist",
                            artistKindOf: artist.isPodcastChannel ? nil : artist.name,
                            isCircular: true
                        )
                    } else {
                        ArtistCircleCell(thumbnailUrl: artist.thumbnailUrl, name: artist.name, size: nil)
                    }
                }
                .buttonStyle(ZoomPressStyle(scale: pressScale))
                .artistCardMenu(browseId: artist.id)
            }
        }
    }

    // MARK: - Albums

    private var albumsSection: some View {
        librarySection(title: "Albums", count: albums.count) {
            ForEach(albums, id: \.id) { album in
                let route = DetailRoute.album(browseId: album.id)
                NavigationLink(value: route) {
                    itemCell(
                        url: album.thumbnailUrl,
                        title: album.title,
                        subtitle: isList
                            ? "Album"
                            : (album.songCount > 0 ? "\(album.songCount) songs" : nil),
                        detail: albumDetails(album),
                        zoomRoute: route
                    )
                }
                .buttonStyle(ZoomPressStyle(scale: pressScale))
                .albumCardMenu(browseId: album.id)
            }
        }
    }

    // MARK: - Podcasts

    private var podcastsSection: some View {
        librarySection(title: "Podcasts", count: podcasts.count) {
            ForEach(podcasts, id: \.id) { podcast in
                NavigationLink(value: DetailRoute.podcast(browseId: podcast.id)) {
                    itemCell(
                        url: podcast.thumbnailUrl,
                        title: podcast.name,
                        // The library stores no author, so the row names the kind.
                        subtitle: isList ? "Podcast" : nil
                    )
                }
                .buttonStyle(ZoomPressStyle(scale: pressScale))
            }
        }
    }

    // MARK: - Components

    private func librarySection<Content: View>(
        title: String,
        count: Int,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.titleContentGap) {
            sectionTitle(title, count: count)

            if isList {
                LazyVStack(spacing: 0) {
                    content()
                }
            } else {
                LazyVGrid(columns: gridColumns, spacing: 16) {
                    content()
                }
                .padding(.horizontal, DesignTokens.screenHPadding)
            }
        }
        .padding(.bottom, DesignTokens.sectionGap)
    }

    private func sectionTitle(_ title: String, count: Int? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title3)
                .fontWeight(.bold)
            Spacer()
            if let count {
                Text("\(count)")
                    .font(.callout)
                    .fontWeight(.medium)
                    .foregroundStyle(.secondary)
            }
        }
        // Same box as `NavigationTitleView` on Home and Explore.
        .padding(.horizontal, DesignTokens.screenHPadding)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func itemCell(
        url: String?,
        title: String,
        subtitle: String?,
        detail: String? = nil,
        isPlaylist: Bool = false,
        zoomRoute: DetailRoute? = nil
    ) -> some View {
        if isList {
            listRow(url: url, title: title, subtitle: subtitle, detail: detail, isCircular: false,
                    zoomRoute: zoomRoute)
        } else {
            MediaGridCell(thumbnailUrl: url, title: title, subtitle: subtitle, size: nil, opensPage: false,
                          isPlaylist: isPlaylist, zoomRoute: zoomRoute)
        }
    }

    private func listRow(
        url: String?, title: String, subtitle: String?, artistKindOf: String? = nil, detail: String? = nil,
        isCircular: Bool, zoomRoute: DetailRoute? = nil
    ) -> some View {
        MediaListRow(
            url: url, title: title, subtitle: subtitle, artistKindOf: artistKindOf, detail: detail, isCircular: isCircular,
            artSize: DesignTokens.artSmall, zoomRoute: zoomRoute
        )
            .padding(.horizontal, DesignTokens.screenHPadding)
    }

    /// "12 songs • 45:30" from what the library stores (it keeps no artist or year).
    private func albumDetails(_ album: AlbumEntity) -> String? {
        var parts: [String] = []
        if album.songCount > 0 { parts.append("\(album.songCount) songs") }
        if album.duration > 0 { parts.append(album.duration.formattedDuration) }
        return parts.isEmpty ? nil : parts.joined(separator: " • ")
    }

    // MARK: - Loading Skeleton

    /// Same order as `feedContent`: the three shortcut tiles, then
    /// sections in the layout chosen in Settings (grid or list).
    /// Landscape has the tiles and the section picker at the left, and one section.
    private var librarySkeleton: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !isLandscape { LibraryShortcutsSkeleton() }

                ForEach(0..<(isLandscape ? 1 : 2), id: \.self) { _ in
                    VStack(alignment: .leading, spacing: DesignTokens.titleContentGap) {
                        ShimmerSectionTitle(width: 130)
                        if isList {
                            VStack(spacing: 0) {
                                ForEach(0..<6, id: \.self) { _ in
                                    ShimmerMediaRow(artSize: DesignTokens.artSmall)
                                        .padding(.horizontal, DesignTokens.screenHPadding)
                                }
                            }
                        } else {
                            LazyVGrid(columns: gridColumns, spacing: 16) {
                                ForEach(0..<(isLandscape ? 8 : 6), id: \.self) { _ in gridCellSkeleton }
                            }
                            .padding(.horizontal, DesignTokens.screenHPadding)
                        }
                    }
                    .padding(.bottom, DesignTokens.sectionGap)
                }
            }
        }
        .scrollIndicators(.hidden)
        .sideColumn(isShown: isLandscape, width: LibraryShortcuts.columnWidth) {
            VStack(spacing: 0) {
                LibraryShortcutsSkeleton()
                ForEach(LibraryFilter.allCases, id: \.self) { _ in pickerRowSkeleton }
            }
        }
        .allowsHitTesting(false)
        .shimmerClock()
    }

    private var pickerRowSkeleton: some View {
        HStack(spacing: 10) {
            ShimmerBlock(width: 28, height: 28, radius: 7)
            ShimmerBlock(width: 90, height: 14, radius: 4)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DesignTokens.screenHPadding + 10)
        .frame(height: 44)
    }

    /// A grid cell's placeholder: a cover filling the column and two text lines.
    private var gridCellSkeleton: some View {
        VStack(alignment: .leading, spacing: DesignTokens.cardInnerSpacing) {
            ShimmerFill(radius: DesignTokens.cardRadius)
                .aspectRatio(1, contentMode: .fit)
            ShimmerBlock(width: 110, height: 14, radius: 4)
            ShimmerBlock(width: 70, height: 12, radius: 4)
        }
    }

    // MARK: - Data Loading

    private func loadContent() async {
        do {
            async let artistsFetch = DatabaseService.shared.fetchAll(
                ArtistEntity.self,
                sql: "SELECT * FROM artist WHERE bookmarked_at IS NOT NULL ORDER BY name"
            )
            async let playlistsFetch = DatabaseService.shared.fetchAll(
                PlaylistEntity.self,
                sql: "SELECT * FROM playlist WHERE bookmarked_at IS NOT NULL ORDER BY name"
            )
            async let albumsFetch = DatabaseService.shared.fetchAllAlbums()
            async let podcastsFetch = DatabaseService.shared.fetchAllPodcasts()
            // This runs on every appear: assign only what changed, since each
            // assignment redraws the whole library.
            let newArtists = try await artistsFetch
            if artists != newArtists { artists = newArtists }
            let newPlaylists = try await playlistsFetch.filter { !PlaylistEntity.hiddenIds.contains($0.id) }
            if playlists != newPlaylists { playlists = newPlaylists }
            let newAlbums = try await albumsFetch
            if albums != newAlbums { albums = newAlbums }
            let newPodcasts = try await podcastsFetch.filter { !PlaylistEntity.hiddenIds.contains($0.id) }
            if podcasts != newPodcasts { podcasts = newPodcasts }

            let rows: [(String, Int)] = try await DatabaseService.shared.read { db in
                try Row.fetchAll(
                    db,
                    sql: "SELECT playlist_id, COUNT(*) as cnt "
                        + "FROM playlist_song_map "
                        + "WHERE EXISTS (SELECT 1 FROM song WHERE id = song_id) "
                        + "GROUP BY playlist_id"
                )
                .map { ($0["playlist_id"] as String, $0["cnt"] as Int) }
            }
            let newCounts = Dictionary(uniqueKeysWithValues: rows)
            if playlistSongCounts != newCounts { playlistSongCounts = newCounts }

            if isLoading { isLoading = false }
        } catch {
            // Leaving the tab cancels the load; the next appear runs it again.
            if error.isCancellation { return }
            Log.libraryView.error("Failed to load: \(error)")
            isLoading = false
        }
    }

    private func removeDownloads(of playlist: PlaylistEntity) async {
        let songIds = try? await DatabaseService.shared.read { db in
            try String.fetchAll(
                db,
                sql: "SELECT song_id FROM playlist_song_map WHERE playlist_id IN (?, ?)",
                arguments: [playlist.id, PlaylistSongEdits.bareId(playlist.id)]
            )
        }
        let manager = DownloadManager.shared
        // Includes songs still downloading, so they don't finish after the removal.
        for id in songIds ?? [] where manager.state(for: id) != .notStarted {
            await manager.delete(videoId: id)
        }
    }

    private func deletePlaylist(_ playlist: PlaylistEntity) async {
        do {
            try await PlaylistRemoval.remove(playlistId: playlist.id, owned: playlist.isEditable)
            await loadContent()
        } catch {
            Log.libraryView.error("Failed to delete playlist: \(error)")
        }
    }
}

// MARK: - New Playlist Sheet

/// Creating a playlist, local or synced: the Edit Playlist sheet's header and switch.
struct NewPlaylistSheet: View {
    let onCreated: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var syncWithYouTube = false
    @State private var coverImage: UIImage?
    @State private var isCreating = false
    @State private var error: Error?
    /// Set once the playlist exists, so a failed cover upload retries only
    /// the cover instead of creating a second playlist.
    @State private var createdId: String?

    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                PlaylistEditHeader(
                    name: $name,
                    coverImage: $coverImage,
                    currentUrl: nil,
                    canRemoveCover: coverImage != nil,
                    onRemoveCover: { coverImage = nil },
                    startsEditing: true
                )
                .fixedSize(horizontal: false, vertical: true)
                Form {
                    Section {
                        Toggle("Sync with YouTube Music", isOn: $syncWithYouTube)
                            .disabled(createdId != nil)
                    } footer: {
                        Text("Synced playlists live in your YouTube Music account. This can't be changed later.")
                    }

                    if let error {
                        Section {
                            Label(error.localizedDescription, systemImage: "exclamationmark.circle")
                                .foregroundStyle(.red)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .background(alignment: .top) { PlaylistEditBackdrop(coverImage: coverImage, currentUrl: nil) }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("New Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isCreating)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isCreating {
                        ProgressView()
                    } else {
                        Button(createdId == nil ? "Create" : "Retry", action: create)
                            .disabled(trimmedName.isEmpty)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(isCreating)
    }

    private func create() {
        guard !trimmedName.isEmpty, !isCreating else { return }
        isCreating = true
        Task {
            defer { isCreating = false }
            do {
                let id: String
                if let createdId {
                    id = createdId
                } else {
                    id = try await createPlaylist()
                    createdId = id
                }
                if let coverImage {
                    try await PlaylistCoverUploader.apply(coverImage, to: id)
                }
                await onCreated()
                dismiss()
            } catch {
                self.error = error
            }
        }
    }

    /// Creates the playlist and returns its id.
    private func createPlaylist() async throws -> String {
        if syncWithYouTube {
            return try await SyncBridge.mutations.createPlaylist(title: trimmedName)
        } else {
            let entity = PlaylistEntity(
                id: UUID().uuidString,
                browseId: nil,
                name: trimmedName,
                thumbnailUrl: nil,
                isEditable: true,
                bookmarkedAt: Date(),
                remoteSongCount: 0
            )
            try await DatabaseService.shared.insert(entity)
            return entity.id
        }
    }
}
