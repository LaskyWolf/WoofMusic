//
//  LibraryShortcuts.swift
//  Trop
//

import SwiftUI

/// Liked Songs, My Top 100 and Downloads as stickers. Library starts with them, and so does Home while offline.
/// In landscape they're in the left column, one below the other.
struct LibraryShortcuts: View {
    /// A sticker's size in landscape. Beside Crate Dig they're small, because the game needs the width.
    var wideStickerSize: CGFloat = 64

    /// The landscape column beside Crate Dig, with its side margins.
    static let columnWidth: CGFloat = 262
    private static let stickerSize: CGFloat = 112
    /// How much of the sticker its name covers.
    private static let overlap: CGFloat = 16

    @Environment(\.verticalSizeClass) private var verticalSizeClass
    private var isLandscape: Bool { verticalSizeClass == .compact }

    @State private var likedSongCount: Int?

    var body: some View {
        let layout = isLandscape
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        layout {
            tile(.autoPlaylist(.likedSongs), title: "Liked Songs", art: .heart, tilt: -6) {
                // Takes its line while it loads, so the three stickers stay level.
                Text(likedSongCount.map { "\($0) songs" } ?? " ")
            }
            tile(.autoPlaylist(.topSongs(limit: 100)), title: "My Top 100", art: .trophy, tilt: 5) {
                Text("Most played")
            }
            tile(.downloads, title: "Downloads", art: .download, tilt: -4) {
                DownloadsSubtitle()
            }
            .liftedMenu {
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
        if likedSongCount != newCount { likedSongCount = newCount }
    }

    /// A tilted sticker with its name across the bottom and a line below. In landscape both are beside the sticker.
    private func tile<Subtitle: View>(
        _ route: DetailRoute, title: String, art: StickerArt, tilt: Double,
        @ViewBuilder subtitle: () -> Subtitle
    ) -> some View {
        let layout = isLandscape ? AnyLayout(HStackLayout(spacing: 6)) : AnyLayout(VStackLayout(spacing: 0))
        return NavigationLink(value: route) {
            layout {
                Sticker(art: art)
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: isLandscape ? wideStickerSize : Self.stickerSize)
                    .rotationEffect(.degrees(tilt))
                    .accessibilityHidden(true)

                VStack(alignment: isLandscape ? .leading : .center, spacing: DesignTokens.cardInnerSpacing) {
                    StickerLabel(text: title, size: 15, style: .subheadline)
                        .rotationEffect(.degrees(isLandscape ? 0 : -tilt / 2))
                    subtitle()
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)
                        .padding(.leading, isLandscape ? 4 : 0)
                }
                .padding(.top, isLandscape ? 0 : -Self.overlap)
                .frame(maxWidth: .infinity, alignment: isLandscape ? .leading : .center)
            }
            .frame(maxWidth: .infinity)
            .contentShape(
                [.interaction, .contextMenuPreview],
                RoundedRectangle(cornerRadius: DesignTokens.tileRadius, style: .continuous)
            )
            .accessibilityElement(children: .combine)
            .coverZoomSource(route)
        }
        .buttonStyle(ZoomPressStyle())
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
