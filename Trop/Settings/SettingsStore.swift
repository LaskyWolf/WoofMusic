//
//  SettingsStore.swift
//  Trop
//
//  Created by 686udjie on 20/08/2026.
//

import SwiftUI

protocol SettingsOption: CaseIterable, Hashable, Identifiable, RawRepresentable where RawValue == String {
    var displayName: String { get }
}

extension SettingsOption {
    var id: String { rawValue }
}

enum ThemeMode: String, CaseIterable, Identifiable, SettingsOption {
    case system
    case light
    case dark

    var displayName: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

enum PlayerBackgroundStyle: String, CaseIterable, Identifiable, SettingsOption {
    case dynamic
    case solid

    var displayName: String {
        switch self {
        case .dynamic: return "Album Art"
        case .solid: return "Solid"
        }
    }
}

/// How the full player shows the cover: full-bleed behind the controls, or
/// as a rounded card on one flat colour taken from it.
enum PlayerStyle: String, CaseIterable, Identifiable, SettingsOption {
    case immersive
    case card

    var displayName: String {
        switch self {
        case .immersive: return "Immersive"
        case .card: return "Card"
        }
    }
}

enum LyricsAlignment: String, CaseIterable, Identifiable, SettingsOption {
    case left
    case center
    case right

    var displayName: String {
        switch self {
        case .left: return "Left"
        case .center: return "Center"
        case .right: return "Right"
        }
    }

    var iconName: String {
        switch self {
        case .left: return "text.alignleft"
        case .center: return "text.aligncenter"
        case .right: return "text.alignright"
        }
    }

    var textAlignment: Alignment {
        switch self {
        case .left: return .leading
        case .center: return .center
        case .right: return .trailing
        }
    }

    var multilineTextAlignment: TextAlignment {
        switch self {
        case .left: return .leading
        case .center: return .center
        case .right: return .trailing
        }
    }
}

/// How Library shows playlists, albums, artists and podcasts.
enum LibraryLayout: String, CaseIterable, Identifiable, SettingsOption {
    case grid
    case list

    var displayName: String {
        switch self {
        case .grid: return "Grid"
        case .list: return "List"
        }
    }
}

extension AudioQuality: SettingsOption {
    public var displayName: String {
        switch self {
        case .auto: return "Auto"
        case .high: return "High"
        case .medium: return "Medium"
        case .low: return "Low"
        }
    }
}

extension DownloadQuality: SettingsOption {
    public var displayName: String {
        switch self {
        case .auto: return "Auto"
        case .high: return "High (128–192 kbps)"
        case .standard: return "Standard (64–96 kbps)"
        }
    }
}

struct AccentPreset: Identifiable, Hashable {
    let name: String
    let color: Color

    var id: String { name }

    /// The pre-baked alternate app icon matching this accent, or nil when
    /// the accent equals the default (the primary icon is already Default Blue).
    /// Icons live in "App Icons/" and are named after the accent color.
    var alternateIconName: String? {
        guard name != "Default Blue" else { return nil }
        return name
    }

