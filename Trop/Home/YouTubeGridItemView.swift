//
//  YouTubeGridItemView.swift
//  Trop
//
//  Created by 686udjie on 01/07/2026.
//

import SwiftUI

private struct TextBlockBounds: PreferenceKey {
    static var defaultValue: Anchor<CGRect>?
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = nextValue() ?? value }
}

struct YouTubeGridItemView: View {
    var item: YTItem
    var onTap: () -> Void
    /// Room above the cover for a playlist's stacked edges; a row with a
    /// playlist passes true for every card, so the covers stay aligned.
    var reservesPlaylistLift = false
    /// For a row of music videos: the card is wide, unless videos are never shown.
    var showsVideo = false

    @State private var durations = DurationResolver()
    static let artworkSize: CGFloat = DesignTokens.artLarge
    /// Fixed so captions of one or two lines keep a carousel's cards aligned.
    static let cardHeight: CGFloat = 220
    static let heartSize: CGFloat = 30

    private var isWide: Bool { showsVideo && !SettingsStore.shared.hideVideos }
    private var artworkWidth: CGFloat { isWide ? Self.artworkSize * 16 / 9 : Self.artworkSize }

    private var videoId: String? {
        switch item {
        case .song(let s): return s.videoId
        case .episode(let e): return e.videoId
        default: return nil
        }
    }

    private var opensPage: Bool {
        if case .album = item { return true }
        return false
    }

    private var isPlaylist: Bool {
        if case .playlist = item { return true }
        return false
    }

    private var isSong: Bool {
        if case .song = item { return true }
        return false
    }

    private var isArtist: Bool {
        if case .artist = item { return true }
        return false
    }

    private var subtitleText: String {
        Self.subtitle(for: item) { durations.effectiveDuration(known: $0) }
    }

    /// The line under a card's title. `duration` turns a listed length into the one to show.
    static func subtitle(for item: YTItem, duration: (Int) -> Int) -> String {
        switch item {
        case .artist:
            return "Artist"
        case .song(let s):
            return s.subtitleLine(duration: duration(s.duration))
        case .episode(let e):
            return e.toSongItem().subtitleLine(duration: duration(e.duration))
        case .album(let a):
            let names = a.artists.map(\.name)
            return names.isEmpty ? "" : names.joined(separator: ", ")
        default:
            return ""
        }
    }

    private var songItem: SongItem? {
        switch item {
        case .song(let s): return s
        case .episode(let e): return e.toSongItem()
        default: return nil
        }
    }

    var body: some View {
        Group {
            if let song = songItem {
                // Long press opens the same menu as a song row's ⋯.
                SongActionsMenu(song: song, onNavigate: { AppRouter.shared.open($0) }, asContextMenu: true) {
                    card
                }
            } else {
                card
            }
        }
        .task(id: videoId) {
            guard let vid = videoId else { return }
            let known: Int
            switch item {
            case .song(let s): known = s.duration
            case .episode(let e): known = e.duration
            default: known = 0
            }
            await durations.resolve(videoId: vid, knownDuration: known)
        }
        .onReceive(NotificationCenter.default.publisher(for: .durationDidUpdate)) { notification in
            durations.handleUpdate(notification, videoId: videoId)
        }
    }

