//
//  SearchViewModel.swift
//  Trop
//
//  Created by 686udjie on 03/07/2026.
//

import Foundation
import SwiftUI

/// Result ordering for the search screen.
enum SearchSort: String, CaseIterable {
    case relevant
    case date
    case recent
    case rating

    var title: String {
        switch self {
        case .relevant: return "Most Relevant"
        case .date: return "Date Released"
        case .recent: return "Recently Played"
        case .rating: return "Rating"
        }
    }
}
/// Drives the search screen.
///
/// Results belong to the last *submitted* query and stay visible until a
/// new submission replaces them.
@MainActor
@Observable
final class SearchViewModel {

    static let placeholder = "Songs, artists, albums"

    // MARK: - Phase

    enum Phase {
        /// Nothing submitted yet: recent searches / empty state.
        case idle
        /// Fetching results for the submitted query.
        case loading
        /// Showing results for the submitted query.
        case results
        /// Submitted query returned nothing.
        case noResults
        /// Submission failed.
        case failed
    }

    private(set) var phase: Phase = .idle

    // MARK: - Field & results

    /// Live text of the search field.
    var fieldText = "" {
        didSet {
            guard fieldText != oldValue else { return }
            handleFieldTextChange()
        }
    }

    /// Query whose results are currently held (if any).
    private(set) var submittedQuery = ""

    private(set) var results: [SearchSection] = []

    // MARK: - Local matches (populated per submission, for Library filter)

    var localSongs: [SongEntity] = []
    var localArtists: [ArtistEntity] = []
    var localAlbums: [AlbumEntity] = []
    var localPlaylists: [PlaylistEntity] = []

    // MARK: - Filtering & sorting

    var selectedSectionFilter: String?
    var isShowingLibrary = false

    /// Active result ordering (persisted).
    var sort: SearchSort {
        didSet {
            guard sort != oldValue else { return }
            UserDefaults.standard.set(sort.rawValue, forKey: Self.sortKey)
            if sort == .recent {
                preloadRecencyMap()
            }
        }
    }

    /// Artist hero for artist queries (top result is an artist).
    private(set) var heroArtist: ArtistItem?
    /// The hero card's audience line, such as "12.3M monthly audience".
    private(set) var heroDetail: String?

    /// Latest play timestamp per videoId, for Recently Played sorting.
    /// Shared across instances — the search view model is recreated on tab
    /// visits and sorts with the last map while a refetch runs.
    private static var sharedRecencyMap: [String: Date]?
    private static var recencyFetchInFlight = false
    private var recencyMap: [String: Date]? {
        get { Self.sharedRecencyMap }
        set { Self.sharedRecencyMap = newValue }
    }

    /// The map comes from the history of the profile that was active.
    static func forgetRecency() {
        sharedRecencyMap = nil
    }

    // MARK: - Submission outcome

    var error: Error?

    // MARK: - History

    var searchHistory: [SearchHistoryEntity] = []

    private var fetchTask: Task<Void, Never>?

    // MARK: - Suggestions

    /// Completions for the text being typed. The last ones stay until the next
    /// arrive, so the list doesn't flash at each letter.
    private(set) var suggestions: [String] = []

    private var suggestionTask: Task<Void, Never>?

    private static let maxMatchingHistoryEntries = 3

