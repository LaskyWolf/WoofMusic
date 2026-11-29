//
//  LibraryShortcuts.swift
//  Trop
//

import GRDB
import SwiftUI

/// Liked Songs, My Top 100 and Downloads. Library starts with them, and so does Home while offline.
/// In landscape they're in the left column, one below the other.
struct LibraryShortcuts: View {
    static let count = 3
    /// The landscape column, with its side margins.
    static let columnWidth: CGFloat = 262
    static let tileHeight: CGFloat = 116
    /// At least. Larger text makes a tile taller.
    static let wideTileHeight: CGFloat = 64
    /// Room for the covers in a wide tile.
    static let wideCoversSize = CGSize(width: 72, height: 44)

    /// How the tiles are laid out.
    static func tilesLayout(isLandscape: Bool) -> AnyLayout {
        isLandscape ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
    }

    /// How a tile's covers and text are laid out.
    static func tileLayout(isLandscape: Bool) -> AnyLayout {
        isLandscape ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
    }

    @Environment(\.verticalSizeClass) private var verticalSizeClass
    private var isLandscape: Bool { verticalSizeClass == .compact }

    @State private var likedSongCount: Int?
    /// The first songs of Liked Songs and My Top 100, for their covers.
    @State private var songs = Songs()

    private struct Songs: Equatable, Sendable {
        var liked: [ShortcutCover] = []
        var top: [ShortcutCover] = []
    }

    var body: some View {
        let layout = Self.tilesLayout(isLandscape: isLandscape)
        layout {
            tile(.autoPlaylist(.likedSongs), title: "Liked Songs", icon: "heart.fill", tint: .pink) {
                ShortcutCovers(urls: songs.liked.compactMap(\.address))
            } subtitle: {
                // Takes its line while it loads, so the three titles stay level.
                Text(likedSongCount.map { "\($0) songs" } ?? " ")
            }
            tile(.autoPlaylist(.topSongs(limit: 100)), title: "My Top 100", icon: "trophy.fill", tint: .orange) {
                ShortcutCovers(urls: songs.top.compactMap(\.address))
            } subtitle: {
                Text("Most played")
            }
            // The covers and subtitle read DownloadManager in their own views, so only they redraw on download changes.
            tile(.downloads, title: "Downloads", icon: "arrow.down.to.line", tint: .blue) {
                DownloadsCovers()
            } subtitle: {
                DownloadsSubtitle()
            }
            .contextMenu {
                AddSongFilesButton()
            }
        }
        .padding(.horizontal, DesignTokens.screenHPadding)
        // The chip bar already pads 8pt below; this doubles the gap to the tiles.
        .padding(.top, 8)
        .padding(.bottom, DesignTokens.sectionGap)
        // Runs on every appear.
        .task { await load() }
        .onReceive(NotificationCenter.default.publisher(for: .libraryDidChange)) { _ in
            Task { await load() }
        }
    }

    private func load() async {
        guard let newCount = try? await DatabaseService.shared.fetchAllLikedSongCount() else { return }
        // Same order as the Liked Songs and My Top 100 pages open with.
        let newSongs = try? await DatabaseService.shared.read { db in
            func covers(_ filter: String) throws -> [ShortcutCover] {
                try Row.fetchAll(db, sql: "SELECT id, thumbnail_url FROM song WHERE thumbnail_url <> '' AND \(filter) LIMIT 2")
                    .map { ShortcutCover(id: $0["id"], url: $0["thumbnail_url"]) }
            }
            return Songs(
                liked: try covers("liked = 1 ORDER BY create_date DESC"),
                top: try covers("total_play_time > 0 ORDER BY total_play_time DESC")
            )
        }
        if likedSongCount != newCount { likedSongCount = newCount }
        if let newSongs, songs != newSongs { songs = newSongs }
    }

