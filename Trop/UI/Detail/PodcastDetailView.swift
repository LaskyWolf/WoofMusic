//
//  PodcastDetailView.swift
//  Trop
//
//  Created by 686udjie on 06/07/2026.
//

import SwiftUI

// MARK: - View Model

@MainActor
@Observable
final class PodcastDetailViewModel {
    let browseId: String
    var podcast: PodcastDetailInfo?
    var isLoading = true
    var error: Error?
    var isSubscribed = false

    private let innerTube = InnerTubeClient.tropShared

    init(browseId: String) {
        self.browseId = browseId
    }

    func load() async {
        isLoading = true
        error = nil

        do {
            let json = try await innerTube.browse(browseId: browseId)
            let parsed = PodcastPageParser.parsePodcastDetail(from: json, browseId: browseId)
            Log.podcastDetail.debug("title=\(parsed.title) author=\(parsed.author ?? "nil") episodes=\(parsed.episodes.count)")
            podcast = parsed
            isLoading = false
            await refreshSubscribedState()
            // Seed from the remote subscribed state when nothing is stored locally yet.
            if parsed.isSubscribed {
                let local: PodcastEntity? = try? await DatabaseService.shared.fetchOne(PodcastEntity.self, key: browseId)
                if local?.subscribedAt == nil {
                    isSubscribed = true
                }
            }

            let fresh = await EpisodePlaybackStore.shared.syncKnownEpisodes(
                parsed.episodes, podcastId: browseId, podcastName: parsed.title
            )
            if SettingsStore.shared.autoDownloadNewEpisodes, !fresh.isEmpty {
                // Not tied to the view: the episodes are already marked as known,
                // so leaving the page must not cancel the rest of the downloads.
                let songs = fresh.prefix(10).map { $0.toSongItem() }
                Task {
                    for song in songs {
                        await DownloadManager.shared.download(song: song)
                    }
                }
            }
        } catch {
            // Leaving the page cancels the load: keep isLoading so the next appear retries.
            if error.isCancellation { return }
            self.error = error
            isLoading = false
        }
    }

    func refreshSubscribedState() async {
        let entity = try? await DatabaseService.shared.fetchOne(PodcastEntity.self, key: browseId)
        isSubscribed = entity?.subscribedAt != nil
    }

    func toggleSubscribe() async {
        guard let podcast else { return }
        let currentlySubscribed = isSubscribed
        isSubscribed = !currentlySubscribed
        do {
            if currentlySubscribed {
                try await SyncBridge.mutations.unsubscribePodcast(browseId: browseId)
            } else {
                try await SyncBridge.mutations.subscribePodcast(
                    browseId: browseId,
                    name: podcast.title,
                    thumbnailUrl: podcast.thumbnailUrl
                )
            }
        } catch {
            Log.podcastDetail.error("Toggle subscribe failed: \(error)")
        }
        await refreshSubscribedState()
    }
}

// MARK: - View

struct PodcastDetailView: View {
    /// The movement waits for a tap: the state also changes when the page loads.
    @State private var tappedSubscribe = false
    let browseId: String
    @State private var viewModel: PodcastDetailViewModel

    init(browseId: String) {
        self.browseId = browseId
        _viewModel = State(initialValue: PodcastDetailViewModel(browseId: browseId))
    }

    var body: some View {
        DetailStateContainer(
            isLoading: viewModel.isLoading,
            error: viewModel.error,
            data: viewModel.podcast,
            noun: "podcast",
            retry: { await viewModel.load() }
        ) { podcast in
            podcastContent(for: podcast)
        }
        .detailBarTitle(viewModel.podcast?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard viewModel.isLoading else { return }
            await viewModel.load()
        }
    }

