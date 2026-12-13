//
//  ArtistDetailView.swift
//  Trop
//
//  Created by 686udjie on 03/07/2026.
//

import Nuke
import SwiftUI

// MARK: - View Model

@MainActor
@Observable
final class ArtistDetailViewModel {
    let browseId: String
    var artist: ArtistDetailInfo?
    var isLoading = true
    var error: Error?
    /// A cached page is on screen but older than `ArtistDetailCache.lifetime`.
    var isStale = false

    private let innerTube = InnerTubeClient.tropShared

    init(browseId: String) {
        self.browseId = browseId
        // A recent visit shows at once, without the loading skeleton.
        if let cached = ArtistDetailCache.entry(for: browseId) {
            artist = cached.info
            isLoading = false
            isStale = !cached.isFresh
        }
    }

    /// No page yet, or a cached one due for a refresh.
    var needsLoad: Bool { isLoading || isStale }

    /// Fetches artist browse page from InnerTube and parses the response.
    /// With a cached page on screen it refreshes silently and keeps it on failure.
    func load() async {
        if artist == nil { isLoading = true }
        error = nil

        do {
            let json = try await innerTube.browse(browseId: browseId)
            let parsed = ArtistPageParser.parse(json, browseId: browseId)
            Self.preloadHeroArtwork(for: parsed.thumbnailUrl)
            artist = parsed
            ArtistDetailCache.store(parsed)
        } catch {
            // Leaving the page cancels the load: keep the flags so the next appear retries.
            if error.isCancellation { return }
            if artist == nil { self.error = error }
        }
        isLoading = false
        isStale = false
    }
}

extension ArtistDetailViewModel {
    /// Warms Nuke's cache before the artist screen appears, avoiding a second
    /// visible loading state for the immersive header artwork.
    private static func preloadHeroArtwork(for thumbnailUrl: String?) {
        guard let artworkURL = ArtworkURLs.sized(thumbnailUrl, width: 1200, height: 1200),
              let url = URL(string: artworkURL) else {
            return
        }

        ArtworkLoader.warm(url)
    }
}

// MARK: - View

struct ArtistDetailView: View {
    let browseId: String
    @State private var viewModel: ArtistDetailViewModel

    @State private var linkCopied = false
    /// The movement waits for a tap: the state also changes when the page loads.
    @State private var tappedSubscribe = false
    /// "Rapper", "DJ"… from MusicBrainz; nil shows "Artist".
    @State private var artistKind: String?
    @State private var linkResetTask: Task<Void, Never>?
    /// Compact in phone landscape, where the header moves to a side column.
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    init(browseId: String) {
        self.browseId = browseId
        _viewModel = State(initialValue: ArtistDetailViewModel(browseId: browseId))
    }

