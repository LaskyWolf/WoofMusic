//
//  SongActionsMenu.swift
//  Trop
//
//  Created by 686udjie on 21/08/2026.
//

import GRDB
import SwiftUI

/// The "⋯" song menu: a native pull-down menu, like Apple Music.
/// Items that need more input open one sheet after the menu closes.
struct SongActionsMenu<MenuLabel: View>: View {
    let song: SongItem
    var showsQueueActions = true
    /// The full player's menu also offers the video, the sleep timer and Listen Together.
    var isPlayerMenu = false
    /// Collapses the full player so a pushed page is visible underneath.
    var onCollapseRequest: (() -> Void)?
    var onNavigate: ((DetailRoute) -> Void)?
    /// Shows a Select item that starts multi-select in the hosting list.
    var onSelect: (() -> Void)?
    /// Shows a destructive Remove from Playlist item (editable playlists only).
    var onRemove: (() -> Void)?
    /// Attaches the menu to the label's long press instead of making it a tap target.
    var asContextMenu = false
    /// Behind the lifted view. Nil is for a view that fills its own shape.
    var menuBackground: Color? = Color(.systemBackground)
    /// A row that has its own padding needs no more.
    var menuMargin: CGFloat = 6
    @ViewBuilder var label: () -> MenuLabel

    private enum Sheet: Identifiable {
        case playlist, radio, details, similar, artists, sleepTimer, shareCard, shareSong, listenTogether, devices
        var id: Self { self }
    }

    // LikeStore, DownloadManager, the pin DB read and the avatar fetch live in
    // the menu items below, so a row whose menu never opens observes nothing.
    @State private var pin = PinState()
    @State private var sheet: Sheet?
    @State private var confirmRemoveDownload = false
    @State private var confirmRemoveFromPlaylist = false
    @State private var confirmDeleteUpload = false
    @State private var isResolvingArtist = false

    /// Added from Files: nothing that needs YouTube works for it.
    private var isLocal: Bool { LocalSong.isLocal(song.videoId) }

    var body: some View {
        host {
            // Compact icon row at the top, like Apple Music's song menu.
            ControlGroup {
                LikeMenuButton(song: song)
                Button("Add to Playlist", systemImage: "text.badge.plus") { sheet = .playlist }
                Button("Share", systemImage: "square.and.arrow.up") { sheet = .shareSong }
            }
            .controlGroupStyle(.compactMenu)

            if let adder = song.addedBy {
                Section {
                    AddedByMenuItem(adder: adder)
                }
            }

            queueSection

            if song.isAvailable, !isLocal {
                DownloadMenuButton(song: song)
            }

            if isPlayerMenu { playerItems }

            moreMenu

            RemoveMenuItems(
                song: song, canRemove: onRemove != nil,
                confirmRemoveFromPlaylist: $confirmRemoveFromPlaylist,
                confirmRemoveDownload: $confirmRemoveDownload,
                confirmDeleteUpload: $confirmDeleteUpload
            )

            goToMenu
        }
        .confirmationDialog("Remove this download?", isPresented: $confirmRemoveDownload,
                            titleVisibility: .visible) {
            Button("Remove Download", role: .destructive) {
                Task { await DownloadManager.shared.delete(videoId: song.videoId) }
            }
        }
        .confirmationDialog("Remove this song?", isPresented: $confirmRemoveFromPlaylist,
                            titleVisibility: .visible) {
            Button("Remove", role: .destructive) { onRemove?() }
        }
        .confirmationDialog("Delete this upload from YouTube Music? This can't be undone.",
                            isPresented: $confirmDeleteUpload, titleVisibility: .visible) {
            Button("Delete Upload", role: .destructive) { UploadLibrary.shared.delete(song.videoId) }
        }
        .sheet(item: $sheet) { sheetContent($0) }
    }

    @ViewBuilder private var queueSection: some View {
        if showsQueueActions, song.isAvailable {
            Section {
                Button("Play Next", systemImage: "text.insert") {
                    Haptics.success()
                    NowPlaying.shared.enqueueNext(song)
                }
                Button("Add to Queue", systemImage: "text.append", action: addToQueue)
                if ListenTogether.shared.isGuest, !isLocal {
                    Button("Suggest to Room", systemImage: "person.2.wave.2") {
                        ListenTogether.shared.suggest(song)
                    }
                }
            }
        }
    }

