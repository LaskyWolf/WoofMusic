//
//  PlaylistActionsMenu.swift
//  Trop
//
//  Created by 686udjie on 28/08/2026.
//

import SwiftUI

/// The playlist header's "⋯" button: a native pull-down menu. Edit opens
/// the Edit Playlist sheet (cover, name and sync) after the menu closes.
struct PlaylistActionsMenu<MenuLabel: View>: View {
    let playlist: PlaylistDetailInfo
    var onSync: (() -> Void)?
    /// Only playlists you own can be edited.
    var isOwned = false
    /// Shown as "Delete Playlist" for owned playlists and "Remove from Library" for saved ones.
    var onDelete: (() -> Void)?
    /// Liked Songs and Top Songs have no YouTube playlist: Share sends the song links.
    var sharesSongLinks = false
    @ViewBuilder var label: () -> MenuLabel

    @Environment(\.dismiss) private var dismissScreen
    @State private var showEdit = false
    @State private var showAddToPlaylist = false
    @State private var showRemoveDownloads = false
    @State private var showDelete = false

    var body: some View {
        Menu {
            ControlGroup {
                Button("Edit", systemImage: "pencil") { showEdit = true }
                    .disabled(!isOwned)
                    // The compact icon row keeps the accent colour when disabled.
                    .tint(isOwned ? SettingsStore.shared.accentColor : Color.gray)
                Button("Sync", systemImage: "arrow.triangle.2.circlepath") { onSync?() }
                    .disabled(onSync == nil)
                if sharesSongLinks {
                    ShareLink(item: songLinksText(playlist.songs)) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .disabled(playlist.songs.isEmpty)
                } else if let url = URL.playlistShareURL(id: playlist.playlistId) {
                    ShareLink(item: url) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                }
            }
            .controlGroupStyle(.compactMenu)

            Section {
                SongsMenuActions(songs: playlist.songs)
                Button("Add to a Playlist", systemImage: "text.badge.plus") { showAddToPlaylist = true }
                Button("Remove Downloads", systemImage: "trash", role: .destructive) {
                    showRemoveDownloads = true
                }
                .tint(.red)
            }
            .disabled(playlist.songs.isEmpty)

            if onDelete != nil {
                Section {
                    Button(isOwned ? "Delete Playlist" : "Remove from Library", systemImage: "trash", role: .destructive) {
                        showDelete = true
                    }
                    .tint(.red)
                }
            }
        } label: {
            label()
        }
        .menuOrder(.fixed)
        .bouncesOnTap()
        .sheet(isPresented: $showAddToPlaylist) {
            AddSongToPlaylistSheet(songs: playlist.songs)
        }
        .sheet(isPresented: $showEdit) {
            PlaylistEditSheet(playlist: playlist, onSaved: { onSync?() }, onUploaded: { dismissScreen() })
        }
        .destructiveConfirm(
            "Remove Downloads?",
            isPresented: $showRemoveDownloads,
            message: Text("Remove offline copies of this playlist’s songs from your device? The playlist stays in your library."),
            confirmTitle: "Remove Downloads",
            onConfirm: deleteAllDownloads
        )
        .destructiveConfirm(
            isOwned ? "Delete Playlist?" : "Remove from Library?",
            isPresented: $showDelete,
            message: Text(isOwned
                ? "Delete \"\(playlist.title)\"? This can't be undone."
                : "Remove \"\(playlist.title)\" from your library? The playlist itself stays on YouTube Music."),
            confirmTitle: isOwned ? "Delete" : "Remove",
            onConfirm: { onDelete?() }
        )
    }

    // MARK: - Actions

    private func deleteAllDownloads() {
        let dm = DownloadManager.shared
        for song in playlist.songs {
            Task { await dm.delete(videoId: song.videoId) }
        }
    }
}

/// Add to Queue and Download for a page's songs, shared by the playlist,
/// album and podcast "⋯" menus.
struct SongsMenuActions: View {
    let songs: [SongItem]

    var body: some View {
        Button("Add to Queue", systemImage: "text.append") {
            Haptics.success()
            NowPlaying.shared.appendToQueue(songs)
        }
        Button("Download", systemImage: "arrow.down.to.line") {
            DownloadManager.shared.download(songs: songs)
        }
    }
}
