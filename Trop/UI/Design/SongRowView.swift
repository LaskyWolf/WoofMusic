//
//  SongRowView.swift
//  Trop
//
// Created by 686udjie on 12/09/2026.
//

import Combine
import SwiftUI

/// Round glass button to like or unlike a song, on a card.
struct RowHeartButton: View {
    let song: SongItem
    var size: CGFloat = 34
    @ObservedObject private var likeStore = LikeStore.shared
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        let liked = likeStore.isLiked(videoId: song.videoId)
        Button {
            if liked { Haptics.impact() } else { Haptics.success() }
            Task { await likeStore.toggle(song: song) }
        } label: {
            Image(systemName: liked ? "heart.fill" : "heart")
                .font(.system(size: size * 0.45, weight: .semibold))
                .foregroundStyle(liked ? AnyShapeStyle(settings.accentColor) : AnyShapeStyle(.primary))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size, height: size)
                .glassEffect(.regular.interactive(), in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(liked ? "Unlike" : "Like")
    }
}

/// Unified song row: artwork + title + artists • duration. A long press opens its menu.
/// Replaces AlbumSongRow, PlaylistSongRow, PodcastEpisodeRow, DownloadedSongRow
/// and the song branch of YouTubeListItemView.
struct SongRowView: View {
    let song: SongItem
    var artSize: CGFloat = DesignTokens.thumbSmall
    var artRadius: CGFloat = DesignTokens.thumbRadius
    var onTap: () -> Void
    var onNavigate: ((DetailRoute) -> Void)?
    /// Multi-select: shows a checkmark; `onTap` toggles the song.
    var isSelecting = false
    var isSelected = false
    /// Starts multi-select from the song menu.
    var onSelect: (() -> Void)?
    var onRemove: (() -> Void)?
    /// Off on the Downloads page, where every row would show it.
    var showsDownloadBadge = true

    @State private var durations = DurationResolver()
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        if isSelecting {
            rowContent
        } else {
            // No background of its own, so the page behind (a blurred cover) shows through.
            SongActionsMenu(song: song, onNavigate: { onNavigate?($0) }, onSelect: onSelect,
                            onRemove: onRemove, asContextMenu: true, menuBackground: nil) {
                rowContent
            }
        }
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(song.title)
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundColor(.primary)
                .lineLimit(1)

            Text(song.subtitleLine(duration: durations.effectiveDuration(known: song.duration)))
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
        .greyedOut(!song.isPlayable)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityValue(Self.availabilityLabel(isPlayable: song.isPlayable, isAvailable: song.isAvailable))
        .accessibilityAction { if isSelecting || song.isPlayable { onTap() } }
    }

    /// What VoiceOver adds for a song that can't play now: empty when it can.
    static func availabilityLabel(isPlayable: Bool, isAvailable: Bool) -> String {
        isPlayable ? "" : isAvailable ? "Not downloaded" : "Unavailable"
    }

    /// The download badge, and the selection circle while selecting.
    private var trailingMarks: some View {
        HStack(spacing: 2) {
            if showsDownloadBadge { DownloadedBadge(videoId: song.videoId) }
            if isSelecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? AnyShapeStyle(settings.accentColor) : AnyShapeStyle(.secondary))
                    .contentTransition(.symbolEffect(.replace))
                    .glyphMotion(isSelected ? .pop : .deflate, trigger: isSelected)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityHidden(true)
            }
        }
    }

    private var rowContent: some View {
        HStack(spacing: DesignTokens.rowSpacing) {
            AsyncImageView(url: song.thumbnailUrl, videoId: song.videoId)
                .frame(width: artSize, height: artSize)
                .clipShape(RoundedRectangle(cornerRadius: artRadius, style: .continuous))
                .greyedOut(!song.isPlayable)
                .accessibilityHidden(true)

            titles

            Spacer()

            trailingMarks
        }
        .padding(.horizontal, DesignTokens.screenHPadding)
        .padding(.vertical, DesignTokens.rowVPadding)
        .background(DownloadCellProgressView(song: song))
        .background(isSelected ? settings.accentColor.opacity(0.12) : .clear)
        .contentShape(Rectangle())
        .onTapGesture {
            if isSelecting || song.isPlayable { onTap() }
        }
        .rowPressFeedback()
        .task(id: song.videoId) { await durations.resolve(videoId: song.videoId, knownDuration: song.duration) }
        .onReceive(NotificationCenter.default.publisher(for: .durationDidUpdate)) { notification in
            durations.handleUpdate(notification, videoId: song.videoId)
        }
    }
}

extension View {
    /// The look of a song YouTube Music can't play.
    func greyedOut(_ isGreyedOut: Bool) -> some View {
        saturation(isGreyedOut ? 0 : 1)
            .opacity(isGreyedOut ? 0.4 : 1)
    }
}

/// The sticker that marks a song, playlist or album saved on this iPhone.
struct DownloadedGlyph: View {
    /// Bigger than in a row. It goes in `coverMark`.
    var isOnCover = false