    @ViewBuilder private var playerItems: some View {
        VideoMenuButton(song: song)
        sleepTimerMenu
        Button(
            ListenTogether.shared.roomCode.map { "Listen Together · \($0)" } ?? "Listen Together…",
            systemImage: "person.2.wave.2"
        ) { sheet = .listenTogether }
        Button("Devices…", systemImage: "macbook.and.iphone") { sheet = .devices }
    }

    @ViewBuilder private var moreMenu: some View {
        // The rarer actions share one item, so the menu fits the screen without scrolling.
        Menu("More", systemImage: "ellipsis.circle") {
            if song.isAvailable, !isLocal {
                Button("Start Radio…", systemImage: "dot.radiowaves.left.and.right") { sheet = .radio }
            }
            PinMenuButton(song: song, pin: pin)
            ShareCardMenuButton(videoId: song.videoId) { sheet = .shareCard }
            if let onSelect {
                Button("Select", systemImage: "checkmark.circle", action: onSelect)
            }
            BlockMenuItems(song: song)
        }
    }

    private var goToMenu: some View {
        Menu("Go To", systemImage: "arrow.forward.circle") {
            if !song.namedArtists.isEmpty {
                Button("Artist", systemImage: "music.mic", action: handleViewArtist)
                    .disabled(isResolvingArtist)
            }
            if let albumId = song.firstAlbumBrowseId {
                Button("Album", systemImage: "square.stack") {
                    navigate(.album(browseId: albumId))
                }
            }
            if !isLocal {
                Button("Similar Songs…", systemImage: "sparkles") { sheet = .similar }
            }
            Button("Song Details…", systemImage: "info.circle") { sheet = .details }
        }
    }

    /// A sheet page in its own navigation stack, with a Done button.
    private func doneStack(@ViewBuilder _ content: () -> some View) -> some View {
        NavigationStack {
            content()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { sheet = nil }
                    }
                }
        }
        .appSheetChrome()
    }

    @ViewBuilder private func sheetContent(_ sheet: Sheet) -> some View {
        switch sheet {
        case .playlist:
            AddSongToPlaylistSheet(song: song)
        case .radio:
            RadioOptionsSheet(song: song)
        case .details:
            doneStack { SongDetailsView(song: song) }
        case .similar:
            doneStack {
                SimilarSongsView(
                    song: song,
                    onNavigate: { navigate($0) },
                    onPlaySong: { similar, songs in
                        self.sheet = nil
                        PlaybackQueue.play(similar, in: songs, log: Log.search, context: "SimilarTo tap")
                        AppRouter.shared.expandPlayer()
                    }
                )
            }
        case .artists:
            ArtistPickerSheet(artists: song.namedArtists) { artist in
                self.sheet = nil
                openArtist(artist)
            }
        case .sleepTimer:
            SleepTimerSheet()
        case .shareCard:
            LyricShareComposer(videoId: song.videoId)
        case .shareSong:
            SongShareSheet(song: song)
        case .listenTogether:
            // Its own stack only as a sheet: Settings pushes it into its stack.
            doneStack { ListenTogetherView() }
        case .devices:
            DevicesView()
        }
    }

    /// The same items as a tap menu on the ⋯ button or as a long-press menu on a whole row.
    @ViewBuilder
    private func host<Items: View>(@ViewBuilder _ items: () -> Items) -> some View {
        if asContextMenu {
            label().liftedMenu(background: menuBackground, margin: menuMargin) { items() }
        } else {
            Menu { items() } label: { label() }
                .menuOrder(.fixed)
                .bouncesOnTap()
        }
    }

    private var sleepTimerMenu: some View {
        let timer = SleepTimer.shared
        return Button(
            timer.summary.map { "Sleep Timer · \($0)" } ?? "Sleep Timer…",
            systemImage: timer.isActive ? "moon.zzz.fill" : "moon.zzz"
        ) { sheet = .sleepTimer }
    }

    private func addToQueue() {
        Haptics.success()
        NowPlaying.shared.appendToQueue([song])
    }

    private func navigate(_ route: DetailRoute) {
        let hadSheet = sheet != nil
        sheet = nil
        onCollapseRequest?()
        // Appends directly to the selected tab's NavigationPath — plain state
        // mutation, so it lands even while the player is tearing down.
        if let onNavigate {
            // A sheet presented by the caller can't appear while this one is still dismissing.
            if hadSheet {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    onNavigate(route)
                }
            } else {
                onNavigate(route)
            }
        } else {
            AppRouter.shared.open(route)
        }
    }

    private func handleViewArtist() {
        guard !isResolvingArtist else { return }
        let namedArtists = song.namedArtists
        if namedArtists.count > 1 {
            sheet = .artists
            return
        }
        guard let artist = namedArtists.first else { return }
        openArtist(artist)
    }

    private func openArtist(_ artist: YTArtist) {
        if let id = artist.id {
            navigate(.artist(browseId: id))
            return
        }
        resolveArtistByName(artist.name)
    }

    private func resolveArtistByName(_ name: String) {
        guard !name.isEmpty else { return }
        isResolvingArtist = true
        let askedFrom = PageSpot()
        Task {
            defer { isResolvingArtist = false }
            var browseId: String?
            do {
                let json = try await SearchService.shared.search(query: name)
                let artists = SearchParser.parseSearchResults(from: json)
                    .flatMap(\.items)
                    .compactMap { item -> ArtistItem? in
                        if case .artist(let artist) = item { return artist }
                        return nil
                    }
                browseId = artists.bestMatch(forName: name)?.browseId
            } catch {
                browseId = nil
            }
            // A slow lookup doesn't pull the user off a page they opened meanwhile.
            if let browseId, PageSpot() == askedFrom {
                navigate(.artist(browseId: browseId))
            }
        }
    }
}

