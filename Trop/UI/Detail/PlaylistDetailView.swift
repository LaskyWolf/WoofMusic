//
//  PlaylistDetailView.swift
//  Trop
//
//  Created by 686udjie on 03/07/2026.
//

import SwiftUI
import GRDB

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
        .modifier(UploadsPage(isOn: viewModel.autoRoute == .uploaded) { await viewModel.load() })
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
        .coverPageStyle(
            // Liked Songs and the like have no id of their own.
            id: playlistId.isEmpty ? "auto:\(viewModel.playlist?.title ?? "")" : playlistId,
            url: coverUrl,
            title: viewModel.playlist?.title
        ) { title in
            PageFacts(
                id: viewModel.playlist?.playlistId ?? playlistId, title: title,
                artists: songs.compactMap(\.artists.first?.name), songs: songs.map(\.title)
            )
        }
    }

    // MARK: - Multi-select

    private var songs: [SongItem] { viewModel.playlist?.songs ?? [] }

    private var coverUrl: String? {
        LikedCover.address(for: playlistId) ?? viewModel.playlist?.thumbnailUrl ?? songs.first.flatMap {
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
                if viewModel.autoRoute == .uploaded { UploadButton() }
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
            DetailEmptyLabel(text: viewModel.autoRoute == .uploaded
                ? "Tap + to upload your own MP3, M4A, FLAC, OGG, Opus or WMA files to YouTube Music." : "No songs found")
                .frame(maxWidth: .infinity)
                .bareListRow()
        } else {
            songList(for: playlist)
        }
    }

    @ViewBuilder
    private func header(for playlist: PlaylistDetailInfo) -> some View {
        VStack(spacing: 10) {
            DetailHeaderCard(meta: Self.kindLine(for: playlist), title: playlist.title) {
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
                    onDelete: viewModel.autoRoute == nil ? { Task { await deletePlaylist() } } : nil,
                    sharesSongLinks: viewModel.autoRoute != nil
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
                    .pageInk(soft: true)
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
        switch Self.coverArt(thumbnailUrl: LikedCover.address(for: playlistId) ?? playlist.thumbnailUrl, songArtwork: songArtwork) {
        case .image(let url):
            AsyncImageView(url: url)
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.cardRadius, style: .continuous))
        case .mosaic(let urls):
            ArtworkMosaicView(urls: urls, size: DesignTokens.artLarge)
        case .gradient:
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
            case .likedSongs, .uploaded:
                Picker("Sort", selection: Binding(
                    get: { viewModel.autoSongSort },
                    set: { viewModel.autoSongSort = $0 }
                )) {
                    ForEach(LibrarySongSort.allCases) { sort in
                        Text(sort.displayName.localized).tag(sort)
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
                        Text(period.displayName.localized).tag(period)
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

    /// What the header cover shows.
    enum CoverArt: Equatable {
        case image(String)
        case mosaic([String])
        case gradient
    }

    /// The playlist's art; else four song covers as a mosaic; else the one song cover there is; else a gradient.
    static func coverArt(thumbnailUrl: String?, songArtwork: [String]) -> CoverArt {
        if let url = thumbnailUrl ?? (songArtwork.count >= 4 ? nil : songArtwork.first) { return .image(url) }
        if songArtwork.count >= 4 { return .mosaic(songArtwork) }
        return .gradient
    }

    /// Builds the kind line, like "Playlist · 50 songs · 3:25:10".
    static func kindLine(for playlist: PlaylistDetailInfo) -> String {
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
    @Environment(\.pageLook) private var look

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
                // A link would get the list row's own arrow.
                Button { AppRouter.shared.open(.artist(browseId: authorId)) } label: { chip(tappable: false) }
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
                        .overlay(Circle().stroke(look?.ground.color ?? Color(.systemBackground), lineWidth: 1.5))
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