    /// Ordered by hue, so the grid reads like a color wheel.
    static let all: [AccentPreset] = [
        AccentPreset(name: "Default Blue", color: Color(red: 0, green: 0.48, blue: 1)),
        AccentPreset(name: "Sky", color: Color(red: 0.08, green: 0.62, blue: 0.94)),
        AccentPreset(name: "Cyan", color: Color(red: 0.15, green: 0.70, blue: 0.90)),
        AccentPreset(name: "Turquoise", color: Color(red: 0.03, green: 0.57, blue: 0.70)),
        AccentPreset(name: "Cobalt", color: Color(red: 0.12, green: 0.34, blue: 0.88)),
        AccentPreset(name: "Navy", color: Color(red: 0.14, green: 0.25, blue: 0.62)),
        AccentPreset(name: "Indigo", color: Color(red: 0.33, green: 0.40, blue: 0.95)),
        AccentPreset(name: "Lavender", color: Color(red: 0.55, green: 0.47, blue: 0.94)),
        AccentPreset(name: "Violet", color: Color(red: 0.48, green: 0.22, blue: 0.92)),
        AccentPreset(name: "Purple", color: Color(red: 0.60, green: 0.35, blue: 0.90)),
        AccentPreset(name: "Magenta", color: Color(red: 0.78, green: 0.18, blue: 0.85)),
        AccentPreset(name: "Sakura", color: Color(red: 0.93, green: 0.29, blue: 0.60)),
        AccentPreset(name: "Pink", color: Color(red: 0.94, green: 0.35, blue: 0.66)),
        AccentPreset(name: "Rose", color: Color(red: 0.98, green: 0.18, blue: 0.28)),
        AccentPreset(name: "Red", color: Color(red: 0.91, green: 0.22, blue: 0.22)),
        AccentPreset(name: "Crimson", color: Color(red: 0.73, green: 0.11, blue: 0.11)),
        AccentPreset(name: "Coral", color: Color(red: 0.96, green: 0.36, blue: 0.30)),
        AccentPreset(name: "Orange", color: Color(red: 0.95, green: 0.45, blue: 0.13)),
        AccentPreset(name: "Peach", color: Color(red: 0.98, green: 0.56, blue: 0.22)),
        AccentPreset(name: "Amber", color: Color(red: 0.98, green: 0.70, blue: 0.15)),
        AccentPreset(name: "Gold", color: Color(red: 0.85, green: 0.61, blue: 0.04)),
        AccentPreset(name: "Lime", color: Color(red: 0.55, green: 0.75, blue: 0.20)),
        AccentPreset(name: "Green", color: Color(red: 0.18, green: 0.72, blue: 0.32)),
        AccentPreset(name: "Emerald", color: Color(red: 0.03, green: 0.63, blue: 0.43)),
        AccentPreset(name: "Mint", color: Color(red: 0.11, green: 0.73, blue: 0.66)),
        AccentPreset(name: "Teal", color: Color(red: 0.12, green: 0.65, blue: 0.60)),
        AccentPreset(name: "Brown", color: Color(red: 0.62, green: 0.43, blue: 0.30)),
        AccentPreset(name: "Slate", color: Color(red: 0.38, green: 0.45, blue: 0.55))
    ]
}

@Observable
final class SettingsStore {
    static let shared = SettingsStore(saved: defaults)
    /// The default settings. Only for reading: changing them would change the saved ones.
    static let untouched = SettingsStore(saved: nil)

    // MARK: - Appearance

    var themeMode: ThemeMode {
        didSet { Self.defaults.set(themeMode.rawValue, forKey: Keys.themeMode) }
    }

    var accentColor: Color = AccentPreset.all[0].color

    var accentName: String {
        didSet {
            Self.defaults.set(accentName, forKey: Keys.accentName)
            accentColor = Self.accentColor(named: accentName)
        }
    }

    var playerBackgroundStyle: PlayerBackgroundStyle {
        didSet { Self.defaults.set(playerBackgroundStyle.rawValue, forKey: Keys.playerBackgroundStyle) }
    }

    var playerStyle: PlayerStyle {
        didSet { Self.defaults.set(playerStyle.rawValue, forKey: Keys.playerStyle) }
    }

