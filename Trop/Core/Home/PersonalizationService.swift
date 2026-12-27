//
//  PersonalizationService.swift
//  Trop
//
//  Created by 686udjie on 01/07/2026.
//

import Foundation

actor PersonalizationService {
    nonisolated static let shared = PersonalizationService()
    private let db = DatabaseService.shared
    private let innerTube = InnerTubeClient.tropShared

    private var enrichmentTasks: [Task<Void, Never>] = []

    // MARK: - Phase 1: Local sections (fast, load immediately)

    func buildQuickPicks(limit: Int = 12) async -> HomeSection {
        guard let songs = try? await db.fetchLikedSongs(), !songs.isEmpty else {
            return .quickPicks(items: [])
        }
        let picked = songs.shuffled().prefix(max(limit, 1))
        let initialItems = picked.toSongItems().map(YTItem.song)
        let section = HomeSection.quickPicks(items: Array(initialItems))
        let task = Task { [weak self] in
            guard let self else { return }
            await self.enrichLikedSongs(songs: Array(picked))
        }
        recordEnrichment(task)
        return section
    }

    func buildKeepListening() async -> HomeSection {
        // A year back: the newest plays still come first, and someone returning
        // after a month away keeps the section.
        let recentSongs = await keepListeningRows("recent songs") { try await db.fetchRecentSongs(days: 365, limit: 6) }
        var items = recentSongs.prefix(8).map { YTItem.song(SongItem(entity: $0)) }
        let albums = await keepListeningRows("albums") { try await db.fetchAlbums(limit: 4) }
        items += albums.prefix(max(0, 12 - items.count)).map { .album(AlbumItem(entity: $0)) }
        let artists = await keepListeningRows("artists") { try await db.fetchArtists(limit: 4) }
        items += artists.prefix(max(0, 16 - items.count)).map { .artist(ArtistItem(entity: $0)) }

        if items.isEmpty { Log.homeViewModel.notice("Keep Listening has no plays, albums or artists to show") }

        let section = HomeSection.keepListening(items: items)
        let task = Task { [weak self] in
            guard let self else { return }
            await self.enrichLikedSongs(songs: recentSongs)
        }
        recordEnrichment(task)
        return section
    }

    /// A failed read leaves that part out of the section and goes to Diagnostics.
    private func keepListeningRows<Item>(_ name: String, _ fetch: () async throws -> [Item]) async -> [Item] {
        do {
            return try await fetch()
        } catch {
            if !error.isCancellation { Log.homeViewModel.error("Keep Listening: reading \(name) failed: \(error)") }
            return []
        }
    }

    private func enrichLikedSongs(songs: [SongEntity]) async {
        for entity in songs where entity.title.isEmpty {
            guard let metadata = try? await fetchSongMetadata(videoId: entity.id),
                  !metadata.title.isEmpty,
                  // Re-read: likes or play time saved during the fetch must survive.
                  let fresh = try? await db.fetchOne(SongEntity.self, key: entity.id) else { continue }
            var enriched = SongEntity(sync: SyncSong.merging(fresh.toSync(), with: metadata))
            enriched.isUnavailable = fresh.isUnavailable
            try? await db.save(enriched)
        }
    }

    func buildForgottenFavorites() async -> HomeSection {
        guard let songs = try? await db.fetchForgottenFavorites(days: 60, limit: 10), !songs.isEmpty else {
            return .forgottenFavorites(items: [])
        }
        let initialItems = songs.toSongItems().map(YTItem.song)
        let section = HomeSection.forgottenFavorites(items: initialItems)
        let task = Task { [weak self] in
            guard let self else { return }
            await self.enrichForgottenFavorites()
        }
        recordEnrichment(task)
        return section
    }

    private func enrichForgottenFavorites() async {
        guard let songs = try? await db.fetchForgottenFavorites(days: 60, limit: 10) else { return }
        let toEnrich = songs.filter { $0.title.isEmpty }.prefix(3)
        guard !toEnrich.isEmpty else { return }
        var didEnrich = false
        for entity in toEnrich {
            guard let metadata = try? await fetchSongMetadata(videoId: entity.id),
                  !metadata.title.isEmpty,
                  // Re-read: likes or play time saved during the fetch must survive.
                  let fresh = try? await db.fetchOne(SongEntity.self, key: entity.id) else { continue }
            var enriched = SongEntity(sync: SyncSong.merging(fresh.toSync(), with: metadata))
            enriched.isUnavailable = fresh.isUnavailable
            try? await db.save(enriched)
            didEnrich = true
        }
        if didEnrich {
            await MainActor.run {
                NotificationCenter.default.post(name: .personalizationDataUpdated, object: nil)
            }
        }
    }

    // MARK: - Phase 2: API-based sections (load in background)

    func buildDailyDiscover() async -> HomeSection {
        guard await isLoggedIn() else { return .dailyDiscover(items: []) }
        guard let likedSongs = try? await db.fetchLikedSongs(), !likedSongs.isEmpty else {
            return .dailyDiscover(items: [])
        }

        let seeds = likedSongs.shuffled().prefix(3)
        var seenIds = Set<String>()
        var discovered: [YTItem] = []

        for song in seeds where discovered.count < 10 {
            // One radio fills the 10 items; the automix call would only add more.
            guard let radio = try? await fetchRadio(videoId: song.id, options: .default, includeAutomix: false) else { continue }
            Self.appendUnseen(radio.songs, to: &discovered, seen: &seenIds, limit: 10)
        }

        return .dailyDiscover(items: discovered)
    }

    /// Appends songs not seen yet, in order, until `items` holds `limit`.
    /// Songs after the limit stay unseen, so they can still come from a later radio.
    static func appendUnseen(_ songs: [SongItem], to items: inout [YTItem], seen: inout Set<String>, limit: Int) {
        for song in songs where items.count < limit && seen.insert(song.videoId).inserted {
            items.append(.song(song))
        }
    }

    /// "Similar to <artist>" sections and community playlists, both parsed
    /// from one browse of each top artist's page.
    func buildArtistSections() async -> (similar: [HomeSection], community: HomeSection) {
        guard await isLoggedIn(),
              let topArtists = try? await db.fetchArtists(limit: 3), !topArtists.isEmpty else {
            return ([], .fromTheCommunity(items: []))
        }

        var sections: [HomeSection] = []
        var seenIds = Set<String>()
        var communityPlaylists: [YTItem] = []

        for artist in topArtists.prefix(3) {
            guard let json = try? await innerTube.browse(browseId: artist.id) else { continue }

            if let items = RadioParser.relatedItems(json), !items.isEmpty {
                sections.append(.similarRecommendation(items: items, title: String(format: "Similar to %@".localized, artist.name)))
            }

            guard communityPlaylists.count < 5 else { continue }
            addCommunityPlaylists(from: json, to: &communityPlaylists, seenIds: &seenIds)
        }

        return (sections, .fromTheCommunity(items: communityPlaylists))
    }

    /// Adds the artist page's community playlists not seen yet, up to 5 in all.
    private func addCommunityPlaylists(from json: [String: Any], to communityPlaylists: inout [YTItem], seenIds: inout Set<String>) {
        for playlist in LibraryBrowseParser.extractCommunityPlaylists(from: json) {
            let pid = LibraryBrowseParser.normalizePlaylistId(playlist.browseId)
            guard !seenIds.contains(pid) else { continue }
            seenIds.insert(pid)
            communityPlaylists.append(.playlist(PlaylistItem(
                id: pid, title: playlist.title,
                author: nil, thumbnailUrl: playlist.thumbnailUrl,
                songCount: playlist.songCount
            )))
            if communityPlaylists.count >= 5 { break }
        }
    }

    // MARK: - Helpers

    /// Tracks a background enrichment task so `drainEnrichments()` can
    /// wait for it to complete.
    private func recordEnrichment(_ task: Task<Void, Never>) {
        enrichmentTasks.append(task)
        Task { [weak self] in
            await task.value
            await self?.removeEnrichment(task)
        }
    }

    private func removeEnrichment(_ task: Task<Void, Never>) {
        enrichmentTasks.removeAll { $0 == task }
    }

    /// Awaits all in-flight background enrichment tasks. Use this before
    /// re-reading derived state so the next query sees freshly-saved data.
    func drainEnrichments() async {
        let tasks = enrichmentTasks
        for task in tasks { await task.value }
    }

    private func fetchSongMetadata(videoId: String) async throws -> SongMetadata? {
        guard !LocalSong.isLocal(videoId) else { return nil }
        let json: [String: Any]
        do {
            json = try await innerTube.player(videoId: videoId)
        } catch {
            return nil
        }
        return Self.songMetadata(fromPlayer: json)
    }

    /// The title, author, length and last thumbnail of a `player` answer. Nil without a title.
    static func songMetadata(fromPlayer json: [String: Any]) -> SongMetadata? {
        guard let videoDetails = json["videoDetails"] as? [String: Any] else { return nil }
        let title = videoDetails["title"] as? String ?? ""
        let author = videoDetails["author"] as? String
        let lengthSeconds = videoDetails["lengthSeconds"] as? String
        let duration = lengthSeconds.flatMap { Int($0) } ?? 0
        var thumbnailUrl: String?
        if let thumbs = videoDetails["thumbnail"] as? [String: Any],
           let list = thumbs["thumbnails"] as? [[String: Any]] {
            thumbnailUrl = list.last?["url"] as? String
        }
        guard !title.isEmpty else { return nil }
        return SongMetadata(title: title, artistName: author, thumbnailUrl: thumbnailUrl, duration: duration, albumName: nil)
    }

    private func isLoggedIn() async -> Bool {
        let store = CookieStore()
        return await store.isLoggedIn()
    }

    func fetchRadio(videoId: String) async throws -> (songs: [SongItem], currentIndex: Int) {
        try await fetchRadio(videoId: videoId, options: .default)
    }

    func fetchRadio(
        videoId: String,
        options: RadioOptions,
        includeAutomix: Bool = true
    ) async throws -> (songs: [SongItem], currentIndex: Int) {
        guard !LocalSong.isLocal(videoId) else { throw LocalSong.NotOnYouTube() }
        let json = try await innerTube.next(videoId: videoId, playlistId: "RDAMVM\(videoId)")
        guard let panel = RadioParser.panel(json) else { throw NSError(domain: "fetchRadio", code: 2, userInfo: [:]) }
        let blocked = await BlockList.shared.contents
        let found = RadioParser.songs(in: panel)
        var songs = found.songs
        guard !songs.isEmpty else { throw NSError(domain: "fetchRadio", code: 1, userInfo: [:]) }
        if includeAutomix, let automix = await automixSongs(in: panel) {
            let ids = Set(songs.map(\.videoId))
            songs += automix.filter { !ids.contains($0.videoId) }
        }
        guard let radio = RadioParser.shaped(songs, current: found.current, options: options) else {
            throw NSError(domain: "fetchRadio", code: 1, userInfo: [:])
        }
        // The song the radio is built from stays, even when it is blocked.
        let playing = radio.songs.indices.contains(radio.currentIndex) ? radio.songs[radio.currentIndex].videoId : nil
        let allowed = radio.songs.filter { $0.videoId == playing || !blocked.blocks($0) }
        return (allowed, allowed.firstIndex { $0.videoId == playing } ?? 0)
    }

    private func automixSongs(in panel: [[String: Any]]) async -> [SongItem]? {
        guard let automix = RadioParser.automix(in: panel),
              let json = try? await innerTube.next(videoId: automix.videoId, playlistId: automix.playlistId),
              let autoPanel = RadioParser.panel(json) else { return nil }
        let songs = RadioParser.songs(in: autoPanel).songs
        return songs.isEmpty ? nil : songs
    }
}