    /// A card in the list's colour, with the first artworks fanned at the top (at the left
    /// in landscape), over a big white symbol cropped by the corner.
    private func tile<Covers: View, Subtitle: View>(
        _ route: DetailRoute, title: String, icon: String, tint: Color,
        @ViewBuilder covers: () -> Covers, @ViewBuilder subtitle: () -> Subtitle
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let layout = Self.tileLayout(isLandscape: isLandscape)
        return NavigationLink(value: route) {
            layout {
                covers()
                    .frame(
                        width: isLandscape ? Self.wideCoversSize.width : nil,
                        height: isLandscape ? Self.wideCoversSize.height : nil
                    )
                    .frame(maxWidth: isLandscape ? nil : .infinity, maxHeight: isLandscape ? nil : .infinity)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    subtitle()
                        .font(.caption2.weight(.semibold))
                        .opacity(0.85)
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .frame(height: isLandscape ? nil : Self.tileHeight)
            .frame(minHeight: isLandscape ? Self.wideTileHeight : nil)
            .background {
                ZStack {
                    // A colour gradient and light from above.
                    LinearGradient(
                        colors: [tint, tint.mix(with: .black, by: 0.3)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    LinearGradient(colors: [.white.opacity(0.16), .clear], startPoint: .top, endPoint: .center)
                    // Larger than the corner and tilted left, so the card edge crops it.
                    Image(systemName: icon)
                        .font(.system(size: 66, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.3))
                        .rotationEffect(.degrees(-18))
                        // Placed at x 24, y 12 on an 84 pt card, scaled to 66 pt.
                        .offset(x: 19, y: 9)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                }
                .clipShape(shape)
                .shadow(color: tint.opacity(0.4), radius: 6, y: 4)
                .accessibilityHidden(true)
            }
            .contentShape([.interaction, .contextMenuPreview], shape)
            .accessibilityElement(children: .combine)
            .coverZoomSource(route)
        }
        .buttonStyle(ZoomPressStyle())
    }
}

/// `LibraryShortcuts` without content: dark cards of the same size, two fanned covers
/// and the title lines. The symbols are left out.
struct LibraryShortcutsSkeleton: View {
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    private var isLandscape: Bool { verticalSizeClass == .compact }

    var body: some View {
        let layout = LibraryShortcuts.tilesLayout(isLandscape: isLandscape)
        layout {
            ForEach(0..<LibraryShortcuts.count, id: \.self) { _ in tile }
        }
        .padding(.horizontal, DesignTokens.screenHPadding)
        .padding(.top, 8)
        .padding(.bottom, DesignTokens.sectionGap)
    }

    private var tile: some View {
        let layout = LibraryShortcuts.tileLayout(isLandscape: isLandscape)
        return layout {
            ZStack(alignment: .topLeading) {
                ShimmerBlock(width: 42, height: 42, radius: 7)
                    .rotationEffect(.degrees(-8))
                    .offset(x: 2, y: 6)
                ShimmerBlock(width: 42, height: 42, radius: 7)
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Color(.secondarySystemBackground), lineWidth: 2))
                    .rotationEffect(.degrees(6))
                    .offset(x: 24, y: 2)
            }
            .frame(
                width: isLandscape ? LibraryShortcuts.wideCoversSize.width : nil,
                height: isLandscape ? LibraryShortcuts.wideCoversSize.height : nil,
                alignment: .topLeading
            )
            .frame(
                maxWidth: isLandscape ? nil : .infinity,
                maxHeight: isLandscape ? nil : .infinity,
                alignment: .topLeading
            )

            VStack(alignment: .leading, spacing: 4) {
                ShimmerBlock(width: 70, height: 13, radius: 4)
                ShimmerBlock(width: 50, height: 10, radius: 4)
            }
            .frame(maxWidth: isLandscape ? .infinity : nil, alignment: .leading)
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .frame(height: isLandscape ? LibraryShortcuts.wideTileHeight : LibraryShortcuts.tileHeight)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Observes DownloadManager on its own, so download progress doesn't redraw the whole page.
private struct DownloadsSubtitle: View {
    @ObservedObject private var downloadManager = DownloadManager.shared

    var body: some View {
        let count = downloadManager.persistedDownloadCount
        Text(SongFiles.shared.isAdding ? "Adding songs…" : count == 0 ? "Offline" : "\(count) songs")
    }
}

private struct ShortcutCover: Hashable, Sendable {
    let id: String
    let url: String?

    /// Its saved cover when it's downloaded, so the tile has one offline too.
    @MainActor var address: String? { DownloadCovers.shared.address(for: id, url: url) }
}

/// Up to two artworks fanned like a small stack; nothing when the list is empty,
/// so the tile's big symbol stands alone.
private struct ShortcutCovers: View {
    static let coverSide: CGFloat = 42

    let urls: [String]

    var body: some View {
        if !urls.isEmpty {
            let isStack = urls.count > 1
            ZStack(alignment: .topLeading) {
                if isStack {
                    cover(urls[1])
                        .rotationEffect(.degrees(-8))
                        .offset(x: 2, y: 6)
                }
                cover(urls[0])
                    .rotationEffect(.degrees(isStack ? 6 : 0))
                    .offset(x: isStack ? 24 : 2, y: 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func cover(_ url: String) -> some View {
        AsyncImageView(url: url)
            .frame(width: Self.coverSide, height: Self.coverSide)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .shadow(color: .black.opacity(0.3), radius: 3, y: 2)
    }
}

/// Observes DownloadManager on its own, like DownloadsSubtitle, and shows the newest downloads.
/// The tile keeps its current covers until the new ones are loaded.
private struct DownloadsCovers: View {
    @ObservedObject private var downloadManager = DownloadManager.shared
    @Environment(\.displayScale) private var displayScale
    @State private var shownUrls: [String]

    init() {
        _shownUrls = State(initialValue: Self.newestUrls(in: DownloadManager.shared.tracks))
    }

    private static func newestUrls(in tracks: [DownloadedTrackEntity]) -> [String] {
        Array(tracks.lazy.compactMap { ShortcutCover(id: $0.id, url: $0.thumbnailUrl).address }.prefix(2))
    }

    var body: some View {
        let newest = Self.newestUrls(in: downloadManager.tracks)
        // Color.clear exists even with no covers: a task on empty content would never start.
        Color.clear
            .overlay(alignment: .topLeading) { ShortcutCovers(urls: shownUrls) }
            .task(id: newest) {
                guard newest != shownUrls else { return }
                for url in newest {
                    await AsyncImageView.preload(url, side: ShortcutCovers.coverSide, scale: displayScale)
                }
                if !Task.isCancelled { shownUrls = newest }
            }
    }
}
