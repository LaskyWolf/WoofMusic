//
//  HomeViewModel.swift
//  Trop
//
//  Created by 686udjie on 01/07/2026.
//

import Foundation
import SwiftUI

@MainActor
@Observable
final class HomeViewModel {
    var homePage: HomePage?
    var homeSections: [HomeSection] = []
    var isLoading = true
    var isRefreshing = false
    var selectedChip: HomePage.Chip?
    /// True while a mood chip's filtered feed is loading.
    private(set) var isChipLoading = false
    var error: Error?

    var isLoggedIn = false

    var hideExplicit = false {
        didSet { mergeSections() }
    }

    private var isHomeDataLoaded = false
    private(set) var isLoadingMore = false
    private var loadGeneration = 0
    private var previousHomePage: HomePage?
    private let cookieStore = CookieStore()
    private let personalization = PersonalizationService.shared

    private var cachedLocalSections: [HomeSection] = []
    private var cachedPhase2Sections: [HomeSection] = []

    private let cleanup = HomeViewModelCleanup()

    deinit {
        if let observer = cleanup.notificationObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        cleanup.chipTask?.cancel()
    }

    init() {
        hideExplicit = SettingsStore.shared.hideExplicit
        if let existing = cleanup.notificationObserver {
            NotificationCenter.default.removeObserver(existing)
        }
        cleanup.notificationObserver = NotificationCenter.default.addObserver(
            forName: .personalizationDataUpdated,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshLocalSections()
        }
    }