    var preferredColorScheme: ColorScheme? {
        switch themeMode {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var defaultTab: Int {
        didSet { Self.defaults.set(defaultTab, forKey: Keys.defaultTab) }
    }

    var libraryLayout: LibraryLayout {
        didSet { Self.defaults.set(libraryLayout.rawValue, forKey: Keys.libraryLayout) }
    }

    // MARK: - Lyrics appearance

    var lyricsAlignment: LyricsAlignment {
        didSet { Self.defaults.set(lyricsAlignment.rawValue, forKey: Keys.lyricsAlignment) }
    }

    /// Shifts lyric timing by this many seconds (positive = later, negative = earlier).
    var lyricsOffsetSeconds: Double {
        didSet { Self.defaults.set(lyricsOffsetSeconds, forKey: Keys.lyricsOffsetSeconds) }
    }

    /// Shows a progress ring during long instrumental gaps in synced lyrics.
    var showIntervalIndicator: Bool {
        didSet { Self.defaults.set(showIntervalIndicator, forKey: Keys.showIntervalIndicator) }
    }

    /// Displays romanized lyrics for Japanese/Korean/Cyrillic lines when available.
    var romanizeCurrentTrack: Bool {
        didSet { Self.defaults.set(romanizeCurrentTrack, forKey: Keys.romanizeCurrentTrack) }
    }

    /// Shows each lyric line translated, in the place of the romanized line.
    var translateLyrics: Bool {
        didSet { Self.defaults.set(translateLyrics, forKey: Keys.translateLyrics) }
    }

    /// Language identifier lyrics are translated into; empty means the device language.
    var translateLanguage: String {
        didSet { Self.defaults.set(translateLanguage, forKey: Keys.translateLanguage) }
    }

    /// The language lyrics are translated into.
    var translationTarget: Locale.Language {
        translateLanguage.isEmpty ? Locale.current.language : Locale.Language(identifier: translateLanguage)
    }

    /// Languages Apple's on-device translation offers.
    static let translationLanguages = [
        "ar", "zh-Hans", "zh-Hant", "nl", "en", "fr", "de", "hi", "id", "it",
        "ja", "ko", "pl", "pt-BR", "ru", "es", "th", "tr", "uk", "vi"
    ]

    // MARK: - Playback

    var equalizerEnabled: Bool {
        didSet { Self.defaults.set(equalizerEnabled, forKey: Keys.equalizerEnabled) }
    }

    /// The id of the selected preset, or "custom" when the user edited bands manually.
    var equalizerPresetID: String {
        didSet { Self.defaults.set(equalizerPresetID, forKey: Keys.equalizerPresetID) }
    }

    /// Current band gains in dB, one per `equalizerFrequencies`.
    var equalizerGains: [Double] {
        didSet { Self.defaults.set(equalizerGains, forKey: Keys.equalizerGains) }
    }

    var audioQuality: AudioQuality {
        didSet { Self.defaults.set(audioQuality.rawValue, forKey: Keys.audioQuality) }
    }

    var audioNormalization: Bool {
        didSet { Self.defaults.set(audioNormalization, forKey: Keys.audioNormalization) }
    }

    /// Mirrors the tab bar: Search on the left, the other tabs in reverse order.
    var leftHandedTabBar: Bool {
        didSet { Self.defaults.set(leftHandedTabBar, forKey: Keys.leftHandedTabBar) }
    }
    /// A paused player stays paused when a new song is picked; off starts the new song.
    var persistentPlayPause: Bool {
        didSet { Self.defaults.set(persistentPlayPause, forKey: Keys.persistentPlayPause) }
    }
    var gaplessPlayback: Bool {
        didSet { Self.defaults.set(gaplessPlayback, forKey: Keys.gaplessPlayback) }
    }

    /// Smart Crossfade between songs, and its length in seconds.
    var crossfadeEnabled: Bool {
        didSet {
            Self.defaults.set(crossfadeEnabled, forKey: Keys.crossfadeEnabled)
            if crossfadeEnabled { autoMixEnabled = false }
        }
    }

    /// Beat-matched DJ-style transitions. Only one of AutoMix and Smart
    /// Crossfade is on at a time.
    var autoMixEnabled: Bool {
        didSet {
            Self.defaults.set(autoMixEnabled, forKey: Keys.autoMixEnabled)
            if autoMixEnabled { crossfadeEnabled = false }
        }
    }

    var crossfadeSeconds: Double {
        didSet { Self.defaults.set(crossfadeSeconds, forKey: Keys.crossfadeSeconds) }
    }

    /// Strength of the AutoMix effects (echo, wash, filter sweep), 0...1.
    var transitionEffects: Double {
        didSet { Self.defaults.set(transitionEffects, forKey: Keys.transitionEffects) }
    }

    var autoplaySimilar: Bool {
        didSet { Self.defaults.set(autoplaySimilar, forKey: Keys.autoplaySimilar) }
    }

    /// The metroserver Listen Together rooms live on; Metrolist's by default.
    var listenTogetherServerURL: String {
        didSet { Self.defaults.set(listenTogetherServerURL, forKey: Keys.listenTogetherServerURL) }
    }

    /// The name others see in a Listen Together room; empty uses the account name.
    var listenTogetherUsername: String {
        didSet { Self.defaults.set(listenTogetherUsername, forKey: Keys.listenTogetherUsername) }
    }

    var persistQueue: Bool {
        didSet { Self.defaults.set(persistQueue, forKey: Keys.persistQueue) }
    }

    var lastRadioStyle: RadioStyle {
        didSet { Self.defaults.set(lastRadioStyle.rawValue, forKey: Keys.lastRadioStyle) }
    }

    var lastRadioLimit: Int {
        didSet { Self.defaults.set(lastRadioLimit, forKey: Keys.lastRadioLimit) }
    }

    var lastRadioAllowExplicit: Bool {
        didSet { Self.defaults.set(lastRadioAllowExplicit, forKey: Keys.lastRadioAllowExplicit) }
    }

    var artworkSwipeNavigation: Bool {
        didSet { Self.defaults.set(artworkSwipeNavigation, forKey: Keys.artworkSwipeNavigation) }
    }

    /// Music videos show their cover, and their picture never loads.
    var hideVideos: Bool {
        didSet { Self.defaults.set(hideVideos, forKey: Keys.hideVideos) }
    }

    /// Skip intros, skits and other non-music parts using SponsorBlock.
    var skipNonMusic: Bool {
        didSet { Self.defaults.set(skipNonMusic, forKey: Keys.skipNonMusic) }
    }

    // MARK: - Content

    var hideExplicit: Bool {
        didSet { Self.defaults.set(hideExplicit, forKey: Keys.hideExplicit) }
    }

    var showQuickPicks: Bool {
        didSet { Self.defaults.set(showQuickPicks, forKey: Keys.showQuickPicks) }
    }

    var quickPicksSize: QuickPicksSize {
        didSet { Self.defaults.set(quickPicksSize.rawValue, forKey: Keys.quickPicksSize) }
    }

    var contentCountry: String {
        didSet {
            Self.defaults.set(contentCountry, forKey: Keys.contentCountry)
            Task { await InnerTubeClient.tropShared.syncTropLocale() }
        }
    }

    // MARK: - Lyrics providers

    var disabledLyricsProviders: Set<String> {
        didSet { Self.defaults.set(disabledLyricsProviders.sorted(), forKey: Keys.disabledLyricsProviders) }
    }

    // MARK: - Privacy

    var trackSearchHistory: Bool {
        didSet { Self.defaults.set(trackSearchHistory, forKey: Keys.trackSearchHistory) }
    }

    var trackPlayHistory: Bool {
        didSet { Self.defaults.set(trackPlayHistory, forKey: Keys.trackPlayHistory) }
    }

    /// The Time Bender badge: a show has had a speed other than 1× on any synced device. Never turn it off.
    var timeBender: Bool {
        didSet { Self.defaults.set(timeBender, forKey: Keys.timeBender) }
    }

    /// While on, nothing the person searches or plays is kept or shared.
    var isIncognito: Bool {
        didSet { Self.defaults.set(isIncognito, forKey: Keys.isIncognito) }
    }

    // MARK: - Downloads & storage

    var downloadQuality: DownloadQuality {
        didSet { Self.defaults.set(downloadQuality.rawValue, forKey: Keys.downloadQuality) }
    }

    var wifiOnlyDownloads: Bool {
        didSet { Self.defaults.set(wifiOnlyDownloads, forKey: Keys.wifiOnlyDownloads) }
    }

    var autoDownloadOnLike: Bool {
        didSet { Self.defaults.set(autoDownloadOnLike, forKey: Keys.autoDownloadOnLike) }
    }

    var autoDownloadNewEpisodes: Bool {
        didSet { Self.defaults.set(autoDownloadNewEpisodes, forKey: Keys.autoDownloadNewEpisodes) }
    }

    // MARK: - Sync

    var syncArtists: Bool {
        didSet { Self.defaults.set(syncArtists, forKey: Keys.syncArtists) }
    }

    var syncPlaylists: Bool {
        didSet { Self.defaults.set(syncPlaylists, forKey: Keys.syncPlaylists) }
    }

    var syncAlbums: Bool {
        didSet { Self.defaults.set(syncAlbums, forKey: Keys.syncAlbums) }
    }

    var syncPodcasts: Bool {
        didSet { Self.defaults.set(syncPodcasts, forKey: Keys.syncPodcasts) }
    }

    var syncSongs: Bool {
        didSet { Self.defaults.set(syncSongs, forKey: Keys.syncSongs) }
    }

    // MARK: - Keys

    private enum Keys {
        static let themeMode = "settings.themeMode"
        static let accentName = "settings.accentName"
        static let playerBackgroundStyle = "settings.playerBackgroundStyle"
        static let playerStyle = "settings.playerStyle"
        static let defaultTab = "settings.defaultTab"
        static let lyricsAlignment = "settings.lyricsAlignment"
        static let lyricsOffsetSeconds = "settings.lyricsOffsetSeconds"
        static let showIntervalIndicator = "settings.showIntervalIndicator"
        static let romanizeCurrentTrack = "settings.romanizeCurrentTrack"
        static let translateLyrics = "settings.translateLyrics"
        static let translateLanguage = "settings.translateLanguage"
        static let equalizerEnabled = "settings.equalizerEnabled"
        static let equalizerPresetID = "settings.equalizerPresetID"
        static let equalizerGains = "settings.equalizerGains"
        static let audioQuality = "settings.audioQuality"
        static let audioNormalization = "settings.audioNormalization"
        static let leftHandedTabBar = "settings.leftHandedTabBar"
        static let persistentPlayPause = "settings.persistentPlayPause"
        static let gaplessPlayback = "settings.gaplessPlayback"
        static let autoplaySimilar = "settings.autoplaySimilar"
        static let listenTogetherServerURL = "settings.listenTogetherServerURL"
        static let listenTogetherUsername = "settings.listenTogetherUsername"
        static let crossfadeEnabled = "settings.crossfadeEnabled"
        static let crossfadeSeconds = "settings.crossfadeSeconds"
        static let autoMixEnabled = "settings.autoMixEnabled"
        static let transitionEffects = "settings.transitionEffects"
        static let persistQueue = "settings.persistQueue"
        static let lastRadioStyle = "settings.lastRadioStyle"
        static let lastRadioLimit = "settings.lastRadioLimit"
        static let lastRadioAllowExplicit = "settings.lastRadioAllowExplicit"
        static let artworkSwipeNavigation = "settings.artworkSwipeNavigation"
        static let hideVideos = "settings.hideVideos"
        static let skipNonMusic = "settings.skipNonMusic"
        static let hideExplicit = "settings.hideExplicit"
        static let showQuickPicks = "settings.showQuickPicks"
        static let quickPicksSize = "settings.quickPicksSize"
        static let libraryLayout = "settings.libraryLayout"
        static let contentCountry = "settings.contentCountry"
        static let disabledLyricsProviders = "settings.disabledLyricsProviders"
        static let trackSearchHistory = "settings.trackSearchHistory"
        static let trackPlayHistory = "settings.trackPlayHistory"
        static let timeBender = "settings.timeBender"
        static let isIncognito = "settings.isIncognito"
        static let downloadQuality = "settings.downloadQuality"
        static let wifiOnlyDownloads = "settings.wifiOnlyDownloads"
        static let autoDownloadOnLike = "settings.autoDownloadOnLike"
        static let autoDownloadNewEpisodes = "settings.autoDownloadNewEpisodes"
        static let syncArtists = "settings.syncArtists"
        static let syncPlaylists = "settings.syncPlaylists"
        static let syncAlbums = "settings.syncAlbums"
        static let syncPodcasts = "settings.syncPodcasts"
        static let syncSongs = "settings.syncSongs"
    }

    private static let defaults: UserDefaults = .standard

    private static func load<T>(_ saved: UserDefaults?, _ key: String, default defaultValue: T) -> T {
        saved?.object(forKey: key) as? T ?? defaultValue
    }

    private static func loadString(_ saved: UserDefaults?, _ key: String, default defaultValue: String) -> String {
        saved?.string(forKey: key) ?? defaultValue
    }

    private static func loadEnum<E: RawRepresentable>(
        _ saved: UserDefaults?, _ key: String, default defaultValue: E
    ) -> E where E.RawValue == String {
        E(rawValue: saved?.string(forKey: key) ?? "") ?? defaultValue
    }

    /// Without `saved`, every setting has its default value. Tests pass their own suite.
    /// Groups of settings are read by static helpers: assignments here don't run `didSet`.
    init(saved: UserDefaults?) {
        themeMode = Self.loadEnum(saved, Keys.themeMode, default: .system)
        let accent = Self.loadString(saved, Keys.accentName, default: AccentPreset.all[0].name)
        accentColor = Self.accentColor(named: accent)
        accentName = accent
        playerBackgroundStyle = Self.loadEnum(saved, Keys.playerBackgroundStyle, default: .dynamic)
        playerStyle = Self.loadEnum(saved, Keys.playerStyle, default: .immersive)
        defaultTab = Self.load(saved, Keys.defaultTab, default: 0)
        libraryLayout = Self.loadEnum(saved, Keys.libraryLayout, default: .grid)
        (lyricsAlignment, lyricsOffsetSeconds, showIntervalIndicator, romanizeCurrentTrack, translateLyrics, translateLanguage) =
            Self.loadLyrics(saved)
        equalizerEnabled = Self.load(saved, Keys.equalizerEnabled, default: false)
        equalizerPresetID = Self.loadString(saved, Keys.equalizerPresetID, default: "flat")
        equalizerGains = Self.loadEqualizerGains(saved)
        audioQuality = Self.loadEnum(saved, Keys.audioQuality, default: .auto)
        audioNormalization = Self.load(saved, Keys.audioNormalization, default: false)
        leftHandedTabBar = Self.load(saved, Keys.leftHandedTabBar, default: false)
        persistentPlayPause = Self.load(saved, Keys.persistentPlayPause, default: false)
        gaplessPlayback = Self.load(saved, Keys.gaplessPlayback, default: true)
        autoplaySimilar = Self.load(saved, Keys.autoplaySimilar, default: true)
        listenTogetherServerURL = Self.loadString(saved, Keys.listenTogetherServerURL, default: ListenTogether.defaultServerURL)
        listenTogetherUsername = Self.loadString(saved, Keys.listenTogetherUsername, default: "")
        (crossfadeEnabled, crossfadeSeconds, autoMixEnabled, transitionEffects) = Self.loadTransitions(saved)
        persistQueue = Self.load(saved, Keys.persistQueue, default: false)
        (lastRadioStyle, lastRadioLimit, lastRadioAllowExplicit) = Self.loadRadio(saved)
        artworkSwipeNavigation = Self.load(saved, Keys.artworkSwipeNavigation, default: true)
        hideVideos = Self.load(saved, Keys.hideVideos, default: false)
        skipNonMusic = Self.load(saved, Keys.skipNonMusic, default: true)
        hideExplicit = Self.load(saved, Keys.hideExplicit, default: false)
        showQuickPicks = Self.load(saved, Keys.showQuickPicks, default: true)
        quickPicksSize = Self.loadEnum(saved, Keys.quickPicksSize, default: .grid3x3)
        contentCountry = Self.loadString(saved, Keys.contentCountry, default: "US")
        disabledLyricsProviders = Set(saved?.stringArray(forKey: Keys.disabledLyricsProviders) ?? [])
        (trackSearchHistory, trackPlayHistory, timeBender, isIncognito) = Self.loadPrivacy(saved)
        (downloadQuality, wifiOnlyDownloads, autoDownloadOnLike, autoDownloadNewEpisodes) = Self.loadDownloads(saved)
        (syncArtists, syncPlaylists, syncAlbums, syncPodcasts, syncSongs) = Self.loadSync(saved)
    }

    private static func accentColor(named name: String) -> Color {
        AccentPreset.all.first { $0.name == name }?.color ?? AccentPreset.all[0].color
    }

    private static func loadLyrics(_ saved: UserDefaults?) -> (
        alignment: LyricsAlignment, offset: Double, interval: Bool, romanize: Bool, translate: Bool, language: String
    ) {
        (loadEnum(saved, Keys.lyricsAlignment, default: .center),
         load(saved, Keys.lyricsOffsetSeconds, default: 0),
         load(saved, Keys.showIntervalIndicator, default: true),
         load(saved, Keys.romanizeCurrentTrack, default: true),
         load(saved, Keys.translateLyrics, default: false),
         loadString(saved, Keys.translateLanguage, default: ""))
    }

    /// Saved gains count only when there is one per band.
    private static func loadEqualizerGains(_ saved: UserDefaults?) -> [Double] {
        if let gains = saved?.array(forKey: Keys.equalizerGains) as? [Double], gains.count == equalizerFrequencies.count {
            return gains
        }
        return EqualizerPresets.all.first?.gains ?? Array(repeating: 0, count: equalizerFrequencies.count)
    }

    /// An older version could save both on, and `didSet` doesn't run in `init`: AutoMix wins.
    private static func loadTransitions(_ saved: UserDefaults?) -> (
        crossfade: Bool, crossfadeSeconds: Double, autoMix: Bool, effects: Double
    ) {
        let autoMix: Bool = load(saved, Keys.autoMixEnabled, default: false)
        return (!autoMix && load(saved, Keys.crossfadeEnabled, default: false),
                load(saved, Keys.crossfadeSeconds, default: 6.0),
                autoMix,
                load(saved, Keys.transitionEffects, default: 1))
    }

    private static func loadRadio(_ saved: UserDefaults?) -> (style: RadioStyle, limit: Int, allowExplicit: Bool) {
        (loadEnum(saved, Keys.lastRadioStyle, default: .similar),
         load(saved, Keys.lastRadioLimit, default: 25),
         load(saved, Keys.lastRadioAllowExplicit, default: true))
    }

    private static func loadPrivacy(_ saved: UserDefaults?) -> (
        searchHistory: Bool, playHistory: Bool, timeBender: Bool, isIncognito: Bool
    ) {
        (load(saved, Keys.trackSearchHistory, default: true),
         load(saved, Keys.trackPlayHistory, default: true),
         loadTimeBender(saved),
         load(saved, Keys.isIncognito, default: false))
    }

    /// A show's speed may have changed before this setting existed. Saved now, because the speed can go back to 1×.
    private static func loadTimeBender(_ saved: UserDefaults?) -> Bool {
        let hasChangedShow = saved != nil && PlaybackSpeed.hasChangedShow
        if hasChangedShow { saved?.set(true, forKey: Keys.timeBender) }
        return hasChangedShow || load(saved, Keys.timeBender, default: false)
    }

    private static func loadDownloads(_ saved: UserDefaults?) -> (
        quality: DownloadQuality, wifiOnly: Bool, onLike: Bool, newEpisodes: Bool
    ) {
        (loadEnum(saved, Keys.downloadQuality, default: .auto),
         load(saved, Keys.wifiOnlyDownloads, default: false),
         load(saved, Keys.autoDownloadOnLike, default: false),
         load(saved, Keys.autoDownloadNewEpisodes, default: false))
    }

    private static func loadSync(_ saved: UserDefaults?) -> (
        artists: Bool, playlists: Bool, albums: Bool, podcasts: Bool, songs: Bool
    ) {
        (load(saved, Keys.syncArtists, default: true),
         load(saved, Keys.syncPlaylists, default: true),
         load(saved, Keys.syncAlbums, default: true),
         load(saved, Keys.syncPodcasts, default: true),
         load(saved, Keys.syncSongs, default: true))
    }
}

// MARK: - Environment Key

private struct SettingsStoreKey: EnvironmentKey {
    static let defaultValue: SettingsStore = .shared
}

extension EnvironmentValues {
    var settingsStore: SettingsStore {
        get { self[SettingsStoreKey.self] }
        set { self[SettingsStoreKey.self] = newValue }
    }
}


/// Layout of the Quick Picks pages on Home: columns x rows of square cards.
enum QuickPicksSize: String, CaseIterable, Identifiable {
    case grid3x2 = "3x2"
    case grid3x3 = "3x3"

    var id: String { rawValue }
    var columns: Int { 3 }
    var rows: Int { self == .grid3x2 ? 2 : 3 }
    var perPage: Int { columns * rows }
    /// How many songs Quick Picks holds: 3 pages of 3x2, 2 pages of 3x3.
    var count: Int { 18 }
}