/// The page the user is on: the tab, every tab's pushed pages and the player's sheet.
private struct PageSpot: Equatable {
    let tab: Int
    let paths: [NavigationPath]
    let sheet: DetailRoute?

    init(_ router: AppRouter = .shared) {
        tab = router.selectedTabIndex
        paths = [router.homePath, router.libraryPath, router.explorePath, router.searchPath]
        sheet = router.sheetRoute
    }
}

extension SongItem {
    /// The artists Go To can open: those with a name, each name once (ignoring case and outer spaces).
    var namedArtists: [YTArtist] {
        var seen = Set<String>()
        return artists.filter { artist in
            let key = artist.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return seen.insert(key).inserted && !key.isEmpty
        }
    }
}

extension [ArtistItem] {
    /// The artist with exactly this name, ignoring case and outer spaces.
    /// Otherwise the first one, as search ranks them.
    func bestMatch(forName name: String) -> ArtistItem? {
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let exact = first {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines)
                .caseInsensitiveCompare(wanted) == .orderedSame
        }
        return exact ?? first
    }
}

// MARK: - Menu Items

// Built only with the menu's items, so their observers and tasks cost nothing
// for rows whose menu is never opened.

private struct LikeMenuButton: View {
    let song: SongItem
    @ObservedObject private var likeStore = LikeStore.shared

    var body: some View {
        let liked = likeStore.isLiked(videoId: song.videoId)
        Button(liked ? "Unlike" : "Like", systemImage: liked ? "heart.fill" : "heart") {
            if liked { Haptics.impact() } else { Haptics.success() }
            Task { await likeStore.toggle(song: song) }
        }
    }
}

/// Switches the full player between the song and its video. Only for songs that have one.
private struct VideoMenuButton: View {
    let song: SongItem
    private let videos = MusicVideos.shared

    var body: some View {
        if videos.hasVideo(song) {
            let isShown = videos.showsVideo(song)
            Button(isShown ? "Hide Video" : "Show Video", systemImage: isShown ? "photo" : "play.rectangle") {
                Haptics.selection()
                videos.toggle()
            }
        }
    }
}

private struct AddedByMenuItem: View {
    let adder: PlaylistContributor
    @State private var avatar: UIImage?

    var body: some View {
        // A menu shows the picture at icon size and the second Text as a subtitle.
        Button {} label: {
            Text("Added by \(adder.name)")
            if adder.isOwner { Text("Playlist owner") }
            if let avatar {
                Image(uiImage: avatar).renderingMode(.original)
            } else if adder.isOwner {
                Image(uiImage: CollaboratorIcon.make(avatar: nil, crowned: true)).renderingMode(.original)
            } else {
                Image(systemName: "person.crop.circle.fill")
            }
        }
        .task(id: adder.avatarUrl) {
            guard let url = adder.avatarUrl.flatMap(URL.init) else {
                avatar = nil
                return
            }
            let isOwner = adder.isOwner
            avatar = (try? await ArtworkLoader.image(for: url)).map { CollaboratorIcon.make(avatar: $0, crowned: isOwner) }
        }
    }
}

/// The pin state is owned by the menu, so the label stays right between openings;
/// it is refreshed from the database each time the items are built.
private struct PinMenuButton: View {
    let song: SongItem
    let pin: PinState

    var body: some View {
        Button(pin.isPinned ? "Unpin from Quick Picks" : "Pin to Quick Picks",
               systemImage: pin.isPinned ? "pin.slash" : "pin") {
            Task { await pin.toggle(song: song) }
        }
        .task(id: song.videoId) { await pin.load(videoId: song.videoId) }
    }
}

