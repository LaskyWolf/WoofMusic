//
//  SyncedSetting.swift
//  Trop
//

import Foundation

/// A setting that syncs. `docs/settings-sync.md` lists them all, with their keys.
@MainActor
struct SyncedSetting {
    let key: String
    let value: @MainActor (SettingsStore) -> SyncValue
    /// Changes the setting. Nil for a value of the wrong type, or one this app doesn't offer.
    let change: @MainActor (SyncValue) -> (@MainActor () -> Void)?

    static func values(of settings: SettingsStore = .shared) -> SyncValues {
        Dictionary(uniqueKeysWithValues: all.map { ($0.key, $0.value(settings)) })
    }

    static let defaults = values(of: .untouched)

    static func change(_ key: String, to value: SyncValue) -> (@MainActor () -> Void)? {
        all.first { $0.key == key }?.change(value)
    }

    private static let all: [SyncedSetting] = [
        number("lyricsOffsetSeconds", \.lyricsOffsetSeconds, in: -10...10),
        toggle("showIntervalIndicator", \.showIntervalIndicator),
        toggle("romanizeCurrentTrack", \.romanizeCurrentTrack),
        toggle("translateLyrics", \.translateLyrics),
        text("translateLanguage", \.translateLanguage, in: [""] + SettingsStore.translationLanguages),
        option("audioQuality", \.audioQuality),
        toggle("audioNormalization", \.audioNormalization),
        toggle("persistentPlayPause", \.persistentPlayPause),
        toggle("gaplessPlayback", \.gaplessPlayback),
        toggle("autoplaySimilar", \.autoplaySimilar),
        toggle("infiniteRadio", \.infiniteRadio),
        toggle("fadeOnSwitch", \.fadeOnSwitch),
        toggle("crossfadeEnabled", \.crossfadeEnabled),
        number("crossfadeSeconds", \.crossfadeSeconds, in: 1...12),
        toggle("autoMixEnabled", \.autoMixEnabled),
        number("transitionEffects", \.transitionEffects, in: 0...1),
        toggle("persistQueue", \.persistQueue),
        toggle("artworkSwipeNavigation", \.artworkSwipeNavigation),
        toggle("skipNonMusic", \.skipNonMusic),
        toggle("hideVideos", \.hideVideos),
        toggle("hideExplicit", \.hideExplicit),
        toggle("addSongsToTop", \.addSongsToTop),
        toggle("showQuickPicks", \.showQuickPicks),
        option("quickPicksSize", \.quickPicksSize),
        text("contentCountry", \.contentCountry, in: ContentSettingsView.countries),
        disabledLyricsProviders,
        option("downloadQuality", \.downloadQuality),
        toggle("wifiOnlyDownloads", \.wifiOnlyDownloads),
        toggle("autoDownloadOnLike", \.autoDownloadOnLike),
        toggle("autoDownloadNewEpisodes", \.autoDownloadNewEpisodes),
        toggle("trackSearchHistory", \.trackSearchHistory),
        toggle("trackPlayHistory", \.trackPlayHistory),
        timeBender,
        lyricsProviderOrder
    ]

    // MARK: - Kinds

    private static func toggle(_ name: String, _ path: ReferenceWritableKeyPath<SettingsStore, Bool>) -> SyncedSetting {
        SyncedSetting(key: "settings.\(name)", value: { .bool($0[keyPath: path]) }, change: { value in
            guard case .bool(let isOn) = value else { return nil }
            return { SettingsStore.shared[keyPath: path] = isOn }
        })
    }

    private static func option<Option: RawRepresentable>(
        _ name: String, _ path: ReferenceWritableKeyPath<SettingsStore, Option>
    ) -> SyncedSetting where Option.RawValue == String {
        SyncedSetting(key: "settings.\(name)", value: { .text($0[keyPath: path].rawValue) }, change: { value in
            guard case .text(let text) = value, let option = Option(rawValue: text) else { return nil }
            return { SettingsStore.shared[keyPath: path] = option }
        })
    }

    private static func text(
        _ name: String, _ path: ReferenceWritableKeyPath<SettingsStore, String>, in offered: [String]
    ) -> SyncedSetting {
        SyncedSetting(key: "settings.\(name)", value: { .text($0[keyPath: path]) }, change: { value in
            guard case .text(let text) = value, offered.contains(text) else { return nil }
            return { SettingsStore.shared[keyPath: path] = text }
        })
    }

    private static func number(
        _ name: String, _ path: ReferenceWritableKeyPath<SettingsStore, Double>, in range: ClosedRange<Double>
    ) -> SyncedSetting {
        SyncedSetting(key: "settings.\(name)", value: { .number($0[keyPath: path]) }, change: { value in
            guard case .number(let number) = value, range.contains(number) else { return nil }
            return { SettingsStore.shared[keyPath: path] = number }
        })
    }

    /// It only ever turns on.
    private static let timeBender = SyncedSetting(
        key: "settings.timeBender",
        value: { .bool($0.timeBender) },
        change: { value in
            guard value == .bool(true) else { return nil }
            return { SettingsStore.shared.timeBender = true }
        }
    )

    private static let disabledLyricsProviders = SyncedSetting(
        key: "settings.disabledLyricsProviders",
        value: { settings in .list(settings.disabledLyricsProviders.sorted().filter(isSynced).map { .text($0) }) },
        change: { value in
            guard let ids = lyricsProviders(in: value) else { return nil }
            return {
                let kept = SettingsStore.shared.disabledLyricsProviders.filter { !isSynced($0) }
                SettingsStore.shared.disabledLyricsProviders = kept.union(ids)
            }
        }
    )

    private static let lyricsProviderOrder = SyncedSetting(
        key: "lyricsProviderOrder",
        value: { settings in
            let order = settings === SettingsStore.shared ? LyricsSettings.shared.providerOrder : LyricsProviderRegistry.defaultOrder
            return .list(order.filter(isSynced).map { .text($0) })
        },
        change: { value in
            // Opening the app adds missing providers. With one missing, that would count as a change made here.
            guard let ids = lyricsProviders(in: value), ids.count == LyricsProviderRegistry.defaultOrder.filter(isSynced).count else { return nil }
            return { LyricsSettings.shared.saveProviderOrder(merged(ids, into: LyricsSettings.shared.providerOrder)) }
        }
    )

    /// The desktop app has no YouTube Music lyrics and rejects a list with an id it doesn't know.
    private static func isSynced(_ provider: String) -> Bool { provider != YouTubeMusicLyricsProvider.providerId }

    /// `synced` as the new order, with the providers that don't sync kept at their place in `current`.
    static func merged(_ synced: [String], into current: [String]) -> [String] {
        var order = synced
        for (index, id) in current.enumerated() where !isSynced(id) {
            order.insert(id, at: min(index, order.count))
        }
        return order
    }

    /// Nil if an id is unknown or there twice.
    private static func lyricsProviders(in value: SyncValue) -> [String]? {
        guard case .list(let list) = value else { return nil }
        var ids: [String] = []
        for item in list {
            guard case .text(let id) = item, LyricsProviderRegistry.defaultOrder.contains(id), isSynced(id),
                  !ids.contains(id) else { return nil }
            ids.append(id)
        }
        return ids
    }
}