    /// A download's saved cover is square, so a wide card doesn't use it.
    /// Artists are round, albums and playlists are rounded squares.
    private var artwork: some View {
        AsyncImageView(url: item.thumbnailUrl, videoId: isWide ? nil : item.videoId, cropsVideoPictures: !isWide)
            .frame(width: artworkWidth, height: Self.artworkSize)
            .clipShape(isArtist ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 8)))
            .coverZoomSource(YTItemRouter.detailRoute(for: item))
            .opensPageBadge(opensPage)
            .playlistEdges(isPlaylist)
            .coverMark { ItemDownloadedBadge(item: item, isOnCover: true) }
            .padding(.top, reservesPlaylistLift ? PlaylistEdgeMetrics.lift : 0)
    }

    private var captions: some View {
        VStack(alignment: isArtist ? .center : .leading, spacing: 4) {
            Text(item.title)
                .font(.caption)
                .fontWeight(.medium)
                .foregroundColor(.primary)
                .lineLimit(2)
                .multilineTextAlignment(isArtist ? .center : .leading)
            subtitleLine
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
    }

    @ViewBuilder private var subtitleLine: some View {
        if case .artist(let artist) = item {
            ArtistKindLabel(name: artist.name)
        } else if !subtitleText.isEmpty {
            Text(subtitleText)
        }
    }

    private var card: some View {
        Button(action: onTap) {
            VStack(alignment: isArtist ? .center : .leading, spacing: 4) {
                artwork
                captions
                    // Room for the heart, which sits beside this block.
                    .padding(.trailing, isSong ? Self.heartSize + 6 : 0)
                    .anchorPreference(key: TextBlockBounds.self, value: .bounds) { $0 }
            }
            .frame(width: artworkWidth, height: Self.cardHeight + (reservesPlaylistLift ? PlaylistEdgeMetrics.lift : 0), alignment: .top)
            .greyedOut(songItem?.isPlayable == false)
        }
        .buttonStyle(ZoomPressStyle())
        .cardMenu(for: item)
        // Outside the card's button, so its taps never open the song; centred on the title and artist.
        .overlayPreferenceValue(TextBlockBounds.self) { anchor in
            GeometryReader { geo in
                if case .song(let song) = item, let anchor {
                    RowHeartButton(song: song, size: Self.heartSize)
                        .position(x: artworkWidth - Self.heartSize / 2, y: geo[anchor].midY)
                }
            }
        }
    }
}

/// One song row in the YouTube Music style: 56pt artwork, a one-line title
/// over "Artist • 2:37"; a long press opens its menu. Shared by Home, Explore and Search.
struct YouTubeListItemView: View {
    var item: YTItem
    var onTap: () -> Void
    var onNavigate: ((DetailRoute) -> Void)?

    @State private var durations = DurationResolver()

    static let artSize: CGFloat = 56
    static let artRadius: CGFloat = 5
    static let rowHeight: CGFloat = 64

    private var songItem: SongItem? {
        switch item {
        case .song(let s): return s
        case .episode(let e): return e.toSongItem()
        default: return nil
        }
    }

    var body: some View {
        if let song = songItem {
            // Long pressing anywhere on the row opens the song menu.
            SongActionsMenu(song: song, onNavigate: { onNavigate?($0) }, asContextMenu: true) {
                row(subtitle: song.subtitleLine(duration: durations.effectiveDuration(known: song.duration)))
                    .background(DownloadCellProgressView(song: song))
            }
            .task(id: song.videoId) { await durations.resolve(videoId: song.videoId, knownDuration: song.duration) }
            .onReceive(NotificationCenter.default.publisher(for: .durationDidUpdate)) { notification in
                durations.handleUpdate(notification, videoId: song.videoId)
            }
        } else {
            row(subtitle: albumSubtitleText)
                .cardMenu(for: item)
        }
    }

    private func row(subtitle: String) -> some View {
        HStack(spacing: DesignTokens.rowSpacing) {
            AsyncImageView(url: item.thumbnailUrl, videoId: item.videoId)
                .frame(width: Self.artSize, height: Self.artSize)
                .clipShape(RoundedRectangle(cornerRadius: Self.artRadius, style: .continuous))
                .coverZoomSource(YTItemRouter.detailRoute(for: item))
                .greyedOut(songItem?.isPlayable == false)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .greyedOut(songItem?.isPlayable == false)

            ItemDownloadedBadge(item: item)
        }
        .padding(.horizontal, DesignTokens.screenHPadding)
        .frame(minHeight: Self.rowHeight)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .rowPressFeedback()
    }

    private var albumSubtitleText: String {
        if case .album(let a) = item {
            return a.artists.map(\.name).joined(separator: ", ")
        }
        return ""
    }
}
