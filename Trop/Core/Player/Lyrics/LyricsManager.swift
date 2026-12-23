//
//  LyricsManager.swift
//  Trop
//
//  Created by 686udjie on 16/07/2026.
//

import Foundation

@Observable
@MainActor
final class LyricsSettings {
    static let shared = LyricsSettings()

    private let orderKey = "lyricsProviderOrder"

    /// Ordered provider ids. Defaults to a sensible fallback chain.
    var providerOrder: [String] = LyricsProviderRegistry.defaultOrder

    private init() {
        if let data = UserDefaults.standard.data(forKey: orderKey),
           let decoded = try? JSONDecoder().decode([String].self, from: data),
           !decoded.isEmpty {
            providerOrder = decoded + LyricsProviderRegistry.defaultOrder.filter { !decoded.contains($0) }
        }
    }

    func saveProviderOrder(_ order: [String]) {
        providerOrder = order
        let data = (try? JSONEncoder().encode(order)) ?? Data()
        UserDefaults.standard.set(data, forKey: orderKey)
    }
}

/// Registry of all available providers.
enum LyricsProviderRegistry {
    static let all: [LyricsProvider] = [
        LRCLIBProvider(),
        MusixmatchProvider(),
        YouTubeMusicLyricsProvider(),
        NeteaseProvider(),
        KugouProvider(),
        GeniusProvider()
    ]

    static let defaultOrder: [String] = [
        "musixmatch",
        "youtubemusic",
        "lrclib",
        "netease",
        "kugou",
        "genius"
    ]

    static func provider(for id: String) -> LyricsProvider? {
        all.first { $0.id == id }
    }
}

