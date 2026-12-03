//
//  DiscordIntegration.swift
//  Trop
//
//  Created by 686udjie on 31/08/2026.
//

import Foundation
import Combine
import UIKit

@MainActor
final class DiscordIntegration {
    static let shared = DiscordIntegration()

    private var cancellables = Set<AnyCancellable>()
    private var periodicTask: Task<Void, Never>?
    private var lastReconnectAttemptMs: Int64 = 0
    private var intentionalDisconnect = false

    var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Keys.enable) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Keys.enable); handleToggle(enabled: newValue) }
    }

    private enum Keys {
        static let enable = "discordRPCEnable"
    }

    private init() {}

    func start() {
        DiscordRpcManager.shared.initializeIfNeeded()

        // Observe toggle. The publisher emits the current value first, which
        // starts the periodic sync when Discord is enabled.
        UserDefaults.standard.publisher(for: \.discordRPCEnable)
            .sink { [weak self] enabled in
                self?.handleToggle(enabled: enabled)
            }
            .store(in: &cancellables)

        // Observe NowPlaying changes (isPlaying / videoId)
        // Use NotificationCenter from NowPlaying? We'll use Combine timer + manual trigger
        NotificationCenter.default.addObserver(
            self, selector: #selector(didChangeNowPlaying), name: .nowPlayingDidChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(handleAppForeground), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(handleAppBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)

        // Observe connectionStatus
        DiscordRpcManager.shared.connectionStatus
            .sink { [weak self] status in
                if status == .connected { Task { @MainActor in await self?.syncDiscordState() } }
            }
            .store(in: &cancellables)

        DiscordRpcManager.shared.settingsChanged
            .sink { [weak self] _ in Task { @MainActor in await self?.syncDiscordState() } }
            .store(in: &cancellables)
    }

    @objc private func didChangeNowPlaying() { Task { await syncDiscordState() } }
    @objc private func handleAppForeground() { Task { await syncDiscordState() } }
    @objc private func handleAppBackground() {
        // After 10 min screen off, disconnect if not playing — handled by system background? Keep simple: do nothing
    }

    /// Polls once a second while enabled, for reconnects and activity timing.
    private func startPeriodicSync() {
        guard periodicTask == nil else { return }
        periodicTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                await self?.syncDiscordState()
            }
        }
    }

    private func handleToggle(enabled: Bool) {
        if enabled {
            startPeriodicSync()
            intentionalDisconnect = false
            if DiscordRpcManager.shared.isReady() {
                Task { await syncDiscordState() }
            } else if let token = DiscordRpcManager.shared.getAccessToken() {
                DiscordRpcManager.shared.reconnectWithToken(token)
            }
        } else {
            periodicTask?.cancel()
            periodicTask = nil
            if DiscordRpcManager.shared.isReady() {
                DiscordRpcManager.shared.disconnect()
                intentionalDisconnect = true
            }
        }
    }

    @MainActor
    func syncDiscordState() async {
        guard isEnabled else { return }
        if SettingsStore.shared.isIncognito {
            DiscordRpcManager.shared.clear()
            return
        }
        guard let videoId = NowPlaying.shared.videoId else {
            DiscordRpcManager.shared.clear()
            return
        }
        guard DiscordRpcManager.shared.isReady() else {
            reconnectIfDropped()
            return
        }
        let isPlaying = NowPlaying.shared.isPlaying
        guard let song = NowPlaying.shared.queueSongs.first(where: { $0.videoId == videoId }) else { return }
        let duration = NowPlaying.shared.duration > 0 ? NowPlaying.shared.duration : TimeInterval(song.duration)
        let times = Self.timestamps(
            position: NowPlaying.shared.currentTime, duration: duration, isPlaying: isPlaying,
            nowMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        if DiscordRpcManager.shared.isShowingSong(songId: videoId, isPlaying: isPlaying, startMs: times.startMs) { return }
        await updateDiscordRPC(song: song, isPlaying: isPlaying, startMs: times.startMs, endMs: times.endMs)
    }

    /// After a dropped connection, tries the saved token again at most every 30 seconds.
    private func reconnectIfDropped() {
        guard !intentionalDisconnect, let token = DiscordRpcManager.shared.getAccessToken() else { return }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        guard now - lastReconnectAttemptMs > 30_000 else { return }
        lastReconnectAttemptMs = now
        DiscordRpcManager.shared.reconnectWithToken(token)
    }

    /// When the song started and when it ends, in ms, for Discord's progress bar.
    /// A paused song has no start (0) and no end.
    nonisolated static func timestamps(position: Double, duration: Double, isPlaying: Bool, nowMs: Int64) -> (startMs: Int64, endMs: Int64?) {
        let position = duration > 0 ? min(max(0, position), duration) : max(0, position)
        guard isPlaying else { return (0, nil) }
        let startMs = nowMs - Int64(position * 1000)
        return (startMs, duration > 0 ? nowMs + Int64((duration - position) * 1000) : nil)
    }

    @MainActor
    private func updateDiscordRPC(song: SongItem, isPlaying: Bool, startMs: Int64, endMs: Int64?) async {
        guard DiscordRpcManager.shared.isReady(), isEnabled else { return }

        let artistName = song.artists.map(\.name).joined(separator: ", ").nilIfEmpty ?? DiscordDefaults.unknownArtist
        let albumName = song.album
        let songTitle = song.title
        // Try to use thumbnailUrl as largeImage only; smallImage nil for now
        let advancedMode = UserDefaults.standard.bool(forKey: SettingsKeys.advancedMode)
        let activityType = Int(UserDefaults.standard.string(forKey: SettingsKeys.activityType) ?? DiscordDefaults.activityType)
            ?? ActivityType.listening.rawValue
        let activityName = UserDefaults.standard.string(forKey: SettingsKeys.activityName) ?? ""
        let stateTemplate = UserDefaults.standard.string(forKey: SettingsKeys.stateTemplate) ?? DiscordDefaults.stateTemplate
        let detailsTemplate = UserDefaults.standard.string(forKey: SettingsKeys.detailsTemplate) ?? DiscordDefaults.detailsTemplate
        let btn1Enabled = UserDefaults.standard.object(forKey: SettingsKeys.button1Enabled) as? Bool ?? true
        let btn1Label = UserDefaults.standard.string(forKey: SettingsKeys.button1Label) ?? DiscordDefaults.button1Label
        let btn1Url = UserDefaults.standard.string(forKey: SettingsKeys.button1Url) ?? DiscordDefaults.button1UrlTemplate
        let btn2Enabled = UserDefaults.standard.object(forKey: SettingsKeys.button2Enabled) as? Bool ?? true
        let btn2Label = UserDefaults.standard.string(forKey: SettingsKeys.button2Label) ?? DiscordDefaults.button2Label
        let btn2Url = UserDefaults.standard.string(forKey: SettingsKeys.button2Url) ?? DiscordDefaults.button2Url

        // Resolve artist thumbnail from song? SongItem has no artist thumbnail; use nil
        let activity = DiscordActivityBuilder.build(
            song: song,
            artistName: artistName,
            albumName: albumName,
            artistThumbnail: nil,
            songTitle: songTitle,
            startTimestamp: startMs,
            endTimestamp: endMs,
            advancedMode: advancedMode,
            activityType: activityType,
            activityName: activityName,
            stateTemplate: stateTemplate,
            detailsTemplate: detailsTemplate,
            btn1Enabled: btn1Enabled,
            btn1Label: btn1Label,
            btn1Url: btn1Url,
            btn2Enabled: btn2Enabled,
            btn2Label: btn2Label,
            btn2Url: btn2Url
        )

        let statusStr = UserDefaults.standard.string(forKey: SettingsKeys.userStatus) ?? DiscordDefaults.userStatus
        let presenceStatus: PresenceStatus = {
            switch statusStr {
            case "idle": return advancedMode ? .idle : .online
            case "dnd": return advancedMode ? .dnd : .online
            default: return .online
            }
        }()

        DiscordRpcManager.shared.setActivity(activity: activity, songId: song.videoId, isPlaying: isPlaying, status: presenceStatus)
    }
}

private enum SettingsKeys {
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
private extension UserDefaults {
    /// Named after the defaults key: UserDefaults sends KVO change
    /// notifications per key, so a different name only emits the initial value.
    @objc dynamic var discordRPCEnable: Bool {
        object(forKey: "discordRPCEnable") as? Bool ?? true
    }
}
