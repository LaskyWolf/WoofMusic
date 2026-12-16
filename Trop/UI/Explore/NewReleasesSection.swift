//
//  NewReleasesSection.swift
//  Trop
//

import SwiftUI

/// Explore's "New albums & singles" shelf: a rounded backdrop holding
/// portrait cards tinted with each album's own artwork colours.
struct NewReleasesSection: View {
    let section: ExploreSection
    /// Release kind per album browseId ("Single", "Album", "EP").
    let kinds: [String: String]
    var onOpen: (YTItem) -> Void

    static let backdropRadius: CGFloat = 22
    static let inset: CGFloat = 12
    static let cardSpacing: CGFloat = 10

    private var albums: [AlbumItem] { Self.albumItems(in: section.items) }

    /// Only the albums of the shelf, in order.
    static func albumItems(in items: [YTItem]) -> [AlbumItem] {
        items.compactMap { item in
            if case .album(let album) = item { return album }
            return nil
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.backdropRadius, style: .continuous)
        VStack(alignment: .leading, spacing: Self.inset) {
            Text("New albums and singles")
                .font(.title3.bold())
                .padding(.horizontal, Self.inset + 2)
                .accessibilityAddTraits(.isHeader)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: Self.cardSpacing) {
                    ForEach(albums, id: \.browseId) { album in
                        NewReleaseCard(album: album, kind: kinds[album.browseId]) {
                            onOpen(.album(album))
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, Self.inset, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            // The cards' glow reaches below them; the backdrop still crops it.
            .scrollClipDisabled()
        }
        .padding(.top, Self.inset + 2)
        .padding(.bottom, Self.inset)
        .background(shape.fill(Color(.secondarySystemBackground)))
        // Cards scrolling past the edge stay inside the rounded corners.
        .clipShape(shape)
        .padding(.horizontal, DesignTokens.screenHPadding)
        // Under the filter chips: the same gap as Library's shortcut tiles.
        .padding(.top, 8)
        .padding(.bottom, DesignTokens.sectionGap)
    }
}

// MARK: - Playback

/// Which album the new releases cards started, so a card can tell the queue
/// still holds its album even when album tracks carry no `albumId`.
@MainActor
enum NewReleasePlayback {
    /// Not observed: cards re-render through the `NowPlaying` reads in `isCurrent`.
    static var started: (browseId: String, videoIds: Set<String>)?

    /// True while the current song belongs to the album `browseId`.
    static func isCurrent(_ browseId: String) -> Bool {
        let np = NowPlaying.shared
        guard let videoId = np.videoId else { return false }
        if let started, started.browseId == browseId, started.videoIds.contains(videoId) { return true }
        return np.queueSongs.indices.contains(np.queueIndex)
            && np.queueSongs[np.queueIndex].videoId == videoId
            && np.queueSongs[np.queueIndex].albumId == browseId
    }
}

/// Artwork colours per browseId (albums here, podcasts on Home's radio dial
/// tiles), kept for the session so scrolling back doesn't flash the neutral
/// background again.
@MainActor
enum ReleaseColors {
    // ponytail: unbounded, fine for two small shelves; add eviction if more shelves use it.
    static var cache: [String: [Color]] = [:]
}

// MARK: - Card

/// Portrait card: cover with a vinyl disc behind it, kind/year, title, artist,
/// then Play and Save. The disc slides out and spins while the album plays.
struct NewReleaseCard: View {
    let album: AlbumItem
    let kind: String?
    var onOpen: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var colors: [Color]?
    /// Loads the album only when Play or Save needs its songs.
    @State private var model: AlbumDetailViewModel
    @State private var isStarting = false
    /// The disc is out while this album plays; it goes back in for a moment on
    /// every song change, like swapping records, and stays in once another album plays.
    @State private var discOut = false
    /// Turns on only once a start has taken longer than `PlayPauseGlyph.spinnerDelay`.
    @State private var showsSpinner = false

    static let size = CGSize(width: 150, height: 267)
    static let radius: CGFloat = 18
    static let inset: CGFloat = 12
    static let coverSize = DesignTokens.artMedium
    static let discSize = coverSize - 4
    /// How far the disc slides out from behind the cover while playing.
    static let discSlide: CGFloat = 20

    init(album: AlbumItem, kind: String?, onOpen: @escaping () -> Void) {
        self.album = album
        self.kind = kind
        self.onOpen = onOpen
        _colors = State(initialValue: ReleaseColors.cache[album.browseId])
        _model = State(initialValue: AlbumDetailViewModel(browseId: album.browseId))
    }

    private var np: NowPlaying { NowPlaying.shared }

    /// The colour at the bottom of the card gradient, where the glow sits.
    private var glowColor: Color { Self.glowColor(colors, isLight: isLight) }

    /// The light theme's card is pale with black text, as on the desktop.
    private var isLight: Bool { colorScheme == .light }

    /// What's written on the card: white, or black on the light theme's pale card.
    private var ink: Color { isLight ? .black : .white }

    static func glowColor(_ colors: [Color]?, isLight: Bool = false) -> Color {
        guard let last = colors?.last else { return isLight ? pale : Color(white: 0.22) }
        return isLight ? last.mix(with: .white, by: 0.6) : last.mix(with: .black, by: 0.45)
    }

    /// The light theme's card before the cover's colours are known.
    static let pale = Color(red: 0.9, green: 0.9, blue: 0.91)

    private var artistLine: String {
        album.artists.map(\.name).joined(separator: ", ")
    }

    private var isDownloaded: Bool {
        DownloadedCollections.shared.isComplete(.album(browseId: album.browseId))
    }

    /// "Single", "Album · 2026".
    private var meta: String? { Self.metaLine(kind: kind, year: album.year) }

    static func metaLine(kind: String?, year: Int?) -> String? {
        let parts = [kind, year.map { String($0) }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Title, artists, kind ("Album" when unknown), then "Downloaded" when it is.
    static func accessibilityLabel(title: String, artists: String, kind: String?, isDownloaded: Bool) -> String {
        [title, artists, kind ?? "Album", isDownloaded ? "Downloaded" : ""]
            .filter { !$0.isEmpty }.joined(separator: ", ")
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        let isCurrent = NewReleasePlayback.isCurrent(album.browseId)
        let isPlaying = isCurrent && np.isPlaying

        VStack(alignment: .leading, spacing: 0) {
            info(isCurrent: isCurrent, spinning: isPlaying && !reduceMotion)
            Spacer(minLength: 8)
            buttons(isPlaying: isPlaying)
        }
        .padding(Self.inset)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(Self.backdrop(colors, isLight: isLight))
        .clipShape(shape)
        // A glow in the card's bottom colour (the darkened one).
        .shadow(color: glowColor.opacity(0.5), radius: 8, y: 5)
        .contentShape(shape)
        .contentShape(.contextMenuPreview, shape)
        // The buttons take their own taps; anywhere else opens the album.
        .onTapGesture(perform: onOpen)
        .cardMenu(for: .album(album), background: nil)
        // The fixed card height holds the text up to this size.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .contain)
        .task(id: album.browseId) {
            await model.refreshSavedState()
            await loadColors()
        }
        .onAppear { discOut = isCurrent }
        .onChange(of: isCurrent) { _, current in discOut = current }
        .task(id: np.videoId) {
            guard discOut else { return }
            discOut = false
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            discOut = NewReleasePlayback.isCurrent(album.browseId)
        }
    }

    // MARK: Parts

    private func info(isCurrent: Bool, spinning: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ZStack {
                VinylDisc(size: Self.discSize, label: colors?.first ?? Color(white: 0.45), spinning: spinning)
                    .offset(x: discOut ? Self.discSlide : 0)
                    .animation(.spring(response: 0.5, dampingFraction: 0.72), value: discOut)
                AsyncImageView(url: album.thumbnailUrl)
                    .frame(width: Self.coverSize, height: Self.coverSize)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    // Explore opens it through YTItemRouter, so the same route.
                    .coverZoomSource(YTItemRouter.detailRoute(for: .album(album)))
                    .shadow(color: .black.opacity(0.35), radius: 6, x: 2, y: 4)
                    .coverMark {
                        if isDownloaded { DownloadedGlyph(isOnCover: true) }
                    }
            }
            .frame(width: Self.coverSize, height: Self.coverSize)
            .padding(.bottom, 8)

            if let meta {
                Text(meta)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(ink.opacity(0.75))
                    .lineLimit(1)
            }
            Text(album.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ink)
                .lineLimit(1)
            if !artistLine.isEmpty {
                Text(artistLine)
                    .font(.caption)
                    .foregroundStyle(ink.opacity(0.75))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.accessibilityLabel(
            title: album.title, artists: artistLine, kind: kind, isDownloaded: isDownloaded
        ))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onOpen() }
    }

    /// Icon-only round buttons on the trailing side: Save, then Play.
    private func buttons(isPlaying: Bool) -> some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)

            Button {
                Task { await toggleSave() }
            } label: {
                // Its empty shape takes the card's ink.
                VoteSticker(art: .bookmark, isOn: model.isSaved, emptyColor: ink.opacity(0.6))
                    .frame(width: 28, height: 28)
                    .frame(width: Self.buttonSize, height: Self.buttonSize)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(model.isSaved ? "Remove from Library" : "Save to Library")

            Button(action: playTapped) {
                Self.roundIcon(isPlaying ? "pause.fill" : "play.fill",
                               fill: SettingsStore.shared.accentColor, foreground: SettingsStore.shared.accentColor.readableInk,
                               isBusy: showsSpinner, size: Self.playSize)
            }
            .disabled(isStarting)
            .task(id: isStarting) {
                guard isStarting else { showsSpinner = false; return }
                try? await Task.sleep(for: PlayPauseGlyph.spinnerDelay)
                if !Task.isCancelled { showsSpinner = true }
            }
            .accessibilityLabel(isPlaying ? "Pause" : "Play")
        }
        .buttonStyle(ZoomPressStyle(scale: 0.92))
    }

    static let buttonSize: CGFloat = 38
    /// Play is larger than the buttons beside it, like WoofTube's New Videos card.
    static let playSize: CGFloat = 50

    static func roundIcon(_ systemImage: String, fill: Color, foreground: Color, isBusy: Bool, size: CGFloat = buttonSize) -> some View {
        ZStack {
            if isBusy {
                ProgressView()
                    .controlSize(.small)
                    .tint(foreground)
            } else {
                Image(systemName: systemImage)
                    .font(.system(size: size * 0.38, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        .foregroundStyle(foreground)
        .frame(width: size, height: size)
        .background(Circle().fill(fill))
        .contentShape(Circle())
    }

    /// Neutral grey until the artwork colours are ready, then the album's
    /// gradient fades in. The bottom shade keeps white text legible on light art.
    /// In the light theme the card is a pale shade of the cover for black text,
    /// and the bottom shade lightens instead.
    static func backdrop(_ colors: [Color]?, isLight: Bool = false) -> some View {
        ZStack {
            isLight ? pale : Color(white: 0.22)
            if let colors, let first = colors.first, let last = colors.last {
                LinearGradient(
                    colors: isLight
                        ? [first.mix(with: .white, by: 0.8), last.mix(with: .white, by: 0.6)]
                        : [first.mix(with: .black, by: 0.1), last.mix(with: .black, by: 0.45)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .transition(.opacity)
            }
            LinearGradient(
                stops: [.init(color: .clear, location: 0.35), .init(color: (isLight ? Color.white : .black).opacity(0.4), location: 1)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    // MARK: Actions

    /// This album playing → pause/resume; otherwise start the album.
    private func playTapped() {
        if NewReleasePlayback.isCurrent(album.browseId) {
            PlayerController.shared.togglePlayPause()
            return
        }
        Task {
            isStarting = true
            defer { isStarting = false }
            if model.album == nil { await model.load() }
            guard let songs = model.album?.songs, !songs.isEmpty else { return }
            NewReleasePlayback.started = (album.browseId, Set(songs.map(\.videoId)))
            PlaybackQueue.play(songs, log: Log.explore, context: "Playing new release \(album.title)")
        }
    }

    /// Same save as the album page's "Save to Library", which needs the album loaded.
    private func toggleSave() async {
        if model.album == nil { await model.load() }
        await model.toggleSave()
    }

    private func loadColors() async {
        guard colors == nil,
              let url = album.thumbnailUrl.flatMap({ URL(string: $0) }),
              let image = try? await ArtworkLoader.image(for: url) else { return }
        let extracted = await Task.detached(priority: .utility) { image.extractDominantColors() }.value
        ReleaseColors.cache[album.browseId] = extracted
        withAnimation(.easeInOut(duration: 0.4)) { colors = extracted }
    }
}

// MARK: - Vinyl

/// Black record with fine grooves and a label in the album colour. Spins at
/// 33⅓ rpm while `spinning`; the sheen stays still, like light on a real record.
private struct VinylDisc: View {
    let size: CGFloat
    let label: Color
    let spinning: Bool

    var body: some View {
        TimelineView(.animation(paused: !spinning)) { context in
            record
                .rotationEffect(.degrees(Self.angle(at: context.date)))
        }
        .overlay {
            Circle()
                .fill(AngularGradient(
                    colors: [.clear, .white.opacity(0.1), .clear, .clear, .white.opacity(0.06), .clear],
                    center: .center
                ))
                .allowsHitTesting(false)
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.35), radius: 4, x: 1, y: 3)
        .accessibilityHidden(true)
    }

    private var record: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(
                    colors: [Color(white: 0.14), Color(white: 0.04)],
                    center: .center,
                    startRadius: size * 0.18,
                    endRadius: size / 2
                ))
            ForEach(1..<7, id: \.self) { ring in
                Circle()
                    .stroke(.white.opacity(0.07), lineWidth: 0.5)
                    .frame(width: size * (0.42 + CGFloat(ring) * 0.09))
            }
            Circle()
                .fill(label)
                .frame(width: size * 0.36)
            // Off-centre mark, so the spin shows on the round grooves.
            Capsule()
                .fill(.white.opacity(0.55))
                .frame(width: size * 0.09, height: 2)
                .offset(x: size * 0.09)
            Circle()
                .fill(.black)
                .frame(width: 4, height: 4)
        }
        .frame(width: size, height: size)
    }

    /// 33⅓ rpm = 200° per second.
    private static func angle(at date: Date) -> Double {
        (date.timeIntervalSinceReferenceDate * 200).truncatingRemainder(dividingBy: 360)
    }
}

// MARK: - Skeleton

/// Loading placeholder for `NewReleasesSection`: the backdrop, title lines
/// and two portrait cards.
struct NewReleasesSkeleton: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: NewReleasesSection.backdropRadius, style: .continuous)
        VStack(alignment: .leading, spacing: NewReleasesSection.inset) {
            ShimmerBlock(width: 200, height: 20, radius: 6)
                .padding(.horizontal, NewReleasesSection.inset + 2)
            HStack(spacing: NewReleasesSection.cardSpacing) {
                ForEach(0..<2, id: \.self) { _ in
                    ShimmerBlock(
                        width: NewReleaseCard.size.width,
                        height: NewReleaseCard.size.height,
                        radius: NewReleaseCard.radius
                    )
                }
            }
            .padding(.horizontal, NewReleasesSection.inset)
        }
        .padding(.top, NewReleasesSection.inset + 2)
        .padding(.bottom, NewReleasesSection.inset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Color(.secondarySystemBackground)))
        .clipShape(shape)
        .padding(.horizontal, DesignTokens.screenHPadding)
        .padding(.top, 8)
        .padding(.bottom, DesignTokens.sectionGap)
    }
}
