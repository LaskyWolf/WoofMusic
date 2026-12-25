//
//  DownloadsView.swift
//  Trop
//

import SwiftUI

struct DownloadsView: View {
    @Environment(SettingsStore.self) private var settings
    @ObservedObject private var downloadManager = DownloadManager.shared
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var showMoreSheet = false

    private var tracks: [DownloadedTrackEntity] { downloadManager.tracks }
    private var songs: [SongItem] { tracks.map { SongItem(entity: $0) } }
    private var covers: [String] {
        tracks.prefix(4).compactMap { DownloadCovers.shared.address(for: $0.id, url: $0.thumbnailUrl) }
    }
    private var activeDownloads: [(videoId: String, progress: Double)] {
        downloadManager.activeDownloads
    }
    private var failedDownloads: [(videoId: String, reason: String)] {
        downloadManager.failedDownloads
    }

    var body: some View {
        Group {
            if !downloadManager.isLoaded {
                LoadingStateView("Loading downloads…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .navigationTitle("Downloads")
            } else if tracks.isEmpty && activeDownloads.isEmpty && failedDownloads.isEmpty {
                emptyView
                    .navigationTitle("Downloads")
            } else {
                contentView
                    .detailBarTitle("Downloads")
            }
        }
        .background { PageGround(fallback: Color(.systemGroupedBackground)).ignoresSafeArea() }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if SongFiles.shared.isAdding {
                    ProgressView()
                        .accessibilityLabel("Adding songs")
                } else if AccountState.shared.isLoggedIn {
                    Menu("Add Songs", systemImage: "plus") { SongFilesMenuItems() }
                } else {
                    AddSongFilesButton()
                }
            }
        }
        // Not on the header: turning the iPhone replaces it, which would close the sheet.
        .sheet(isPresented: $showMoreSheet) {
            DownloadsMoreSheet(songs: songs)
        }
        .refreshable { await downloadManager.reload() }
        .task {
            if !downloadManager.isLoaded {
                await downloadManager.reload()
            }
        }
        .coverPageStyle(id: "downloads", url: covers.first, title: tracks.isEmpty ? nil : "Downloads") {
            PageFacts(id: "", title: $0, artists: songs.compactMap(\.artists.first?.name), songs: songs.map(\.title))
        }
    }

    private var emptyView: some View {
        ContentUnavailableView {
            PupLabel(title: "No Downloads Yet", page: .downloads)
        } description: {
            Text("Save songs for offline listening from the player menu, or enable auto-download when you like a track. You can also add songs from Files.")
        } actions: {
            AddSongFilesButton()
                .buttonStyle(.bordered)
            NavigationLink {
                DownloadSettingsView()
            } label: {
                Text("Download Settings")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(settings.accentColor)
        }
        .miniPlayerTracksScroll()
    }

    private var contentView: some View {
        // Built once per update: `songs` converts every track each time it is read.
        let songs = songs
        return ScrollView {
            LazyVStack(spacing: 0) {
                if verticalSizeClass != .compact {
                    header
                        .padding(.bottom, 8)
                }

                if !activeDownloads.isEmpty || !failedDownloads.isEmpty {
                    activeDownloadsSection
                }

                songList(songs)
            }
        }
        .scrollDisabled(!downloadManager.isLoaded)
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .miniPlayerTracksScroll()
        .detailSideHeader(url: covers.first) { header }
    }

    private var header: some View {
        PlaylistHeaderView(
            title: "Downloads",
            thumbnails: covers,
            songCount: tracks.count,
            duration: tracks.reduce(0) { $0 + $1.duration },
            accentColor: settings.accentColor,
            onPlay: playAll,
            onShuffle: shufflePlay,
            onMore: { showMoreSheet = true }
        )
    }

    private var activeDownloadsSection: some View {
        VStack(spacing: 0) {
            SectionLabel(title: "Downloading", systemImage: "arrow.down.to.line")
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            ForEach(activeDownloads, id: \.videoId) { item in
                ActiveDownloadRow(videoId: item.videoId, progress: item.progress)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
            }
            ForEach(failedDownloads, id: \.videoId) { item in
                ActiveDownloadRow(videoId: item.videoId, failure: item.reason)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
            }
        }
        .padding(.bottom, 16)
    }

    /// Rows sit directly in the parent `LazyVStack`, so only the visible ones are built.
    private func songList(_ songs: [SongItem]) -> some View {
        // No separators: the row's own vertical padding keeps songs apart.
        // Downloads are keyed by videoId, so it is unique here.
        ForEach(songs, id: \.videoId) { song in
            SongRowView(
                song: song,
                artSize: DesignTokens.artSmall,
                artRadius: DesignTokens.cardRadius,
                onTap: { playSong(song) },
                onNavigate: { AppRouter.shared.open($0) },
                showsDownloadBadge: false
            )
        }
    }

    private func playAll() {
        PlaybackQueue.play(songs, log: Log.player, context: "downloads")
    }

    private func shufflePlay() {
        PlaybackQueue.playShuffled(songs, log: Log.player, context: "downloads shuffle")
    }

    private func playSong(_ song: SongItem) {
        PlaybackQueue.play(song, in: songs, log: Log.player, context: "downloads song")
    }
}
