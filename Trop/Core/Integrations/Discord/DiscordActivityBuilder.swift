//
//  DiscordActivityBuilder.swift
//  Trop
//
//  Created by 686udjie on 31/08/2026.
//

import Foundation

/// The user's Discord presence choices from Settings. Templates and button texts apply only in advanced mode.
struct DiscordPresenceSettings: Equatable {
    struct Button: Equatable {
        var isEnabled = true
        var label: String
        var url: String
    }

    var advancedMode = false
    var activityType = ActivityType.listening.rawValue
    var activityName = DiscordDefaults.activityName
    var stateTemplate = DiscordDefaults.stateTemplate
    var detailsTemplate = DiscordDefaults.detailsTemplate
    var button1 = Button(label: DiscordDefaults.button1Label, url: DiscordDefaults.button1UrlTemplate)
    var button2 = Button(label: DiscordDefaults.button2Label, url: DiscordDefaults.button2Url)
    var userStatus = DiscordDefaults.userStatus

    init() {}

    init(defaults: UserDefaults) {
        func string(_ key: String) -> String? { defaults.string(forKey: key) }
        func flag(_ key: String) -> Bool { defaults.object(forKey: key) as? Bool ?? true }
        advancedMode = defaults.bool(forKey: Keys.advancedMode)
        activityType = Int(string(Keys.activityType) ?? DiscordDefaults.activityType) ?? ActivityType.listening.rawValue
        activityName = string(Keys.activityName) ?? ""
        stateTemplate = string(Keys.stateTemplate) ?? stateTemplate
        detailsTemplate = string(Keys.detailsTemplate) ?? detailsTemplate
        button1 = Button(isEnabled: flag(Keys.button1Enabled),
                         label: string(Keys.button1Label) ?? button1.label, url: string(Keys.button1Url) ?? button1.url)
        button2 = Button(isEnabled: flag(Keys.button2Enabled),
                         label: string(Keys.button2Label) ?? button2.label, url: string(Keys.button2Url) ?? button2.url)
        userStatus = string(Keys.userStatus) ?? userStatus
    }

    /// Idle and do-not-disturb apply only in advanced mode.
    var presenceStatus: PresenceStatus {
        guard advancedMode else { return .online }
        switch userStatus {
        case "idle": return .idle
        case "dnd": return .dnd
        default: return .online
        }
    }

    enum Keys {
        static let advancedMode = "discordAdvancedMode"
        static let activityType = "discordActivityType"
        static let activityName = "discordActivityName"
        static let stateTemplate = "discordStateTemplate"
        static let detailsTemplate = "discordDetailsTemplate"
        static let button1Enabled = "discordButton1Enabled"
        static let button1Label = "discordButton1Label"
        static let button1Url = "discordButton1Url"
        static let button2Enabled = "discordButton2Enabled"
        static let button2Label = "discordButton2Label"
        static let button2Url = "discordButton2Url"
        static let userStatus = "discordUserStatus"
    }
}

enum DiscordActivityBuilder {
    private typealias Button = (label: String?, url: String?)
    private struct Lines {
        let state: String
        let details: String?
        let button1: Button
        let button2: Button
    }

    static func build(song: SongItem, startTimestamp: Int64, endTimestamp: Int64?, settings: DiscordPresenceSettings) -> DiscordActivity {
        let artist = artistName(of: song)
        let lines = settings.advancedMode
            ? customLines(song: song, artist: artist, settings: settings)
            : defaultLines(song: song, artist: artist)
        let button1 = shown(lines.button1, for: song)
        let button2 = shown(lines.button2, for: song)

        return DiscordActivity(
            activityType: settings.activityType,
            name: activityName(song: song, artist: artist, settings: settings),
            state: lines.state,
            details: lines.details,
            startTimestamp: startTimestamp,
            endTimestamp: endTimestamp,
            largeImage: song.thumbnailUrl,
            largeText: song.album,
            smallImage: nil,
            smallText: artist,
            button1Label: button1.label,
            button1Url: button1.url,
            button2Label: button2.label,
            button2Url: button2.url
        )
    }

    private static func artistName(of song: SongItem) -> String {
        let names = song.artists.map(\.name).joined(separator: ", ")
        return names.isEmpty ? DiscordDefaults.unknownArtist : names
    }

    /// Simple mode: the song's own title and artist, with the default buttons.
    private static func defaultLines(song: SongItem, artist: String) -> Lines {
        Lines(state: artist,
              details: song.title,
              button1: (DiscordDefaults.button1Label, "\(DiscordDefaults.youtubeWatchUrl)\(song.videoId)"),
              button2: (DiscordDefaults.button2Label, DiscordDefaults.button2Url))
    }

    /// Advanced mode: the user's templates and buttons, filled in for this song.
    private static func customLines(song: SongItem, artist: String, settings: DiscordPresenceSettings) -> Lines {
        Lines(state: render(settings.stateTemplate, or: DiscordDefaults.stateTemplate, song: song, artist: artist),
              details: render(settings.detailsTemplate, or: DiscordDefaults.detailsTemplate, song: song, artist: artist),
              button1: render(settings.button1, defaultLabel: DiscordDefaults.button1Label,
                              defaultURL: DiscordDefaults.button1UrlTemplate, song: song, artist: artist),
              button2: render(settings.button2, defaultLabel: DiscordDefaults.button2Label,
                              defaultURL: DiscordDefaults.button2Url, song: song, artist: artist))
    }

    /// An empty activity name shows the artist; templates apply only in advanced mode.
    private static func activityName(song: SongItem, artist: String, settings: DiscordPresenceSettings) -> String {
        let name = settings.activityName
        guard !name.isEmpty else { return artist }
        guard settings.advancedMode else { return name }
        return render(name, or: name, song: song, artist: artist)
    }

    /// An empty template falls back to the default one.
    private static func render(_ template: String, or fallback: String, song: SongItem, artist: String) -> String {
        DiscordTemplateRenderer.render(template: template.isEmpty ? fallback : template,
                                       title: song.title, artist: artist, album: song.album, songId: song.videoId)
    }

    private static func render(
        _ button: DiscordPresenceSettings.Button, defaultLabel: String, defaultURL: String, song: SongItem, artist: String
    ) -> Button {
        guard button.isEnabled else { return (nil, nil) }
        return (render(button.label, or: defaultLabel, song: song, artist: artist),
                render(button.url, or: defaultURL, song: song, artist: artist))
    }

    /// A song added from Files has no page to open, so a button pointing at
    /// its page is hidden.
    private static func shown(_ button: Button, for song: SongItem) -> Button {
        let opens = !LocalSong.isLocal(song.videoId) || button.url?.contains(song.videoId) != true
        return opens ? button : (nil, nil)
    }
}
