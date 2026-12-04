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
    static func build(song: SongItem, startTimestamp: Int64, endTimestamp: Int64?, settings: DiscordPresenceSettings) -> DiscordActivity {
        let names = song.artists.map(\.name).joined(separator: ", ")
        let artistName = names.isEmpty ? DiscordDefaults.unknownArtist : names
        /// An empty template falls back to the default one.
        func render(_ template: String, or fallback: String) -> String {
            DiscordTemplateRenderer.render(template: template.isEmpty ? fallback : template,
                                           title: song.title, artist: artistName, album: song.album, songId: song.videoId)
        }
        func render(_ button: DiscordPresenceSettings.Button, defaultLabel: String, defaultURL: String) -> (label: String?, url: String?) {
            guard button.isEnabled else { return (nil, nil) }
            return (render(button.label, or: defaultLabel), render(button.url, or: defaultURL))
        }

        let state: String
        let details: String?
        let button1: (label: String?, url: String?)
        let button2: (label: String?, url: String?)
        if settings.advancedMode {
            state = render(settings.stateTemplate, or: DiscordDefaults.stateTemplate)
            details = render(settings.detailsTemplate, or: DiscordDefaults.detailsTemplate)
            button1 = render(settings.button1, defaultLabel: DiscordDefaults.button1Label, defaultURL: DiscordDefaults.button1UrlTemplate)
            button2 = render(settings.button2, defaultLabel: DiscordDefaults.button2Label, defaultURL: DiscordDefaults.button2Url)
        } else {
            state = artistName
            details = song.title
            button1 = (DiscordDefaults.button1Label, "\(DiscordDefaults.youtubeWatchUrl)\(song.videoId)")
            button2 = (DiscordDefaults.button2Label, DiscordDefaults.button2Url)
        }

        // A song added from Files has no page to open.
        func opens(_ url: String?) -> Bool { !LocalSong.isLocal(song.videoId) || url?.contains(song.videoId) != true }
        let showsButton1 = opens(button1.url)
        let showsButton2 = opens(button2.url)

        let name = settings.activityName
        let renderedName = name.isEmpty ? artistName : settings.advancedMode ? render(name, or: name) : name

        return DiscordActivity(
            activityType: settings.activityType,
            name: renderedName,
            state: state,
            details: details,
            startTimestamp: startTimestamp,
            endTimestamp: endTimestamp,
            largeImage: song.thumbnailUrl,
            largeText: song.album,
            smallImage: nil,
            smallText: artistName,
            button1Label: showsButton1 ? button1.label : nil,
            button1Url: showsButton1 ? button1.url : nil,
            button2Label: showsButton2 ? button2.label : nil,
            button2Url: showsButton2 ? button2.url : nil
        )
    }
}
