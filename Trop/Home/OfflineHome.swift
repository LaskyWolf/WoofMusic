//
//  OfflineHome.swift
//  Trop
//

import GRDB
import SwiftUI

/// Home while offline: the Crate Dig game and the Library shortcuts, then everything that's saved on this iPhone.
struct OfflineHome: View {
    @ObservedObject private var downloads = DownloadManager.shared
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var playlists: [SavedPlaylist] = []
    @State private var game = CrateDigGame()

    private static let gameId = "crateDig"

    private var isLandscape: Bool { verticalSizeClass == .compact }

    private struct SavedPlaylist: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let songCount: Int
        /// Its first saved song, for the cover.
        let coverId: String
        let coverUrl: String?
    }

    private var songs: [SongItem] { downloads.tracks.map { SongItem(entity: $0) } }

    var body: some View {
        // Built once per update: `songs` converts every download each time it's read.
        let songs = songs
        ScrollViewReader { proxy in
            page(songs)
                // Dragging flips the records.
                .scrollDisabled(game.isPlaying)
                .onChange(of: game.isPlaying) { _, isPlaying in
                    if isPlaying { withAnimation(.smooth) { proxy.scrollTo(Self.gameId, anchor: .top) } }
                }
        }
        .sideColumn(isShown: isLandscape, width: LibraryShortcuts.columnWidth) {
            LibraryShortcuts()
                .scrollsToTopOnTabReselect(0)
        }
        .task(id: downloads.downloadedIds) { await loadPlaylists() }
        .onReceive(NotificationCenter.default.publisher(for: .libraryDidChange)) { _ in
            Task { await loadPlaylists() }
        }
    }

    private func page(_ songs: [SongItem]) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                CrateDigCard(game: game)
                    .id(Self.gameId)
                if !isLandscape { LibraryShortcuts() }
                if !playlists.isEmpty { playlistsSection }
                if !songs.isEmpty {
                    songsHeader(songs)
                    ForEach(songs, id: \.videoId) { song in
                        SongRowView(
                            song: song,
                            artSize: DesignTokens.artSmall,
                            artRadius: DesignTokens.cardRadius,
                            onTap: { PlaybackQueue.play(song, in: songs, log: Log.homeScreenView, context: "offline song") },
                            onNavigate: { AppRouter.shared.open($0) },
                            showsDownloadBadge: false
                        )
                    }
                } else if downloads.isLoaded {
                    emptyView
                }
            }
            .scrollsToTopOnTabReselect(0)
        }
        .miniPlayerTracksScroll()
    }

    private var playlistsSection: some View {
        HorizontalSection(title: "Saved Playlists") {
            LazyHStack(alignment: .top, spacing: DesignTokens.cardSpacing) {
                ForEach(playlists) { playlist in
                    let route = DetailRoute.playlist(playlistId: playlist.id)
                    NavigationLink(value: route) {
                        MediaGridCell(
                            thumbnailUrl: DownloadCovers.shared.address(for: playlist.coverId, url: playlist.coverUrl),
                            title: playlist.name,
                            subtitle: "\(playlist.songCount) saved",
                            isPlaylist: true,
                            zoomRoute: route
                        )
                    }
                    .buttonStyle(ZoomPressStyle())
                    .playlistCardMenu(id: playlist.id)
                }
            }
        }
    }

    private func songsHeader(_ songs: [SongItem]) -> some View {
        HStack(spacing: 12) {
            Text("Saved Songs")
                .font(.title3.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            HeaderPlayButtons(
                onShuffle: { PlaybackQueue.playShuffled(songs, log: Log.homeScreenView, context: "offline shuffle") },
                onPlay: { PlaybackQueue.play(songs, log: Log.homeScreenView, context: "offline play all") }
            )
        }
        .padding(.horizontal, DesignTokens.screenHPadding)
        .padding(.bottom, DesignTokens.titleContentGap)
    }

    private var emptyView: some View {
        ContentUnavailableView {
            PupLabel(title: "Nothing Saved Yet", page: .downloads)
        } description: {
            Text("Songs you download play here without a connection. You can also add songs from Files now.")
        } actions: {
            AddSongFilesButton()
                .buttonStyle(.bordered)
                .disabled(SongFiles.shared.isAdding)
        }
    }

    private func loadPlaylists() async {
        let saved = try? await DatabaseService.shared.read { db in
            // With one MIN, SQLite takes d's columns from the row with the lowest position.
            try Row.fetchAll(db, sql: """
                SELECT p.id, p.name, COUNT(*) AS songs, MIN(m.position), d.id AS cover_id, d.thumbnail_url
                FROM playlist p
                JOIN playlist_song_map m ON m.playlist_id = p.id
                JOIN downloaded_track d ON d.id = m.song_id
                WHERE p.bookmarked_at IS NOT NULL
                GROUP BY p.id ORDER BY p.bookmarked_at DESC
                """)
                .map {
                    SavedPlaylist(
                        id: $0["id"], name: $0["name"], songCount: $0["songs"],
                        coverId: $0["cover_id"], coverUrl: $0["thumbnail_url"]
                    )
                }
                .filter { !PlaylistEntity.hiddenIds.contains($0.id) }
        }
        if let saved, saved != playlists { playlists = saved }
    }
}