    static let coverSize: CGFloat = 36
    private static let rowSize: CGFloat = 28

    var body: some View {
        let size = isOnCover ? Self.coverSize : Self.rowSize
        Sticker(art: .download)
            .frame(width: size, height: size)
            .rotationEffect(.degrees(8))
            .accessibilityElement()
            .accessibilityLabel("Downloaded")
    }
}

extension View {
    /// Sticks a mark over the cover's top right corner. It goes after the cover's corners are cut,
    /// or they'd cut the mark too. A sideways row also needs `DesignTokens.markRoom`.
    func coverMark<Mark: View>(@ViewBuilder _ mark: () -> Mark) -> some View {
        overlay(alignment: .topTrailing) {
            mark()
                .offset(x: DesignTokens.markOverhang, y: -DesignTokens.markOverhang)
                .allowsHitTesting(false)
        }
    }
}

/// `DownloadedGlyph` for one song, once that song is saved.
struct DownloadedBadge: View {
    let videoId: String
    let isOnCover: Bool
    /// Only this song's answer, like `DownloadCellProgressView`.
    @State private var isDownloaded: Bool
    /// The song `isDownloaded` belongs to: a list can reuse this view for another song.
    @State private var shownVideoId: String
    @State private var finishedDownloads = 0

    init(videoId: String, isOnCover: Bool = false) {
        self.videoId = videoId
        self.isOnCover = isOnCover
        _shownVideoId = State(initialValue: videoId)
        _isDownloaded = State(initialValue: DownloadManager.shared.downloadedIds.contains(videoId))
    }

    var body: some View {
        // The ZStack stays when empty: it keeps the subscription, at no width.
        ZStack {
            if isDownloaded { DownloadedGlyph(isOnCover: isOnCover) }
        }
        .glyphMotion(.arrowDrop, trigger: finishedDownloads)
        .onReceive(DownloadManager.shared.$downloadedIds.map { [videoId] in $0.contains(videoId) }.removeDuplicates()) { downloaded in
            if shownVideoId == videoId, downloaded, !isDownloaded { finishedDownloads += 1 }
            shownVideoId = videoId
            isDownloaded = downloaded
        }
    }
}

/// The sticker for any feed item that can be saved: a song, episode, album or playlist.
struct ItemDownloadedBadge: View {
    let item: YTItem
    var isOnCover = false

    var body: some View {
        switch item {
        case .song(let song):
            DownloadedBadge(videoId: song.videoId, isOnCover: isOnCover)
        case .episode(let episode):
            DownloadedBadge(videoId: episode.videoId, isOnCover: isOnCover)
        default:
            if DownloadedCollections.shared.isComplete(YTItemRouter.detailRoute(for: item)) {
                DownloadedGlyph(isOnCover: isOnCover)
            }
        }
    }
}

/// "Downloaded" or "3 of 12 downloaded", under a playlist or album title.
struct DownloadedSongsLabel: View {
    let songs: [SongItem]
    @Environment(SettingsStore.self) private var settings
    @State private var downloadedIds: Set<String> = []

    /// Counts only available songs. Nil while none of them is saved.
    static func caption(songs: [SongItem], downloadedIds: Set<String>) -> String? {
        let available = songs.filter(\.isAvailable)
        let downloaded = available.filter { downloadedIds.contains($0.videoId) }.count
        guard downloaded > 0 else { return nil }
        return downloaded == available.count ? "Downloaded" : "\(downloaded) of \(available.count) downloaded"
    }

    var body: some View {
        ZStack {
            if let caption = Self.caption(songs: songs, downloadedIds: downloadedIds) {
                Label {
                    Text(caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                } icon: {
                    Image(systemName: "arrow.down.to.line")
                        .foregroundStyle(settings.accentColor)
                }
                .labelStyle(.titleAndIcon)
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .padding(.top, 4)
            }
        }
        .onReceive(DownloadManager.shared.$downloadedIds) { downloadedIds = $0 }
    }
}

/// Covers the whole row while its song downloads: a tinted fill that grows
/// with the progress and a solid bar along the bottom edge.
struct DownloadCellProgressView: View {
    let song: SongItem
    @Environment(SettingsStore.self) private var settings
    /// Only this song's entry: observing the whole manager would redraw every
    /// visible row at each progress step of any download.
    @State private var state: DownloadState?

    var body: some View {
        GeometryReader { geo in
            if case .downloading(let fraction)? = state {
                let width = geo.size.width * CGFloat(min(max(fraction, 0), 1))
                ZStack(alignment: .bottomLeading) {
                    settings.accentColor.opacity(0.18)
                        .frame(width: width)
                    settings.accentColor
                        .frame(width: width, height: 3)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .transition(.opacity)
                .accessibilityElement()
                .accessibilityLabel("Downloading, \(Int(fraction * 100)) percent")
            }
        }
        .animation(.easeInOut(duration: 0.3), value: state)
        .onReceive(DownloadManager.shared.$downloads.map { [videoId = song.videoId] in $0[videoId] }.removeDuplicates()) {
            state = $0
        }
    }
}