    @ViewBuilder
    private func podcastContent(for podcast: PodcastDetailInfo) -> some View {
        LazyVStack(spacing: 0) {
            header(for: podcast)
                .padding(.bottom, 8)

            CurrentEpisodeCard(episodes: podcast.episodes) { playEpisode($0, in: podcast) }

            if podcast.episodes.isEmpty {
                DetailEmptyLabel(text: "No episodes found")
            } else {
                // Episodes come newest first.
                episodeRow("Latest", podcast.episodes.prefix(Self.latestCount), in: podcast)
                if podcast.episodes.count > Self.latestCount {
                    episodeRow("Earlier", podcast.episodes.dropFirst(Self.latestCount), in: podcast)
                }
            }
        }
    }

    @ViewBuilder
    private func header(for podcast: PodcastDetailInfo) -> some View {
        VStack(spacing: 10) {
            DetailHeaderCard(meta: kindLine(for: podcast), title: podcast.title) {
                AsyncImageView(url: podcast.thumbnailUrl)
                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.cardRadius, style: .continuous))
            } secondary: {
                if let author = podcast.author, !author.isEmpty {
                    authorChip(author)
                        .padding(.top, 4)
                }
            } buttons: {
                headerButtons(for: podcast)
            }

            if let desc = podcast.descriptionText, !desc.isEmpty {
                ExpandableDescriptionText(text: desc, collapsedLimit: 110)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, DesignTokens.screenHPadding + 4)
            }
        }
        .detailHeaderBackdrop(url: podcast.thumbnailUrl)
    }

    /// More options, subscribe, and play or resume.
    @ViewBuilder
    private func headerButtons(for podcast: PodcastDetailInfo) -> some View {
        optionsMenu(for: podcast)
        subscribeButton

        if !podcast.episodes.isEmpty {
            Button(action: { playOrResume(podcast) }, label: {
                HeaderRoundIcon(systemImage: "play.fill", primary: SettingsStore.shared.accentColor)
            })
            .buttonStyle(IconPressStyle(motion: .playAll))
            .accessibilityLabel("Play")
        }
    }

    private func optionsMenu(for podcast: PodcastDetailInfo) -> some View {
        Menu {
            Button(
                viewModel.isSubscribed ? "Unsubscribe" : "Subscribe",
                systemImage: viewModel.isSubscribed ? "minus.circle" : "plus.circle"
            ) { Task { await viewModel.toggleSubscribe() } }
            if let url = URL(string: "https://music.youtube.com/browse/\(podcast.browseId)") {
                ShareLink(item: url) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }
            Section {
                Button("Play All", systemImage: "play.fill") { playAll(podcast) }
                SongsMenuActions(songs: podcast.episodes.map { $0.toSongItem() })
            }
            .disabled(podcast.episodes.isEmpty)
        } label: {
            HeaderRoundIcon(systemImage: "ellipsis")
                .accessibilityLabel("More options")
        }
        .menuOrder(.fixed)
        .bouncesOnTap()
    }

    private var subscribeButton: some View {
        Button(action: {
            tappedSubscribe = true
            Task { await viewModel.toggleSubscribe() }
        }, label: {
            HeaderRoundIcon(
                systemImage: viewModel.isSubscribed ? "bookmark.fill" : "bookmark",
                tint: viewModel.isSubscribed ? SettingsStore.shared.accentColor : .primary,
                motion: tappedSubscribe ? (viewModel.isSubscribed ? .bookmarkDrop : .deflate) : nil,
                trigger: viewModel.isSubscribed
            )
        })
        .accessibilityLabel(viewModel.isSubscribed ? "Unsubscribe from podcast" : "Subscribe to podcast")
    }

    private func kindLine(for podcast: PodcastDetailInfo) -> String {
        let count = podcast.episodes.count
        guard count > 0 else { return "Podcast" }
        return "Podcast · \(count) episode\(count == 1 ? "" : "s")"
    }

    /// The show's author in a glass capsule, styled like the playlist people chip.
    /// Podcasts carry no author picture, so the initial stands in for the avatar.
    private func authorChip(_ author: String) -> some View {
        HStack(spacing: 6) {
            Text(author.prefix(1).uppercased())
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Circle().fill(SettingsStore.shared.accentColor))
                .accessibilityHidden(true)
            Text(author)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.leading, 4)
        .padding(.trailing, 10)
        .padding(.vertical, 4)
        .glassEffect(.regular, in: Capsule())
    }

    /// Episodes in the "Latest" row; the rest go to "Earlier".
    static let latestCount = 6

    /// A horizontal row of episode tiles. The tiles' glow reaches below the row, so it doesn't clip.
    private func episodeRow(_ title: String, _ episodes: ArraySlice<EpisodeItem>, in podcast: PodcastDetailInfo) -> some View {
        HorizontalSection(title: title, clipsContent: false) {
            LazyHStack(alignment: .top, spacing: DesignTokens.cardSpacing) {
                ForEach(episodes, id: \.videoId) { episode in
                    EpisodeDialTile(episode: episode) { playEpisode(episode, in: podcast) }
                }
            }
        }
    }

    // MARK: - Actions

    private func playAll(_ podcast: PodcastDetailInfo) {
        PlaybackQueue.play(podcast.episodes.map { $0.toSongItem() }, log: Log.podcastDetail, context: "playAll")
    }

    /// Resumes the most recently listened unfinished episode, else plays the show from the top.
    private func playOrResume(_ podcast: PodcastDetailInfo) {
        Task {
            if let resume = await CurrentEpisodeCard.latestInProgress(in: podcast.episodes) {
                playEpisode(resume.episode, in: podcast)
            } else {
                playAll(podcast)
            }
        }
    }

    private func playEpisode(_ episode: EpisodeItem, in podcast: PodcastDetailInfo) {
        let songs = podcast.episodes.map { $0.toSongItem() }
        let song = episode.toSongItem()
        Task {
            let saved = await EpisodePlaybackStore.shared.position(for: episode.videoId)
            let resumeAt: TimeInterval? = if let saved, saved.position > 10, !saved.isFinished {
                saved.position
            } else {
                nil
            }
            PlaybackQueue.play(song, in: songs, log: Log.podcastDetail, context: "playEpisode")
            guard let resumeAt else { return }
            // Wait until this episode's file is actually loaded before seeking.
            // A fixed delay races slow stream resolves (BotGuard etc.): the seek
            // lands on the old file (or nothing) and the fresh load starts at 0.
            for _ in 0..<75 {
                try? await Task.sleep(for: .milliseconds(200))
                if PlayerController.shared.currentVideoId == episode.videoId { break }
            }
            guard PlayerController.shared.currentVideoId == episode.videoId else { return }
            PlayerController.shared.seek(to: resumeAt)
        }
    }
}