/// Takes Home's title while offline: a pup asleep next to the word Offline, on a grey badge
/// that grows and shrinks with its breath. With no room for the word, the pup is there alone.
struct OfflineTitle: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathes = false

    private static let breathScale = 1.035
    private static let radius: CGFloat = 16

    var body: some View {
        ViewThatFits(in: .horizontal) {
            badge {
                SleepingPup()
                Text("Offline")
                    .font(.title.weight(.heavy))
                    .lineLimit(1)
            }
            badge { SleepingPup() }
        }
        .scaleEffect(breathes ? Self.breathScale : 1)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: SleepingPup.zCycle / 2).repeatForever(autoreverses: true)) { breathes = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Offline")
        .accessibilityAddTraits(.isHeader)
    }

    private func badge<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 10) { content() }
            .padding(.leading, 10)
            .padding(.trailing, 16)
            .padding(.vertical, 5)
            .background(Color(.systemGray5), in: .rect(cornerRadius: Self.radius, style: .continuous))
    }
}

/// The pup curled up asleep, with z's in the accent colour floating up from its head.
private struct SleepingPup: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathes = false

    /// The part of the drawing the pup fills, in its own units.
    private static let box = CGRect(x: 10, y: 22, width: 106, height: 54)
    private static let scale: CGFloat = 0.68
    private static let zCount = 3
    /// How many seconds a z takes to rise.
    static let zCycle = 3.2

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                context.scaleBy(x: Self.scale, y: Self.scale)
                context.translateBy(x: -Self.box.minX, y: -Self.box.minY)
                PupBrush(context: context).drawAsleep()
            }
            .scaleEffect(x: 1, y: breathes ? 1.06 : 1, anchor: .bottom)
            if reduceMotion {
                z(progress: 0.35)
            } else {
                TimelineView(.animation) { timeline in
                    let time = timeline.date.timeIntervalSinceReferenceDate
                    ZStack(alignment: .topLeading) {
                        ForEach(0..<Self.zCount, id: \.self) { index in
                            z(progress: (time / Self.zCycle + Double(index) / Double(Self.zCount)).truncatingRemainder(dividingBy: 1))
                        }
                    }
                }
            }
        }
        .frame(width: Self.box.width * Self.scale, height: Self.box.height * Self.scale)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: Self.zCycle / 2).repeatForever(autoreverses: true)) { breathes = true }
        }
    }

    /// It grows, drifts right and fades as it rises.
    private func z(progress: Double) -> some View {
        Text("z")
            .font(.system(size: 15, weight: .heavy, design: .rounded))
            .foregroundStyle(.tint)
            .scaleEffect(0.6 + 0.55 * progress)
            .opacity(min(progress / 0.2, 1) * (1 - progress))
            .offset(x: 64 + 14 * progress, y: -8 - 22 * progress)
    }
}
