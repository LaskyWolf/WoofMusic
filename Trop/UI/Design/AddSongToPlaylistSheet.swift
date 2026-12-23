//
//  AddSongToPlaylistSheet.swift
//  Trop
//

import GRDB
import SwiftUI

/// Lets the user pick which playlist to add `songs` to, or create a new one.
/// A playlist that already has them is ticked and greyed out; tapping it takes them out again.
struct AddSongToPlaylistSheet: View {
    let songs: [SongItem]

    init(song: SongItem) { songs = [song] }
    init(songs: [SongItem]) { self.songs = songs }
    @Environment(\.dismiss) private var dismiss

    @State private var playlists: [PlaylistEntity] = []
    @State private var songCounts: [String: Int] = [:]
    @State private var isLoading = true
    /// Playlists that hold every one of `songs`, as saved on this iPhone.
    @State private var savedIn: Set<String> = []
    /// The songs of playlists that were never opened here, so have none saved.
    @State private var onlineSongs: [String: Set<String>] = [:]
    /// Playlists with a change on its way.
    @State private var changing: Set<String> = []
    @State private var problem: String?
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
            .task {
                await loadPlaylists()
                await checkUnopenedPlaylists()
            }
            .alert("Couldn't Change the Playlist", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(problem ?? "")
            }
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
        let isAdded = isAdded(to: playlist.id)
        return Button {
            toggle(playlist)
        } label: {
            HStack(spacing: 12) {
                MediaListRow(
                    url: playlist.thumbnailUrl,
                    title: playlist.name,
                    subtitle: (songCounts[playlist.id] ?? playlist.remoteSongCount).map { "\($0) songs" }
                )
                .greyedOut(isAdded)
                if changing.contains(playlist.id) {
                    ProgressView()
                } else if isAdded {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(.green)
                }
            }
        }
        .disabled(changing.contains(playlist.id))
        .accessibilityAddTraits(isAdded ? .isSelected : [])
        .accessibilityHint(isAdded ? Text("Removes from this playlist") : Text("Adds to this playlist"))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
    }

    private var newPlaylistMessage: Text {
        songs.count == 1 ? Text("Adds “\(songs[0].title)” once created.") : Text("Adds \(songs.count) songs once created.")
    }

    private func loadPlaylists() async {
        playlists = (try? await DatabaseService.shared.fetchPlaylists(limit: 100)) ?? []
        await refreshMembership()
        isLoading = false
    }

    private func refreshMembership() async {
        songCounts = (try? await Self.fetchSongCounts()) ?? [:]
        savedIn = (try? await PlaylistSongEdits.playlists(containing: songs.map(\.videoId))) ?? []
    }

    private func isAdded(to playlistId: String) -> Bool {
        savedIn.contains(playlistId) || onlineSongs[playlistId]?.isSuperset(of: songs.map(\.videoId)) == true
    }

    /// Asks YouTube Music for the songs of synced playlists that have none saved, one at a time.
    private func checkUnopenedPlaylists() async {
        for playlist in playlists where playlist.browseId != nil && songCounts[playlist.id] == nil {
            guard let ids = try? await PlaylistSongEdits.onlineRowIds(playlist.id) else { continue }
            guard !Task.isCancelled else { return }
            onlineSongs[playlist.id] = Set(ids.keys)
        }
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

    private func toggle(_ playlist: PlaylistEntity) {
        guard !changing.contains(playlist.id) else { return }
        let removes = isAdded(to: playlist.id)
        let ids = Set(songs.map(\.videoId))
        changing.insert(playlist.id)
        Task {
            do {
                for id in ids where removes {
                    try await PlaylistSongEdits.remove(songId: id, from: playlist.id)
                }
                for song in songs where !removes {
                    try await PlaylistSongEdits.add(songId: song.videoId, to: playlist.id)
                }
                if songCounts[playlist.id] == nil {
                    let before = onlineSongs[playlist.id] ?? []
                    onlineSongs[playlist.id] = removes ? before.subtracting(ids) : before.union(ids)
                }
                Haptics.success()
            } catch {
                problem = error.localizedDescription
            }
            await refreshMembership()
            changing.remove(playlist.id)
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
        } catch {
            // Leave the sheet open so the user can retry.
        }
    }
}