// MARK: - Current episode card

/// Wide dial card over the episode rows: the episode the player holds when it
/// is from this show, else the most recently listened unfinished one.
/// Hidden when neither exists.
private struct CurrentEpisodeCard: View {
    let episodes: [EpisodeItem]
    var onPlay: (EpisodeItem) -> Void

    @State private var resume: (episode: EpisodeItem, saved: EpisodePosition)?
    @State private var colors: [Color]?

    static let artSize: CGFloat = 70

    /// Most recently updated saved position past 10 s and not finished: the
    /// same threshold `playEpisode` uses to resume.
    static func latestInProgress(in episodes: [EpisodeItem]) async -> (episode: EpisodeItem, saved: EpisodePosition)? {
        var latest: (episode: EpisodeItem, saved: EpisodePosition)?
        for episode in episodes {
            guard let saved = await EpisodePlaybackStore.shared.position(for: episode.videoId),
                  saved.position > 10, !saved.isFinished,
                  saved.updatedAt > (latest?.saved.updatedAt ?? .distantPast) else { continue }
            latest = (episode: episode, saved: saved)
        }
        return latest
    }

    var body: some View {
        let np = NowPlaying.shared
        // The player's item, playing or paused, when it is one of this show's episodes.
        let current = episodes.first { $0.videoId == np.videoId }
        let shown = current ?? resume?.episode

        // A VStack rather than a Group: an empty Group never runs its task.
        VStack(spacing: 0) {
            if let shown {
                card(shown, isCurrent: current != nil, saved: current == nil ? resume?.saved : nil)
            }
        }
        // Pausing or changing episode saves a position: reload it then.
        .task(id: "\(episodes.count)|\(np.videoId ?? "")|\(np.isPlaying)") {
            resume = await Self.latestInProgress(in: episodes)
        }
        .task(id: shown?.videoId) {
            guard let shown else { return }
            let loaded = await ReleaseColors.load(key: shown.videoId, url: shown.thumbnailUrl)
            withAnimation(.easeInOut(duration: 0.4)) { colors = loaded }
        }
    }

