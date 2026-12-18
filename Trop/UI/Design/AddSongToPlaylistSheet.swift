//
//  AddSongToPlaylistSheet.swift
//  Trop
//

import GRDB
import SwiftUI

/// Lets the user pick which playlist to add `song` to, or create a new one.
struct AddSongToPlaylistSheet: View {
    let songs: [SongItem]

    init(song: SongItem) { songs = [song] }
    init(songs: [SongItem]) { self.songs = songs }
    @Environment(\.dismiss) private var dismiss

    @State private var playlists: [PlaylistEntity] = []
    @State private var songCounts: [String: Int] = [:]
    @State private var isLoading = true
    @State private var addedTo: Set<String> = []
    @State private var showNewPlaylistAlert = false
    @State private var newPlaylistTitle = ""
    @State private var isCreating = false

    var body: some View {
        NavigationStack {
            Group {
                content
            }
            .navigationTitle("Add to Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        newPlaylistTitle = ""
                        showNewPlaylistAlert = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("New playlist")
                }
            }
            .textPrompt(
                "New Playlist",
                isPresented: $showNewPlaylistAlert,
                placeholder: "Playlist name",
                text: $newPlaylistTitle,
                okTitle: "Create",
                message: newPlaylistMessage
            ) {
                Task { await createAndAdd() }
            }
            .task { await loadPlaylists() }
        }
        .appSheetChrome()
    }

    @ViewBuilder
    private var content: some View {
        if isLoading {
            // Same rows and insets as the playlist list below.
            VStack(spacing: 0) {
                ForEach(0..<6, id: \.self) { _ in
                    ShimmerMediaRow()
                        .padding(.horizontal, 16)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else if playlists.isEmpty {
            ContentUnavailableView(
                "No Playlists",
                systemImage: "music.note.list",
                description: Text("Create one below to start collecting songs.")
            )
        } else {
            List(playlists, id: \.id) { playlist in
                playlistRow(playlist)
            }
            .listStyle(.plain)
        }
    }

    private func playlistRow(_ playlist: PlaylistEntity) -> some View {
        let isAdded = addedTo.contains(playlist.id)
        return Button {
            addTo(playlist)
        } label: {
            HStack(spacing: 12) {
                MediaListRow(
                    url: playlist.thumbnailUrl,
                    title: playlist.name,
                    subtitle: (songCounts[playlist.id] ?? playlist.remoteSongCount).map { "\($0) songs" }
                )
                if isAdded {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(.green)
                }
            }
        }
        .accessibilityAddTraits(isAdded ? .isSelected : [])
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
    }

    private var newPlaylistMessage: Text {
        songs.count == 1 ? Text("Adds “\(songs[0].title)” once created.") : Text("Adds \(songs.count) songs once created.")
    }

    private func loadPlaylists() async {
        playlists = (try? await DatabaseService.shared.fetchPlaylists(limit: 100)) ?? []
        songCounts = (try? await Self.fetchSongCounts()) ?? [:]
        isLoading = false
    }

    /// Saved songs per playlist, counted like the Library list.
    private static func fetchSongCounts() async throws -> [String: Int] {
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
        return Dictionary(uniqueKeysWithValues: rows)
    }

    private func addTo(_ playlist: PlaylistEntity) {
        guard !addedTo.contains(playlist.id) else { return }
        Task {
            do {
                for song in songs {
                    try await PlaylistSongEdits.add(songId: song.videoId, to: playlist.id)
                }
                addedTo.insert(playlist.id)
                Haptics.success()
            } catch {
                addedTo.remove(playlist.id)
            }
        }
    }

    private func createAndAdd() async {
        let title = newPlaylistTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !isCreating else { return }
        isCreating = true
        defer { isCreating = false }
        do {
            let playlistId = try await SyncBridge.mutations.createPlaylist(title: title)
            for song in songs {
                try await PlaylistSongEdits.add(songId: song.videoId, to: playlistId)
            }
            await loadPlaylists()
            addedTo.insert(playlistId)
        } catch {
            // Leave the sheet open so the user can retry.
        }
    }
}