    private nonisolated func refreshLocalSections() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let settings = SettingsStore.shared
            async let qp: HomeSection = settings.showQuickPicks
                ? await personalization.buildQuickPicks(limit: settings.quickPicksSize.count)
                : .quickPicks(items: [])
            async let kl: HomeSection = await personalization.buildKeepListening()
            async let ff: HomeSection = await personalization.buildForgottenFavorites()
            let (qpResult, klResult, ffResult) = await (qp, kl, ff)
            let local = [qpResult, klResult, ffResult].filter { !$0.items.isEmpty }
            self.cachedLocalSections = local
            self.mergeSections()
            await self.personalization.drainEnrichments()
            // Enrichment filled in titles: rebuild the two sections that show them.
            let refreshed = await (
                self.personalization.buildForgottenFavorites(),
                self.personalization.buildKeepListening()
            )
            let merged = local.filter { !$0.showsEnrichedSongs } + [refreshed.0, refreshed.1].filter { !$0.items.isEmpty }
            self.cachedLocalSections = merged
            self.mergeSections()
        }
    }

    /// Keep Listening reads the library, which a sync can fill after Home loaded.
    func refreshKeepListeningIfMissing() async {
        let isShown = cachedLocalSections.contains { if case .keepListening = $0 { true } else { false } }
        guard !isShown else { return }
        let section = await personalization.buildKeepListening()
        guard !section.items.isEmpty else { return }
        cachedLocalSections.append(section)
        mergeSections()
    }

    /// Re-reads what affects the feed: the explicit filter, quick picks and blocked songs.
    func syncSettings() {
        let settings = SettingsStore.shared
        hideExplicit = settings.hideExplicit
    }

    func loadHomeData() {
        guard !isHomeDataLoaded else { return }
        isHomeDataLoaded = true
        Task { await load() }
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        // The old sections stay on screen until `load` replaces them.
        await load()
        isRefreshing = false
    }

    func restoreSession() async {
        let loggedIn = await cookieStore.isLoggedIn()
        guard loggedIn else { return }
        isLoggedIn = true
        await InnerTubeClient.tropShared.loadState(from: cookieStore)
    }

    func handleLogin(sapisid: String?) {
        isLoggedIn = sapisid != nil
        Task {
            // LoginViewModel already saved the session (with dataSyncId).
            await InnerTubeClient.tropShared.loadState(from: cookieStore)
            if isLoggedIn { await loadPhase2Sections() }
        }
    }

    /// Clears account-only sections after a sign-out from Settings.
    func handleLogout() {
        isLoggedIn = false
        // Answers to requests sent before the sign-out are dropped.
        loadGeneration += 1
        isLoading = false
        cachedPhase2Sections = []
        mergeSections()
    }

    // MARK: - Home Data Loading

    private func load() async {
        loadGeneration += 1
        let generation = loadGeneration
        // Pull-to-refresh keeps the feed on screen; the skeleton is for the first load.
        if homeSections.isEmpty { isLoading = true }
        error = nil

        async let localTask: Void = storeLocalSections()
        _ = await localTask
        guard generation == loadGeneration else { return }

        await showSavedHome(generation: generation)
        guard generation == loadGeneration else { return }

        async let phase2Work: Void = loadPhase2Sections()

        await fetchHomePage(generation: generation)
        guard generation == loadGeneration else {
            await phase2Work
            return
        }
        // YouTube's first page decides Quick Picks and the chips, so nothing above
        // the fold changes after this. Later sections fade in as they arrive.
        mergeSections()
        isLoading = false

        await ensureQuickPicksAvailable(generation: generation)
        await phase2Work
    }

    private func showSavedHome(generation: Int) async {
        guard homePage == nil else { return }
        let file = SavedHome.file
        let saved = await Task.detached(priority: .userInitiated) { SavedHome.page(from: file) }.value
        guard generation == loadGeneration, homePage == nil, var saved else { return }
        // The token may have expired. The next pages wait for the new answer.
        saved.continuation = nil
        homePage = saved
        mergeSections()
        isLoading = false
    }

    private func ensureQuickPicksAvailable(generation: Int) async {
        guard SettingsStore.shared.showQuickPicks else { return }
        var attempts = 0
        while attempts < 3,
              generation == loadGeneration,
              !hasQuickPicksServerSection(),
              !isLoadingMore,
              let continuation = homePage?.continuation {
            attempts += 1
            isLoadingMore = true
            do {
                let json = try await InnerTubeClient.tropShared.browse(continuation: continuation)
                guard generation == loadGeneration,
                      let (newSections, next) = HomePageParser.parseContinuationSections(from: json) else {
                    isLoadingMore = false
                    break
                }
                homePage?.sections.append(contentsOf: newSections)
                homePage?.continuation = next
                mergeSections()
                isLoadingMore = false
            } catch {
                isLoadingMore = false
                break
            }
        }
    }

    private func hasQuickPicksServerSection() -> Bool {
        homePage?.sections.contains { section in
            if case .quickPicks = HomeSections.fromServer(section, index: 0, showQuickPicks: true) { return true }
            return false
        } ?? false
    }

    private func fetchHomePage(generation: Int) async {
        // Read now: the profile can change while the request runs.
        let file = SavedHome.file
        let profile = AccountState.shared.currentProfileId
        do {
            let json = try await InnerTubeClient.tropShared.browse(browseId: "FEmusic_home")
            guard let page = HomePageParser.parseHomePage(from: json) else {
                if generation == loadGeneration {
                    error = InnerTubeError.decodingFailed
                }
                return
            }
            if profile == AccountState.shared.currentProfileId {
                Task.detached(priority: .utility) { SavedHome.write(json, to: file) }
            }
            guard generation == loadGeneration else { return }
            // A mood chip's feed stays on screen. This page comes back when it closes.
            if selectedChip == nil {
                homePage = page
            } else {
                previousHomePage = page
            }
        } catch {
            // A cancelled refresh, or a failed one with a feed on screen, keeps the feed.
            if generation == loadGeneration, homePage == nil, !error.isCancellation {
                self.error = error
            }
        }
    }

    private func storeLocalSections() async {
        let settings = SettingsStore.shared
        async let qp: HomeSection = settings.showQuickPicks
            ? personalization.buildQuickPicks(limit: settings.quickPicksSize.count)
            : .quickPicks(items: [])
        async let kl: HomeSection = personalization.buildKeepListening()
        async let ff: HomeSection = personalization.buildForgottenFavorites()

        let (qpResult, klResult, ffResult) = await (qp, kl, ff)

        var local: [HomeSection] = []
        if !qpResult.items.isEmpty { local.append(qpResult) }
        if !klResult.items.isEmpty { local.append(klResult) }
        if !ffResult.items.isEmpty { local.append(ffResult) }
        cachedLocalSections = local
    }

    private func loadPhase2Sections() async {
        guard isLoggedIn else { return }
        let generation = loadGeneration

        // "Your Playlists" is not built: it repeats the Library tab.
        async let dd: HomeSection = personalization.buildDailyDiscover()
        async let artistSections = personalization.buildArtistSections()

        let (ddResult, artistResult) = await (dd, artistSections)
        guard generation == loadGeneration, isLoggedIn else { return }
        var phase2: [HomeSection] = []
        if !ddResult.items.isEmpty { phase2.append(ddResult) }
        if !artistResult.community.items.isEmpty { phase2.append(artistResult.community) }
        phase2.append(contentsOf: artistResult.similar)
        cachedPhase2Sections = phase2

        mergeSections()
    }

    /// Back to the feed shown before a chip was picked.
    private func restoreUnfilteredFeed() {
        homePage = previousHomePage
        previousHomePage = nil
        selectedChip = nil
        mergeSections()
    }

    func toggleChip(_ chip: HomePage.Chip?) {
        cleanup.chipTask?.cancel()
        if chip == nil || chip?.title == selectedChip?.title {
            isChipLoading = false
            restoreUnfilteredFeed()
            return
        }

        if selectedChip == nil {
            previousHomePage = homePage
        }

        selectedChip = chip
        isChipLoading = true
        let generation = loadGeneration
        cleanup.chipTask = Task { await loadChipFeed(params: chip?.params, generation: generation) }
    }

    /// Fetches the chip's filtered feed; a newer load or a cancel drops the result,
    /// and a failure goes back to the unfiltered feed.
    private func loadChipFeed(params: String?, generation: Int) async {
        defer { if !Task.isCancelled { isChipLoading = false } }
        do {
            let json = try await InnerTubeClient.tropShared.browse(
                browseId: "FEmusic_home",
                params: params
            )
            guard !Task.isCancelled, generation == loadGeneration else { return }
            if let page = HomePageParser.parseHomePage(from: json) {
                homePage?.sections = page.sections
                // The filtered feed carries its own continuation; reusing
                // the unfiltered one would page wrong sections in below.
                homePage?.continuation = page.continuation
                mergeSections()
            }
        } catch {
            guard !Task.isCancelled, generation == loadGeneration else { return }
            restoreUnfilteredFeed()
        }
    }

    func loadMoreIfNeeded(currentIndex: Int, total: Int) {
        guard total - currentIndex <= 3,
              let continuation = homePage?.continuation,
              !isLoadingMore else { return }
        isLoadingMore = true
        let generation = loadGeneration
        Task {
            defer { isLoadingMore = false }
            do {
                let json = try await InnerTubeClient.tropShared.browse(continuation: continuation)
                guard generation == loadGeneration else { return }
                if let (newSections, newContinuation) = HomePageParser.parseContinuationSections(from: json) {
                    homePage?.sections.append(contentsOf: newSections)
                    homePage?.continuation = newContinuation
                    mergeSections()
                }
            } catch {
                if error.isCancellation { return }
                if error is URLError {
                    Log.homeViewModel.notice("Continuation error: \(error)")
                } else {
                    Log.homeViewModel.error("Continuation error: \(error)")
                }
            }
        }
    }

    // MARK: - Section Management

    private func mergeSections() {
        let serverSections = homePage?.sections.enumerated().map {
            HomeSections.fromServer($1, index: $0, showQuickPicks: SettingsStore.shared.showQuickPicks)
        } ?? []
        // A mood chip shows only YouTube's filtered feed; mixing the local
        // sections back in pushed the filtered results below the fold.
        let all = selectedChip != nil
            ? serverSections
            : cachedLocalSections + serverSections + cachedPhase2Sections
        let allowed = all.map { section in section.with(items: section.items.filter { !BlockList.shared.blocks($0) }) }
        let merged = HomeSections.ordered(allowed, hideExplicit: hideExplicit, showQuickPicks: SettingsStore.shared.showQuickPicks)
        homeSections = merged
    }

}

/// The last Home page, shown at launch while the new one loads. Each profile has its own.
enum SavedHome {
    static var file: URL { URL.cachesDirectory.appending(path: "home-\(ProfileStorage.active).json") }

    static func clear() {
        try? FileManager.default.removeItem(at: file)
    }

    static func write(_ json: [String: Any], to file: URL) {
        guard JSONSerialization.isValidJSONObject(json) else { return }
        try? JSONSerialization.data(withJSONObject: json).write(to: file, options: .atomic)
    }

    static func page(from file: URL) -> HomePage? {
        guard let data = try? Data(contentsOf: file),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return HomePageParser.parseHomePage(from: json)
    }
}

private final class HomeViewModelCleanup: @unchecked Sendable {
    var chipTask: Task<Void, Never>?
    var notificationObserver: NSObjectProtocol?
}