/// Only for the song playing now with its lyrics loaded, so the composer
/// reads them from the lyrics cache.
private struct ShareCardMenuButton: View {
    let videoId: String
    let action: () -> Void

    var body: some View {
        if NowPlaying.shared.videoId == videoId, LyricsState.shared.availableVideoIds.contains(videoId) {
            Button("Share Lyrics Card…", systemImage: "quote.bubble", action: action)
        }
    }
}

private struct DownloadMenuButton: View {
    let song: SongItem
    @ObservedObject private var downloadManager = DownloadManager.shared

    var body: some View {
        switch downloadManager.state(for: song.videoId) {
        case .completed:
            EmptyView()
        case .downloading:
            Button("Cancel Download", systemImage: "xmark.circle") {
                downloadManager.cancel(videoId: song.videoId)
            }
        case .notStarted, .failed:
            Button("Download", systemImage: "arrow.down.to.line") {
                Task { await downloadManager.download(song: song) }
            }
        }
    }
}

/// One compact entry for the destructive removals that apply to this song.
private struct RemoveMenuItems: View {
    let song: SongItem
    let canRemove: Bool
    @Binding var confirmRemoveFromPlaylist: Bool
    @Binding var confirmRemoveDownload: Bool
    @Binding var confirmDeleteUpload: Bool
    @ObservedObject private var downloadManager = DownloadManager.shared

    var body: some View {
        let hasDownload = downloadManager.state(for: song.videoId) == .completed
        let isUpload = song.musicVideoType == MusicUploads.musicVideoType
        if canRemove || hasDownload || isUpload {
            Section {
                Menu("Remove from…", systemImage: "minus.circle") {
                    if canRemove {
                        Button("from Playlist", systemImage: "music.note.list", role: .destructive) {
                            confirmRemoveFromPlaylist = true
                        }
                        .tint(.red)
                    }
                    if hasDownload {
                        Button("from Downloads", systemImage: "arrow.down.to.line", role: .destructive) {
                            confirmRemoveDownload = true
                        }
                        .tint(.red)
                    }
                    if isUpload {
                        Button("from Uploads", systemImage: "icloud.slash", role: .destructive) {
                            confirmDeleteUpload = true
                        }
                        .tint(.red)
                    }
                }
                .tint(.red)
            }
        }
    }
}

// MARK: - Go to Artist Picker

/// Lists a song's artists when it has several; tapping one opens that artist.
private struct ArtistPickerSheet: View {
    let artists: [YTArtist]
    let onPick: (YTArtist) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(artists, id: \.self) { artist in
                Button {
                    onPick(artist)
                } label: {
                    ArtistPickerRow(artist: artist)
                }
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            }
            .listStyle(.plain)
            .navigationTitle("Go to Artist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .appSheetChrome([.medium])
    }
}

/// Avatars and kinds per artist, kept for the session so reopening the
/// picker shows them at once.
@MainActor
private enum ArtistPickerCache {
    // ponytail: unbounded, one entry per artist opened from the picker; add eviction if it grows.
    static var thumbnails: [String: String] = [:]
    static var kinds: [String: String] = [:]
}

/// Profile picture, name and kind of act. The picture comes from the library
/// when the artist is saved, otherwise from the artist page.
private struct ArtistPickerRow: View {
    let artist: YTArtist
    @State private var thumbnailUrl: String?
    @State private var kind: String?

    private static let avatarSize = DesignTokens.artSmall

    init(artist: YTArtist) {
        self.artist = artist
        _thumbnailUrl = State(initialValue: artist.id.flatMap { ArtistPickerCache.thumbnails[$0] })
        _kind = State(initialValue: ArtistPickerCache.kinds[Self.kindKey(artist)])
    }