    private func card(_ episode: EpisodeItem, isCurrent: Bool, saved: EpisodePosition?) -> some View {
        DialCard(colors: colors, progress: isCurrent ? nil : (saved?.progress ?? 0)) {
            HStack(alignment: .top, spacing: 12) {
                AsyncImageView(url: episode.thumbnailUrl)
                    .frame(width: Self.artSize, height: Self.artSize)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .shadow(color: .black.opacity(0.35), radius: 6, x: 2, y: 4)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 4) {
                        EpisodeStatusTag(isCurrent: isCurrent, saved: saved)
                        Spacer(minLength: 0)
                        DownloadedBadge(videoId: episode.videoId)
                            .id(episode.videoId)
                    }
                    Text(episode.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 8)

            if let desc = episode.descriptionText, !desc.isEmpty {
                Text(desc)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(2)
                    .padding(.bottom, 4)
            }
            Text(episode.dateAndLength)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
        }
        .overlay(alignment: .bottomTrailing) {
            DialPlayButton(isCurrent: isCurrent) { play(episode, isCurrent: isCurrent) }
                .padding(RadioDialTile.inset)
        }
        .padding(.horizontal, DesignTokens.screenHPadding)
        .padding(.bottom, DesignTokens.sectionGap)
    }

    private func play(_ episode: EpisodeItem, isCurrent: Bool) {
        if isCurrent {
            PlayerController.shared.togglePlayPause()
        } else {
            onPlay(episode)
        }
    }
}

// MARK: - Episode tile

/// One episode in a "Latest" / "Earlier" row, in the look of Home's `RadioDialTile`.
/// Tap plays or resumes it (pause/resume while it is the current one);
/// long press opens the song menu (queue, download, share…).
private struct EpisodeDialTile: View {
    let episode: EpisodeItem
    var onPlay: () -> Void

    @State private var colors: [Color]?
    /// Saved listening position; reloaded when the episode stops being current.
    @State private var saved: EpisodePosition?

    static let size = CGSize(width: 160, height: 286)
    static let artSize: CGFloat = 118
    private static let statusHeight: CGFloat = 16

    init(episode: EpisodeItem, onPlay: @escaping () -> Void) {
        self.episode = episode
        self.onPlay = onPlay
        _colors = State(initialValue: ReleaseColors.cache[episode.videoId])
    }