    private var typedQuery: String {
        fieldText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isTyping: Bool { !typedQuery.isEmpty }

    /// Earlier searches that contain what is being typed.
    var matchingHistory: [SearchHistoryEntity] {
        Array(searchHistory.filter { $0.query.localizedStandardContains(typedQuery) }.prefix(Self.maxMatchingHistoryEntries))
    }

    /// Suggestions not already listed as earlier searches.
    var newSuggestions: [String] {
        let earlier = Set(matchingHistory.map { $0.query.lowercased() })
        return suggestions.filter { !earlier.contains($0.lowercased()) }
    }

    private static let historyKey = "Search.history"
    private static let historyNewestFirstKey = "Search.historyNewestFirst"
    private static let sortKey = "Search.sort"
    private static let maxHistoryEntries = 20

    init() {
        let raw = UserDefaults.standard.string(forKey: Self.sortKey)
        sort = SearchSort(rawValue: raw ?? "") ?? .relevant
        #if DEBUG
        Self.selfCheck()
        #endif
        loadSearchHistory()
        if sort == .recent {
            preloadRecencyMap()
        }
    }

    // MARK: - Derived content

    /// Canonical display order: songs first, then videos, albums, artists, playlists, podcasts.
    static let displayOrder = ["Songs", SearchParser.videosTitle, "Albums", "Artists", "Playlists", "Podcasts"]

    var availableFilters: [String] {
        var filters = ["Library"]
        let titles = Set(results.map(\.title))
        filters.append(contentsOf: Self.displayOrder.filter { titles.contains($0) })
        return filters
    }

    /// Results ordered for display, with the active sort applied to
    /// Songs and Videos (and Albums for Date Released).
    var displaySections: [SearchSection] {
        let ordered = Self.displayOrder.compactMap { title in
            results.first { $0.title == title }
        } + results.filter { !Self.displayOrder.contains($0.title) }
        return ordered.map { section in
            SearchSection(title: section.title, items: sortedItems(section))
        }
    }

    var filteredResults: [SearchSection] {
        if isShowingLibrary {
            return librarySections
        }
        guard let filter = selectedSectionFilter else { return displaySections }
        return displaySections.filter { $0.title == filter }
    }

    private var librarySections: [SearchSection] {
        var sections: [SearchSection] = []
        if !localSongs.isEmpty {
            sections.append(SearchSection(title: "Songs", items: localSongs.toSongItems().map(YTItem.song)))
        }
        if !localAlbums.isEmpty {
            sections.append(SearchSection(title: "Albums", items: localAlbums.map { YTItem.album(AlbumItem(entity: $0)) }))
        }
        if !localArtists.isEmpty {
            sections.append(SearchSection(title: "Artists", items: localArtists.map { YTItem.artist(ArtistItem(entity: $0)) }))
        }
        if !localPlaylists.isEmpty {
            sections.append(SearchSection(title: "Playlists", items: localPlaylists.map { YTItem.playlist(PlaylistItem(entity: $0)) }))
        }
        return sections
    }

    // MARK: - Sorting

    private func sortedItems(_ section: SearchSection) -> [YTItem] {
        switch section.title {
        case "Songs", SearchParser.videosTitle:
            return sortSongs(section.items)
        case "Albums":
            // Only Date Released applies to albums (parsed release year).
            guard sort == .date else { return section.items }
            return stable(section.items) { year(of: $0) > year(of: $1) }
        default:
            return section.items
        }
    }

    private func sortSongs(_ items: [YTItem]) -> [YTItem] {
        switch sort {
        case .relevant:
            return items
        case .rating:
            // Search results expose view counts (not likes) — most-watched first.
            return stable(items) { rating(of: $0) > rating(of: $1) }
        case .date:
            return stable(items) { year(of: $0) > year(of: $1) }
        case .recent:
            return stable(items) { recency(of: $0) > recency(of: $1) }
        }
    }

    /// Stable sort: ties keep their original (relevance) order.
    private func stable(_ items: [YTItem], by areInIncreasingOrder: (YTItem, YTItem) -> Bool) -> [YTItem] {
        items.enumerated()
            .sorted { lhs, rhs in
                if areInIncreasingOrder(lhs.element, rhs.element) { return true }
                if areInIncreasingOrder(rhs.element, lhs.element) { return false }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    private func rating(of item: YTItem) -> Int64 {
        switch item {
        case .song(let s): return s.viewCount ?? -1
        default: return -1
        }
    }

    private func year(of item: YTItem) -> Int {
        switch item {
        case .song(let s): return s.year ?? -1
        case .album(let a): return a.year ?? -1
        default: return -1
        }
    }

    private func recency(of item: YTItem) -> Date {
        guard let id = item.videoId, let map = recencyMap else { return .distantPast }
        return map[id] ?? .distantPast
    }

    /// Refetches play recency. The previous map stays in use until the new
    /// one arrives, so plays since the last fetch show up without a flash.
    private func preloadRecencyMap() {
        guard !Self.recencyFetchInFlight else { return }
        Self.recencyFetchInFlight = true
        Task { [weak self] in
            defer { Self.recencyFetchInFlight = false }
            guard let entries = try? await DatabaseService.shared.fetchHistory(limit: 200) else {
                Log.search.error("Recency map failed: history fetch threw")
                return
            }
            var map: [String: Date] = [:]
            for entry in entries {
                let id = entry.event.songId
                let date = entry.event.timestamp
                if let existing = map[id] {
                    map[id] = max(existing, date)
                } else {
                    map[id] = date
                }
            }
            self?.recencyMap = map
        }
    }

    // MARK: - Submission

    /// Submits the given text (or the current field text).
    func submit(_ text: String? = nil) {
        if let text {
            fieldText = text
        }

        let query = fieldText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }

        // A pasted YouTube, YouTube Music, Shazam, Spotify or Apple Music link opens instead of being searched for.
        if let url = URL(string: query), MusicLink(link: url) != nil || MusicLink.isConvertible(url) {
            MusicLinkOpener.openShowingProblem(url: url)
            return
        }

        Log.search.debug("Submit query='\(query)' sort=\(sort.title)")

        // Enter .loading FIRST so clearing the field below is treated as part
        // of the submission rather than as new composition input.
        phase = .loading
        submittedQuery = query
        error = nil
        selectedSectionFilter = nil
        isShowingLibrary = false
        heroArtist = nil
        heroDetail = nil

        updateHistory(query: query)
        cancelTasks()
        if sort == .recent {
            preloadRecencyMap()
        }

        fetchTask = Task { [weak self] in
            await self?.fetchResults(for: query)
        }
    }

    private func fetchResults(for query: String) async {
        do {
            async let localResults = try? SearchService.shared.localSearch(query: query)
            let searchRaw = try await SearchService.shared.search(query: query)
            guard query == submittedQuery else { return }

            if let local = await localResults {
                localSongs = local.songs
                localArtists = local.artists
                localAlbums = local.albums
                localPlaylists = local.playlists
            }

            results = SearchParser.parseSearchResults(from: searchRaw)
            selectedSectionFilter = nil
            isShowingLibrary = false
            extractHero()
            let summary = results.map { "\($0.title):\($0.items.count)" }.joined(separator: ", ")
            Log.search.debug("Results for '\(query)': [\(summary)] hero=\(heroArtist?.name ?? "none")")
            let hasResults = !results.isEmpty || heroArtist != nil
            if hasResults { phase = .results }
            await addVideos(for: query)
            guard !hasResults, !Task.isCancelled, query == submittedQuery else { return }
            phase = results.isEmpty ? .noResults : .results
        } catch {
            guard query == submittedQuery else { return }
            if !error.isCancellation {
                Log.search.error("Submit failed: \(error)")
                self.error = error
                phase = .failed
            }
        }
    }

    /// The main results have only a few videos. YouTube's Videos filter finds more.
    private func addVideos(for query: String) async {
        do {
            let raw = try await SearchService.shared.search(query: query, params: MusicVideos.videoFilter)
            guard !Task.isCancelled, query == submittedQuery else { return }
            let videos = SearchParser.parseSearchResults(from: raw).flatMap(\.items).filter(\.isMusicVideo)
            let listed = results.first { $0.title == SearchParser.videosTitle }?.items ?? []
            setItems(listed + videos, of: SearchParser.videosTitle)
        } catch {
            if !error.isCancellation { Log.search.notice("Video search failed: \(error)") }
        }
    }

    /// Replaces a section's items, or adds the section. A repeated item is listed once.
    private func setItems(_ items: [YTItem], of title: String) {
        guard !items.isEmpty else { return }
        var seen = Set<String>()
        let items = items.filter { seen.insert($0.id).inserted }
        if let index = results.firstIndex(where: { $0.title == title }) {
            results[index].items = items
        } else {
            results.append(SearchSection(title: title, items: items))
        }
    }

    /// Artist-first layout: when the query names the first artist in the results,
    /// lift it into the hero card. Otherwise it is listed with the other artists.
    /// A top result card's songs move to the top of Songs; the API often repeats
    /// them there, so a song already in Songs is not added twice.
    private func extractHero() {
        heroArtist = nil
        heroDetail = nil
        guard let index = results.firstIndex(where: { section in
            if case .artist = section.items.first { return true }
            return false
        }) else { return }
        guard case .artist(let artist) = results[index].items.first else { return }
        let isArtistSearch = Self.isSearch(submittedQuery, forArtist: artist.name)
        if isArtistSearch {
            heroArtist = artist
            heroDetail = results[index].subtitle
        }
        let cardSongs = results[index].items.filter { item in
            if case .song = item { return true }
            return false
        }
        results[index].items.removeAll { item in
            if case .song = item { return true }
            return item.id == YTItem.artist(artist).id
        }
        if !isArtistSearch {
            setItems([.artist(artist)] + (results.first { $0.title == "Artists" }?.items ?? []), of: "Artists")
        }
        setItems(cardSongs + (results.first { $0.title == "Songs" }?.items ?? []), of: "Songs")
        results.removeAll { $0.items.isEmpty }
    }

    /// True when the query is the artist's name or a part of it, ignoring case,
    /// accents and punctuation: "weeknd" and "the weeknd", not "blinding lights".
    private static func isSearch(_ query: String, forArtist name: String) -> Bool {
        let query = comparable(query)
        return !query.isEmpty && comparable(name).contains(query)
    }

    private static func comparable(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }

    private static func selfCheck() {
        assert(isSearch("adele", forArtist: "Adele"))
        assert(isSearch("weeknd", forArtist: "The Weeknd"))
        assert(isSearch("ac dc", forArtist: "AC/DC"))
        assert(isSearch("beyonce", forArtist: "Beyoncé"))
        assert(!isSearch("blinding lights", forArtist: "The Weeknd"))
        assert(!isSearch("blinding lights the weeknd", forArtist: "The Weeknd"))
        assert(!isSearch("!!!", forArtist: "Adele"))
        let answer = #"{"contents":[{"searchSuggestionsSectionRenderer":{"contents":["#
            + #"{"searchSuggestionRenderer":{"navigationEndpoint":{"searchEndpoint":{"query":"cats"}}}},"#
            + #"{"historySuggestionRenderer":{"navigationEndpoint":{"searchEndpoint":{"query":"cat videos"}}}},"#
            + #"{"musicResponsiveListItemRenderer":{}}]}}]}"#
        assert(SearchService.parseSuggestions(Data(answer.utf8)) == ["cats", "cat videos"])
        assert(SearchService.parseSuggestions(Data("<html>".utf8)).isEmpty)
        ShazamLink.selfCheck()
        checkMovingVideos()
    }

    private static func checkMovingVideos() {
        func song(_ id: String, _ title: String, isVideo: Bool) -> YTItem {
            .song(SongItem(
                videoId: id, title: title, artists: [YTArtist(name: "Mira")], duration: 200, isExplicit: false, isVideo: isVideo
            ))
        }
        let track = song("song", "Night Drive", isVideo: false)
        let video = song("video", "Night Drive (Official Video)", isVideo: true)
        let live = song("live", "Night Drive (Live)", isVideo: true)
        func moved(top: YTItem) -> [[String]] {
            SearchParser.movingVideos(in: [
                SearchSection(title: SearchParser.topResultTitle, items: [top]),
                SearchSection(title: "Songs", items: [track, video, live])
            ]).map { section in section.items.map(\.id) }
        }
        assert(moved(top: video) == [["song"], ["video", "live"]])
        assert(moved(top: live) == [["live"], ["song"], ["live", "video"]])
    }

    // MARK: - Field changes

    /// Clears the field and any results, cancelling an in-flight fetch.
    /// Clearing `fieldText` alone is ignored while loading.
    func cancel() {
        fieldText = ""
        resetToIdle()
    }

    private func handleFieldTextChange() {
        // While fetching, the field is owned by the submission flow.
        // Otherwise any edit returns to recent searches — results only
        // ever come from an explicit submission (return key).
        if phase == .loading {
            return
        }
        resetToIdle()
        loadSuggestions()
    }

    private func loadSuggestions() {
        let query = typedQuery
        // Each suggestion request would send YouTube the words as they are typed.
        guard !query.isEmpty, !SettingsStore.shared.isIncognito else {
            suggestions = []
            return
        }
        let country = SettingsStore.shared.contentCountry
        suggestionTask = Task { [weak self] in
            // Waits for a pause in typing, because each change cancels this task.
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            do {
                let found = try await SearchService.shared.suggestions(query: query, country: country)
                guard !Task.isCancelled else { return }
                self?.suggestions = found
            } catch {
                if !error.isCancellation { Log.search.notice("Suggestions failed: \(error)") }
            }
        }
    }

    /// Clears any shown results and returns to the recent-searches state.
    private func resetToIdle() {
        cancelTasks()
        submittedQuery = ""
        results = []
        localSongs = []
        localArtists = []
        localAlbums = []
        localPlaylists = []
        selectedSectionFilter = nil
        isShowingLibrary = false
        heroArtist = nil
        heroDetail = nil
        error = nil
        phase = .idle
    }

    // MARK: - History

    func loadSearchHistory() {
        let defaults = ProfileStorage.defaults
        var queries = defaults.stringArray(forKey: Self.historyKey) ?? []

        if !defaults.bool(forKey: Self.historyNewestFirstKey) {
            queries.reverse()
            defaults.set(queries, forKey: Self.historyKey)
            defaults.set(true, forKey: Self.historyNewestFirstKey)
        }

        searchHistory = queries.map { SearchHistoryEntity(query: $0, timestamp: Date()) }
    }

    func clearSearchHistory() {
        searchHistory = []
        saveHistory()
    }

    func deleteSearchHistoryEntry(_ entry: SearchHistoryEntity) {
        searchHistory.removeAll { $0.query == entry.query }
        saveHistory()
    }

    private func updateHistory(query: String) {
        guard SettingsStore.shared.trackSearchHistory, !SettingsStore.shared.isIncognito else { return }

        var queries = searchHistory.map(\.query)
        if let index = queries.firstIndex(of: query) {
            queries.remove(at: index)
        }
        queries.insert(query, at: 0)

        if queries.count > Self.maxHistoryEntries {
            queries.removeLast()
        }

        ProfileStorage.defaults.set(queries, forKey: Self.historyKey)
        ProfileStorage.defaults.set(true, forKey: Self.historyNewestFirstKey)
        searchHistory = queries.map { SearchHistoryEntity(query: $0, timestamp: Date()) }
    }

    private func saveHistory() {
        ProfileStorage.defaults.set(searchHistory.map(\.query), forKey: Self.historyKey)
    }

    // MARK: - Private helpers

    private func cancelTasks() {
        fetchTask?.cancel()
        suggestionTask?.cancel()
    }
}