actor LyricsManager {
    static let shared = LyricsManager()

    private init() {}

    struct LyricSearchResult: Identifiable {
        let id = UUID()
        let lines: [LyricLine]
        let providerName: String
        let sortOrder: Int

        var previewText: String {
            lines.prefix(2).map(\.text).joined(separator: "\n")
        }

        var isSynced: Bool {
            lines.contains { $0.startTime != nil }
        }
    }

    func fetchLyrics(query: LyricsQuery) async throws -> [LyricLine] {
        let (lines, _) = try await fetchLyricsReturningProvider(query: query)
        return lines
    }

    /// Queries every enabled provider concurrently and returns all matches.
    func searchAll(query: LyricsQuery) async -> [LyricSearchResult] {
        let order = await LyricsSettings.shared.providerOrder
        let disabled = SettingsStore.shared.disabledLyricsProviders
        let providers = order
            .compactMap { LyricsProviderRegistry.provider(for: $0) }
            .filter { !disabled.contains($0.id) }
            .enumerated().map { ($1, $0) }

        return await withTaskGroup(of: (Int, LyricSearchResult)?.self) { group in
            for (provider, index) in providers {
                group.addTask {
                    guard let fetched = try? await provider.fetch(query: query) else { return nil }
                    let lines = LyricsParsing.droppingPlaceholder(LyricsParsing.droppingCredits(fetched))
                    guard !lines.isEmpty else { return nil }
                    return (index, LyricSearchResult(lines: lines, providerName: provider.name, sortOrder: index))
                }
            }
            var results: [(Int, LyricSearchResult)] = []
            for await item in group {
                if let item { results.append(item) }
            }
            return results.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    struct ProviderHit: Sendable {
        let order: Int
        let lines: [LyricLine]
        let providerName: String

        /// Lower wins. Line-timed lyrics beat plain text from any provider:
        /// the player's lyric line and the synced view need timestamps.
        var rank: Int { lines.contains { $0.startTime != nil } ? order : order + Self.plainTextPenalty }
        static let plainTextPenalty = 1_000
    }

    /// Throws `.notFound` only when a provider answered without lyrics; when
    /// none could be reached, the network error.
    func fetchLyricsReturningProvider(query: LyricsQuery) async throws -> ([LyricLine], providerName: String?) {
        guard let best = try await race(query: query, excluding: nil, wordTimedOnly: false) else {
            throw LyricsError.notFound
        }
        return (best.lines, best.providerName)
    }

    /// The highest-priority result with word timing, for karaoke when the
    /// chosen lyrics are line-only. `excluding` is the provider that gave them.
    func fetchWordTimed(query: LyricsQuery, excluding providerName: String?) async -> ([LyricLine], providerName: String)? {
        guard let best = try? await race(query: query, excluding: providerName, wordTimedOnly: true) else { return nil }
        return (best.lines, best.providerName)
    }

    /// Asks the enabled providers concurrently and returns the highest-priority
    /// hit; with `wordTimedOnly`, results without word timing do not count.
    /// Throws a network error when no provider answered at all.
    private func race(query: LyricsQuery, excluding: String?, wordTimedOnly: Bool) async throws -> ProviderHit? {
        let candidates = await enabledProviders(excluding: excluding)
        guard !candidates.isEmpty else { return nil }
        let (winner, networkError) = await firstHit(of: candidates, query: query, wordTimedOnly: wordTimedOnly)
        if winner == nil, let networkError { throw networkError }
        return winner
    }

    /// Enabled providers in the user's order, each with its position.
    private func enabledProviders(excluding: String?) async -> [(index: Int, provider: LyricsProvider)] {
        let order = await LyricsSettings.shared.providerOrder
        let disabled = SettingsStore.shared.disabledLyricsProviders
        return order.enumerated().compactMap { index, id in
            guard !disabled.contains(id), let provider = LyricsProviderRegistry.provider(for: id),
                  provider.name != excluding else { return nil }
            return (index, provider)
        }
    }

    /// The highest-priority hit, and the last network error when no provider
    /// answered at all. Returns as soon as no higher-priority provider is
    /// still pending, instead of waiting for every provider (each up to 10 s).
    private func firstHit(
        of candidates: [(index: Int, provider: LyricsProvider)], query: LyricsQuery, wordTimedOnly: Bool
    ) async -> (ProviderHit?, (any Error)?) {
        await withTaskGroup(
            of: (Int, ProviderHit?, (any Error)?).self,
            returning: (ProviderHit?, (any Error)?).self
        ) { group in
            for (index, provider) in candidates {
                group.addTask { await Self.ask(provider, order: index, query: query, wordTimedOnly: wordTimedOnly) }
            }
            var pending = Set(candidates.map(\.index))
            var winner: ProviderHit?
            var anyAnswered = false
            var lastError: (any Error)?
            while let item = await group.next() {
                let (index, hit, error) = item
                pending.remove(index)
                if let error { lastError = error } else { anyAnswered = true }
                winner = Self.better(hit, than: winner)
                if Self.isSettled(winner, pending: pending) {
                    group.cancelAll()
                    break
                }
            }
            return (winner, anyAnswered ? nil : lastError)
        }
    }

    /// `hit` when it outranks `winner`, otherwise `winner`.
    static func better(_ hit: ProviderHit?, than winner: ProviderHit?) -> ProviderHit? {
        guard let hit, hit.rank < (winner?.rank ?? .max) else { return winner }
        return hit
    }

    /// Whether no pending provider can still beat `winner`: a pending
    /// provider's best possible rank is its order.
    static func isSettled(_ winner: ProviderHit?, pending: Set<Int>) -> Bool {
        guard let winner else { return false }
        return !pending.contains { $0 < winner.rank }
    }

    /// One provider's answer: its order, its hit, and its error when it could not
    /// be reached (a `LyricsError` is an answer: no match).
    private static func ask(
        _ provider: LyricsProvider, order index: Int, query: LyricsQuery, wordTimedOnly: Bool
    ) async -> (Int, ProviderHit?, (any Error)?) {
        do {
            let fetched = try await withTimeout(seconds: 10) { try await provider.fetch(query: query) }
            let lines = LyricsParsing.droppingPlaceholder(LyricsParsing.droppingCredits(fetched))
            guard !lines.isEmpty, !wordTimedOnly || lines.contains(where: { $0.words != nil }) else { return (index, nil, nil) }
            return (index, ProviderHit(order: index, lines: lines, providerName: provider.name), nil)
        } catch is LyricsError {
            return (index, nil, nil)
        } catch {
            return (index, nil, error)
        }
    }

    private static func withTimeout<T: Sendable>(seconds: Double, work: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(for: .seconds(seconds))
                // A network failure, not an answer: see `race`.
                throw URLError(.timedOut)
            }
            guard let first = try await group.next() else {
                group.cancelAll()
                throw LyricsError.notFound
            }
            group.cancelAll()
            return first
        }
    }
}