    var body: some View {
        // This episode is the player's current item, playing or paused.
        let isCurrent = NowPlaying.shared.videoId == episode.videoId

        SongActionsMenu(song: episode.toSongItem(), onNavigate: { AppRouter.shared.open($0) }, asContextMenu: true, menuBackground: nil) {
            Button { play(isCurrent: isCurrent) } label: {
                DialCard(colors: colors, size: Self.size, progress: isCurrent ? nil : (saved?.progress ?? 0)) {
                    content(isCurrent: isCurrent)
                }
            }
            .buttonStyle(ZoomPressStyle())
        }
        // On top of the card rather than inside its button, like `RadioDialTile`.
        .overlay(alignment: .bottomTrailing) {
            DialPlayButton(isCurrent: isCurrent) { play(isCurrent: isCurrent) }
                .padding(RadioDialTile.inset)
        }
        // The fixed card height holds the text up to this size.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .task(id: episode.videoId) {
            guard colors == nil,
                  let extracted = await ReleaseColors.load(key: episode.videoId, url: episode.thumbnailUrl) else { return }
            withAnimation(.easeInOut(duration: 0.4)) { colors = extracted }
        }
        // Reloads when the episode stops being current, so the needle keeps the position it reached.
        .task(id: isCurrent ? nil : episode.videoId) {
            guard !isCurrent else { return }
            saved = await EpisodePlaybackStore.shared.position(for: episode.videoId)
        }
    }

    @ViewBuilder
    private func content(isCurrent: Bool) -> some View {
        HStack(spacing: 4) {
            EpisodeStatusTag(isCurrent: isCurrent, saved: saved)
            Spacer(minLength: 0)
            // The sticker is taller than this row, and the card's height is fixed.
            DownloadedBadge(videoId: episode.videoId)
                .frame(height: Self.statusHeight)
            if episode.duration > 0 {
                Text(episode.duration.formattedDuration)
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.75))
            }
        }
        .frame(maxWidth: .infinity, minHeight: Self.statusHeight, alignment: .leading)
        .padding(.bottom, 6)

        AsyncImageView(url: episode.thumbnailUrl)
            .frame(width: Self.artSize, height: Self.artSize)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .shadow(color: .black.opacity(0.35), radius: 6, x: 2, y: 4)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 8)

        Text(episode.title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .lineLimit(2, reservesSpace: true)
        if let date = episode.publishDate, !date.isEmpty {
            Text(date)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
        }
    }

    private func play(isCurrent: Bool) {
        if isCurrent {
            PlayerController.shared.togglePlayPause()
        } else {
            onPlay()
        }
    }
}

// MARK: - Status tag

/// ON AIR while the episode plays, minutes left while paused or in progress,
/// PLAYED once finished (per `EpisodePosition.isFinished`), else nothing.
private struct EpisodeStatusTag: View {
    let isCurrent: Bool
    let saved: EpisodePosition?

    var body: some View {
        let np = NowPlaying.shared
        if isCurrent && np.isPlaying {
            OnAirBadge()
        } else if isCurrent, np.duration > 0 {
            // Paused: the player's live position, newer than the saved one.
            EpisodeTag(text: Self.minutesLeft(np.duration - np.currentTime))
        } else if let saved, saved.isFinished {
            EpisodeTag(text: "PLAYED")
        } else if let saved, saved.position > 10 {
            EpisodeTag(text: Self.minutesLeft(saved.remaining))
        }
    }

    static func minutesLeft(_ seconds: Double) -> String {
        "\(max(1, Int((seconds / 60).rounded()))) MIN LEFT"
    }
}

/// Small white capsule label for the coloured dial cards, sized like `OnAirBadge`.
private struct EpisodeTag: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .heavy))
            .tracking(0.8)
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.white.opacity(0.2)))
            .lineLimit(1)
    }
}

private extension EpisodeItem {
    /// "4 hr ago · 1 hr 23 mins", leaving out whichever is missing.
    var dateAndLength: String {
        [publishDate ?? "", duration.wordsDuration].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

// MARK: - Inline expandable description ("… More" right after the text)

/// Shows a truncated prefix with an inline tappable More suffix, expanding
/// to the full text with a Less suffix. The toggle sits immediately after
/// the text instead of on a separate row below it.
private struct ExpandableDescriptionText: View {
    let text: String
    var collapsedLimit: Int = 140

    @State private var expanded = false

    private var isTruncated: Bool { text.count > collapsedLimit }

    var body: some View {
        Text(styledText)
            .font(.caption)
            .foregroundStyle(.secondary)
            .onTapGesture {
                if isTruncated { expanded.toggle() }
            }
            .accessibilityLabel(isTruncated ? (expanded ? "Show less" : "Show more") : "Description")
    }

    private var styledText: AttributedString {
        var str = AttributedString(displayText)
        guard isTruncated else { return str }
        var toggle = AttributedString(toggleLabel)
        toggle.foregroundColor = SettingsStore.shared.accentColor
        toggle.font = .caption.weight(.semibold)
        str.append(toggle)
        return str
    }

    private var displayText: String {
        guard !expanded, isTruncated else { return text }
        return String(text.prefix(collapsedLimit)) + "… "
    }

    private var toggleLabel: String {
        guard isTruncated else { return "" }
        return expanded ? " Less" : "More"
    }
}