    var body: some View {
        DetailStateContainer(
            isLoading: viewModel.isLoading,
            error: viewModel.error,
            data: viewModel.artist,
            // Profiles and channels open here too.
            noun: "page",
            retry: { await viewModel.load() }
        ) { artist in
            artistContent(for: artist)
        }
        .detailSideHeader(url: viewModel.artist.map { ArtworkURLs.sized($0.thumbnailUrl, width: 1200, height: 1200) } ?? nil) {
            if let artist = viewModel.artist, !viewModel.isLoading { header(for: artist) }
        }
        // System bar, as on the playlist and album pages: its back button is the only one.
        .detailBarTitle(viewModel.artist?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(
                    linkCopied ? "Artist link copied" : "Copy artist link",
                    systemImage: linkCopied ? "checkmark" : "link"
                ) { copyArtistLink() }
                .disabled(viewModel.artist == nil)
            }
        }
        .task {
            guard viewModel.needsLoad else { return }
            await viewModel.load()
        }
        .onDisappear { linkResetTask?.cancel() }
    }

    private func copyArtistLink() {
        guard let artist = viewModel.artist,
              let url = URL(string: "https://music.youtube.com/channel/\(artist.browseId)") else { return }
        UIPasteboard.general.string = url.absoluteString
        linkCopied = true
        linkResetTask?.cancel()
        linkResetTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            linkCopied = false
        }
    }

    @ViewBuilder
    private func artistContent(for artist: ArtistDetailInfo) -> some View {
        LazyVStack(spacing: 0) {
            if verticalSizeClass != .compact {
                header(for: artist)
            }

            musicShelves(for: artist)
            moreShelves(for: artist)

            about(for: artist)

            if artist.hasNoShelves {
                DetailEmptyLabel(text: artist.hasMusic ? "No content found" : "Nothing public on this profile yet")
            }
        }
    }

    @ViewBuilder
    private func musicShelves(for artist: ArtistDetailInfo) -> some View {
        if !artist.songs.isEmpty {
            songsSection(songs: artist.songs)
        }
        if !artist.albums.isEmpty {
            albumCarousel(title: "Albums", albums: artist.albums)
        }
        if !artist.singles.isEmpty {
            albumCarousel(title: "Singles & EPs", albums: artist.singles)
        }
    }

    @ViewBuilder
    private func moreShelves(for artist: ArtistDetailInfo) -> some View {
        if !artist.videos.isEmpty {
            videosSection(videos: artist.videos)
        }
        if !artist.playlists.isEmpty {
            playlistsSection(playlists: artist.playlists)
        }
        if !artist.relatedArtists.isEmpty {
            relatedArtistsSection(artists: artist.relatedArtists)
        }
    }

    /// The description, or for a profile, whose description is only "Profile • @handle", the handle alone, centred.
    @ViewBuilder
    private func about(for artist: ArtistDetailInfo) -> some View {
        if !artist.hasMusic, let handle = artist.handle {
            Text(handle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
        } else if let description = artist.descriptionText, !description.isEmpty {
            aboutSection(description: description)
        }
    }

    /// Header card over the blurred avatar: round avatar, subscribers, name,
    /// then Subscribe, Shuffle and Play. Same card as the playlist and album headers.
    private func header(for artist: ArtistDetailInfo) -> some View {
        DetailHeaderCard(meta: kindLabel(for: artist), title: artist.name) {
            AsyncImageView(url: ArtworkURLs.sized(artist.thumbnailUrl, width: 1200, height: 1200))
                .clipShape(Circle())
        } secondary: {
            if let count = artist.subscriberCountText, !count.isEmpty {
                Text(subscriberLabel(for: count))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        } buttons: {
            subscribeButton(for: artist)

            // A profile with no songs has nothing to play.
            if !artist.songs.isEmpty {
                HeaderPlayButtons(
                    shuffleLabel: "Shuffle artist",
                    playLabel: "Play songs",
                    onShuffle: { shufflePlay(artist) },
                    onPlay: { playAll(artist) }
                )
            }
        }
        .detailHeaderBackdrop(url: ArtworkURLs.sized(artist.thumbnailUrl, width: 1200, height: 1200))
        .task(id: artist.name) {
            // A listener's name could match an unrelated MusicBrainz artist.
            guard artist.hasMusic else { return }
            artistKind = await ArtistKindService.shared.kind(for: artist.name)
        }
    }

    private func subscribeButton(for artist: ArtistDetailInfo) -> some View {
        Button(action: {
            tappedSubscribe = true
            toggleSubscribe(artist)
        }, label: {
            HeaderRoundIcon(
                systemImage: artist.isSubscribed ? "person.fill.checkmark" : "person.badge.plus",
                tint: artist.isSubscribed ? SettingsStore.shared.accentColor : .primary,
                motion: tappedSubscribe ? (artist.isSubscribed ? .followArtist : .deflate) : nil,
                trigger: artist.isSubscribed
            )
        })
        .accessibilityLabel(artist.isSubscribed ? "Unsubscribe" : "Subscribe")
    }

    /// "Artist" (or its MusicBrainz kind) for a channel with music; a channel
    /// without any is a person's profile: "Creator" with videos, else "User".
    private func kindLabel(for artist: ArtistDetailInfo) -> String {
        if artist.hasMusic { return artistKind ?? "Artist" }
        return artist.videos.isEmpty ? "User" : "Creator"
    }

    private func subscriberLabel(for count: String) -> String {
        count.localizedCaseInsensitiveContains("subscriber")
            ? count
            : String(format: "%@ subscribers".localized, count)
    }

    @ViewBuilder
    private func aboutSection(description: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("About")
                .font(.title3)
                .fontWeight(.bold)
                .padding(.horizontal, 16)

            Text(description)
                .font(.body)
                .foregroundColor(.primary)
                .lineLimit(5)
                .padding(.horizontal, 16)
        }
        .padding(.vertical, 16)
    }

    @ViewBuilder
    private func songsSection(songs: [SongItem]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Songs")
                .font(.title2)
                .fontWeight(.bold)
                .padding(.horizontal, 16)
                .padding(.top, 20)
                .padding(.bottom, 4)

            ForEach(Array(songs.enumerated()), id: \.offset) { _, song in
                SongRowView(
                    song: song,
                    artSize: DesignTokens.artSmall, artRadius: DesignTokens.cardRadius,
                    onTap: { playSong(song) },
                    onNavigate: { AppRouter.shared.open($0) }
                )
            }
        }
    }

    @ViewBuilder
    private func albumCarousel(title: String, albums: [AlbumItem]) -> some View {
        carouselSection(title: title) {
            ForEach(albums.indices, id: \.self) { i in
                let album = albums[i]
                let route = DetailRoute.album(browseId: album.browseId)
                NavigationLink(value: route) {
                    MediaGridCell(
                        thumbnailUrl: album.thumbnailUrl,
                        title: album.title,
                        subtitle: album.artists.map(\.name).joined(separator: ", "),
                        zoomRoute: route
                    )
                }
                .buttonStyle(ZoomPressStyle())
                .albumCardMenu(browseId: album.browseId, artists: album.artists)
            }
        }
    }

    private func videosSection(videos: [SongItem]) -> some View {
        carouselSection(title: "Videos") {
            ForEach(videos.indices, id: \.self) { i in
                let video = videos[i]
                YouTubeGridItemView(
                    item: .song(video),
                    onTap: { PlaybackQueue.play(video, in: videos, log: Log.artistDetail, context: "Video playback") },
                    showsVideo: true
                )
            }
        }
    }

    @ViewBuilder
    private func playlistsSection(playlists: [PlaylistItem]) -> some View {
        carouselSection(title: "Playlists") {
            ForEach(playlists.indices, id: \.self) { i in
                let playlist = playlists[i]
                let route = DetailRoute.playlist(playlistId: playlist.id)
                NavigationLink(value: route) {
                    MediaGridCell(
                        thumbnailUrl: playlist.thumbnailUrl,
                        title: playlist.title,
                        subtitle: playlistSubtitle(playlist.author),
                        isPlaylist: true,
                        zoomRoute: route
                    )
                }
                .buttonStyle(ZoomPressStyle())
                .playlistCardMenu(id: playlist.id)
            }
        }
    }

    @ViewBuilder
    private func relatedArtistsSection(artists: [ArtistItem]) -> some View {
        carouselSection(title: "Fans Also Like", spacing: 16) {
            ForEach(artists.indices, id: \.self) { i in
                let related = artists[i]
                NavigationLink(value: DetailRoute.artist(browseId: related.browseId)) {
                    ArtistCircleCell(thumbnailUrl: related.thumbnailUrl, name: related.name)
                }
                .buttonStyle(ZoomPressStyle())
                .artistCardMenu(browseId: related.browseId)
            }
        }
    }

    /// Shared shell for the artist page's horizontal carousels.
    @ViewBuilder
    private func carouselSection<Content: View>(
        title: String,
        spacing: CGFloat = 12,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.localized)
                .font(.title2)
                .fontWeight(.bold)
                .padding(.horizontal, 16)
                .padding(.top, 24)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: spacing) {
                    content()
                }
                .padding(.horizontal, 16)
                .padding(.top, DesignTokens.markRoom)
            }
            .padding(.top, -DesignTokens.markRoom)
        }
        .padding(.bottom, 8)
    }

    // MARK: - Actions

    private func shufflePlay(_ artist: ArtistDetailInfo) {
        PlaybackQueue.playShuffled(artist.songs, log: Log.artistDetail, context: "Shuffle playback")
    }

    private func playAll(_ artist: ArtistDetailInfo) {
        PlaybackQueue.play(artist.songs, log: Log.artistDetail, context: "Playback")
    }

    private func playSong(_ song: SongItem) {
        guard let artist = viewModel.artist else { return }
        PlaybackQueue.play(song, in: artist.songs, log: Log.artistDetail, context: "Playback")
    }

    /// The tile subtitle's first run is the generic "Playlist" type label —
    /// redundant under the Playlists header, so only show a real author.
    private func playlistSubtitle(_ author: String?) -> String? {
        guard let author, !author.isEmpty,
              author.localizedCaseInsensitiveCompare("playlist") != .orderedSame else { return nil }
        return author
    }

    private func toggleSubscribe(_ artist: ArtistDetailInfo) {
        loggedTask(Log.artistDetail, "Subscribe failed") {
            let channelId = artist.browseId
            let entity = ArtistEntity(
                id: artist.browseId,
                name: artist.name,
                thumbnailUrl: artist.thumbnailUrl,
                bookmarkedAt: artist.isSubscribed ? nil : Date(),
                isPodcastChannel: false,
                channelId: channelId
            )
            try await DatabaseService.shared.insertOrReplace(entity)

            if artist.isSubscribed {
                try await SyncBridge.mutations.unsubscribeArtist(channelId: channelId, artistId: artist.browseId)
            } else {
                try await SyncBridge.mutations.subscribeArtist(channelId: channelId, artistId: artist.browseId)
            }

            await MainActor.run {
                if let current = viewModel.artist {
                    let updated = ArtistDetailInfo(
                        name: current.name,
                        thumbnailUrl: current.thumbnailUrl,
                        subscriberCountText: current.subscriberCountText,
                        descriptionText: current.descriptionText,
                        isSubscribed: !current.isSubscribed,
                        browseId: current.browseId,
                        songs: current.songs,
                        albums: current.albums,
                        singles: current.singles,
                        videos: current.videos,
                        playlists: current.playlists,
                        relatedArtists: current.relatedArtists
                    )
                    viewModel.artist = updated
                    ArtistDetailCache.update(updated)
                }
            }
        }
    }
}
