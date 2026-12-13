//
//  AlbumDetailView.swift
//  Trop
//
//  Created by 686udjie on 03/07/2026.
//

import SwiftUI

// MARK: - View Model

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

// MARK: - View

struct AlbumDetailView: View {
    let browseId: String
    @State private var viewModel: AlbumDetailViewModel
    @State private var selection = SongSelection()

    @Environment(\.dismiss) private var dismiss
    /// Compact in phone landscape, where the header moves to a side column.
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    init(browseId: String) {
        self.browseId = browseId
        _viewModel = State(initialValue: AlbumDetailViewModel(browseId: browseId))
    }

    var body: some View {
        DetailStateContainer(
            isLoading: viewModel.isLoading,
            error: viewModel.error,
            data: viewModel.album,
            noun: "album",
            retry: { await viewModel.load() }
        ) { album in
            albumContent(for: album)
        }
        .detailSideHeader(url: viewModel.album?.thumbnailUrl) {
            if let album = viewModel.album, !viewModel.isLoading { header(for: album) }
        }
        .detailBarTitle(
            viewModel.album?.title ?? "",
            pinnedTitle: selection.isActive ? "\(selection.selected.count) selected" : nil
        )
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: selection.selected)
        .toolbar {
            if selection.isActive {
                SongSelectionToolbar(selection: selection, songs: viewModel.album?.songs ?? [])
            } else if let songs = viewModel.album?.songs, !songs.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button("Select", systemImage: "checkmark.circle") { selection.begin() }
                }
            }
        }
        .task {
            guard viewModel.isLoading else { return }
            await viewModel.load()
        }
    }

    @ViewBuilder
    private func albumContent(for album: AlbumDetailInfo) -> some View {
        LazyVStack(spacing: 0) {
            if verticalSizeClass != .compact {
                header(for: album)
                    .padding(.bottom, 8)
            }

            if album.songs.isEmpty {
                DetailEmptyLabel(text: "No songs found")
            } else {
                songList(for: album)
            }
        }
    }

    @ViewBuilder
    private func header(for album: AlbumDetailInfo) -> some View {
        DetailHeaderCard(meta: Self.kindLine(for: album), title: album.title) {
            AsyncImageView(url: album.thumbnailUrl)
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.cardRadius, style: .continuous))
        } secondary: {
            // Clickable artist names
            if !album.artists.isEmpty {
                HStack(spacing: 0) {
                    ForEach(Array(album.artists.enumerated()), id: \.offset) { i, artist in
                        if i > 0 {
                            Text(", ")
                        }
                        if let artistId = artist.id {
                            NavigationLink(value: DetailRoute.artist(browseId: artistId)) {
                                Text(artist.name)
                            }
                            .buttonStyle(.plain)
                        } else {
                            Text(artist.name)
                        }
                    }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            DownloadedSongsLabel(songs: album.songs)
        } buttons: {
            Menu {
                Button(
                    viewModel.isSaved ? "Remove from Library" : "Save to Library",
                    systemImage: viewModel.isSaved ? "bookmark.slash" : "bookmark"
                ) { Task { await viewModel.toggleSave() } }
                if let url = URL(string: "https://music.youtube.com/browse/\(album.browseId)") {
                    ShareLink(item: url) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                }
                Section {
                    SongsMenuActions(songs: album.songs)
                }
                .disabled(album.songs.isEmpty)
            } label: {
                HeaderRoundIcon(systemImage: "ellipsis")
                    .accessibilityLabel("More options")
            }
            .menuOrder(.fixed)
            .bouncesOnTap()

            HeaderPlayButtons(onShuffle: { shufflePlay(album) }, onPlay: { playAll(album) })
        }
        .detailHeaderBackdrop(url: album.thumbnailUrl)
    }

    @ViewBuilder
    private func songList(for album: AlbumDetailInfo) -> some View {
        // Lazy, like the playlist list: a plain VStack builds every row at once.
        LazyVStack(spacing: 0) {
            ForEach(SongListRow.rows(album.songs)) { row in
                let song = row.song
                SongRowView(
                    song: song,
                    artSize: DesignTokens.artSmall, artRadius: DesignTokens.cardRadius,
                    onTap: { selection.isActive ? selection.toggle(song) : playSong(song, in: album) },
                    onNavigate: { AppRouter.shared.open($0) },
                    isSelecting: selection.isActive,
                    isSelected: selection.selected.contains(song.videoId),
                    onSelect: { selection.begin(with: song) }
                )
                .songSelectionEdge(selection, row: row)
            }
        }
    }

    // MARK: - Actions

    private func playAll(_ album: AlbumDetailInfo) {
        PlaybackQueue.play(album.songs, log: Log.albumDetail, context: "Playing from album \(album.title)")
    }

    private func shufflePlay(_ album: AlbumDetailInfo) {
        PlaybackQueue.playShuffled(album.songs, log: Log.albumDetail, context: "Shuffle playing from album \(album.title)")
    }

    private func playSong(_ song: SongItem, in album: AlbumDetailInfo) {
        PlaybackQueue.play(song, in: album.songs, log: Log.albumDetail, context: "Playing \(song.title)")
    }

    // MARK: - Helpers

    /// Builds the kind line, like "Album · 2024 · 12 songs · 45:30".
    static func kindLine(for album: AlbumDetailInfo) -> String {
        var parts = ["Album"]
        if let year = album.year { parts.append("\(year)") }
        if album.songCount > 0 { parts.append("\(album.songCount) song\(album.songCount != 1 ? "s" : "")") }
        if album.duration > 0 { parts.append(album.duration.formattedDuration) }
        return parts.joined(separator: " · ")
    }
}