    var body: some View {
        HStack(spacing: DesignTokens.menuRowSpacing) {
            ZStack {
                Circle().fill(Color(.tertiarySystemFill))
                if let thumbnailUrl {
                    AsyncImageView(url: thumbnailUrl)
                } else {
                    Image(systemName: "person.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: Self.avatarSize, height: Self.avatarSize)
            .clipShape(Circle())

            VStack(alignment: .leading, spacing: 3) {
                Text(artist.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(kind ?? "Artist")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .task(id: artist.id) {
            if thumbnailUrl == nil, let browseId = artist.id,
               let url = await Self.thumbnailUrl(browseId: browseId) {
                ArtistPickerCache.thumbnails[browseId] = url
                thumbnailUrl = url
            }
            if kind == nil, let found = await ArtistKindService.shared.kind(for: artist.name) {
                ArtistPickerCache.kinds[Self.kindKey(artist)] = found
                kind = found
            }
        }
    }

    /// Browse id when known; the name otherwise, which is what the kind lookup uses.
    private static func kindKey(_ artist: YTArtist) -> String {
        artist.id ?? artist.name
    }

    private static func thumbnailUrl(browseId: String) async -> String? {
        let pixels = Int(avatarSize * 3)
        if let saved = try? await DatabaseService.shared.fetchOne(ArtistEntity.self, key: browseId)?.thumbnailUrl {
            return ArtworkURLs.sized(saved, width: pixels, height: pixels)
        }
        guard let json = try? await InnerTubeClient.tropShared.browse(browseId: browseId) else { return nil }
        let page = ArtistPageParser.parse(json, browseId: browseId)
        return ArtworkURLs.sized(page.thumbnailUrl, width: pixels, height: pixels)
    }
}

// MARK: - Details (Nerdy Metadata)

struct SongDetailsView: View {
    let song: SongItem

    @State private var stream: PlaybackResult?
    @State private var formatEntity: FormatEntity?
    @State private var viewCountText: String?
    @State private var resolvedDuration: Int = 0
    @State private var streamSize: Int64?

    private var effectiveDuration: Int {
        song.duration > 0 ? song.duration : resolvedDuration
    }

    var body: some View {
        List {
            trackSection
            streamSection
            statsSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Details")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadMetadata() }
    }

    // MARK: Sections

    private var trackSection: some View {
        Section("Track") {
            row("Title", song.title)
            row("Artists", song.artistNamesDisplay)
            if let album = song.album {
                row("Album", album)
            }
            row("Duration", effectiveDuration.formattedDuration)
            row("Video ID", song.videoId, monospaced: true)
        }
    }

    @ViewBuilder
    private var streamSection: some View {
        Section("Stream") {
            if let s = stream {
                row("Client", s.clientName)
                row("ITAG", "\(s.itag)", monospaced: true)
                row("Bitrate", "\(s.bitrate / 1000) kbps")
                row("Audio quality", s.audioQuality.replacingOccurrences(of: "AUDIO_QUALITY_", with: ""))
                if let loudness = s.loudnessDb {
                    row("Loudness", String(format: "%.1f dB", loudness))
                }
                if let streamSize {
                    row("Size", ByteCountFormatter.string(fromByteCount: streamSize, countStyle: .file))
                }
                row("Expires in", "\(s.expiresInSeconds)s")
            } else if let f = formatEntity {
                row("Source", "Cached format")
                row("ITAG", "\(f.itag)", monospaced: true)
                row("Bitrate", "\(f.bitrate / 1000) kbps")
                if f.contentLength > 0 {
                    row("Size", ByteCountFormatter.string(fromByteCount: f.contentLength, countStyle: .file))
                }
            } else {
                row("Status", "Not resolved yet")
            }
        }
    }

    private var statsSection: some View {
        Section("Stats") {
            row("Views", viewCountText ?? "Loading…")
        }
    }

    // MARK: Building Blocks

    private func row(_ label: String, _ value: String, monospaced: Bool = false) -> some View {
        HStack(alignment: .top) {
            Text(label.localized)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer(minLength: 16)
            Text(value.isEmpty ? "—" : value)
                .font(monospaced ? .footnote.monospaced() : .callout)
                .multilineTextAlignment(.trailing)
                .lineLimit(3)
        }
    }

    // MARK: Helpers

    private func loadMetadata() async {
        guard !LocalSong.isLocal(song.videoId) else {
            viewCountText = "—"
            return
        }
        if song.duration <= 0 {
            if let duration = await InnerTubeClient.tropShared.resolveDuration(videoId: song.videoId) {
                resolvedDuration = duration
            }
        }
        stream = await StreamCache.shared.get(videoId: song.videoId)
        formatEntity = try? await DatabaseService.shared.fetchOne(FormatEntity.self, key: song.videoId)
        if let response: PlayerResponse = try? await InnerTubeClient.tropShared.playerResponse(videoId: song.videoId),
           let raw = response.videoDetails?.viewCount,
           let count = Int(raw) {
            viewCountText = count.formattedViews()
        } else {
            viewCountText = "Unavailable"
        }
        if let url = stream.flatMap({ URL(string: $0.streamUrl) }) { streamSize = await InnerTubeClient.tropShared.mediaContentLength(of: url) }
    }
}
