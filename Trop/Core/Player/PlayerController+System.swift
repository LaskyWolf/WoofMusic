//
//  PlayerController+System.swift
//  Trop
//

import Foundation
import Libmpv
import MediaPlayer
import Combine
import AVFoundation
import UIKit
import os

// MARK: - Audio session / interruption handling

extension PlayerController {
    /// An idle spare deck closed its audio output, and mpv's iOS output
    /// deactivates the audio session when it closes, which stops the playing
    /// deck's output too. Reactivate the session and restart that output.
    func restoreAudioOutput() {
        Log.player.notice("Spare deck went idle; restoring audio output")
        assertAudioSession()
        guard desiredPlaying else { return }
        withMpv { mpv in
            mpv_set_property_string(mpv, "pause", "yes")
            mpv_set_property_string(mpv, "pause", "no")
        }
    }

    func assertAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            if session.category != .playback || session.mode != .default {
                try session.setCategory(.playback, mode: .default, policy: .longFormAudio)
            }
            try session.setActive(true)
        } catch {
            Log.player.error("Failed to assert audio session: \(error)")
        }
    }

    func observeInterruptions() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleInterruption),
            name: AVAudioSession.interruptionNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleRouteChange),
            name: AVAudioSession.routeChangeNotification,
            object: nil
        )
    }

    @objc private func handleInterruption(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }

        switch type {
        case .began:
            Log.player.info("AUDIO_INTERRUPTION began")
            let wasPlaying = desiredPlaying || playState.value == .playing
            wasPlayingBeforeInterruption = wasPlaying
            if playState.value == .playing {
                Task { @MainActor in
                    self.setPaused(true)
                    self.desiredPlaying = wasPlaying
                    // After `setPaused`, which clears it.
                    self.wasPlayingBeforeInterruption = wasPlaying
                }
            }
        case .ended:
            Log.player.info("AUDIO_INTERRUPTION ended")
            // Whatever iOS suggests, a song the user had paused stays paused.
            Task { @MainActor in
                guard self.wasPlayingBeforeInterruption else { return }
                self.assertAudioSession()
                if self.playState.value != .playing {
                    self.setPaused(false)
                }
                self.wasPlayingBeforeInterruption = false
            }
        @unknown default:
            break
        }
    }

    func observeAudioSessionReset() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioSessionReset),
            name: AVAudioSession.mediaServicesWereResetNotification,
            object: nil
        )
    }

    @objc private func handleAudioSessionReset() {
        Log.player.notice("AUDIO_SESSION reset")
        Task { @MainActor in
            self.assertAudioSession()
            self.setNowPlayingMetadata()
            if self.desiredPlaying, self.playState.value != .playing {
                self.setPaused(false)
            }
        }
    }

    @objc nonisolated private func handleRouteChange(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else { return }

        Log.player.info("ROUTE_CHANGE reason=\(reason.rawValue)")
        // iOS posts route changes off the main thread; read playState on main.
        guard reason == .oldDeviceUnavailable else { return }
        Task { @MainActor in
            // Unplugging headphones doesn't concern the Cast device.
            if self.playState.value == .playing, !CastController.shared.isCasting { self.togglePlayPause() }
        }
    }
}

// MARK: - Now Playing info / lock-screen

extension PlayerController {
    func clearNowPlayingMetadata() {
        nowPlayingInfo.removeAll()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func setNowPlayingMetadata() {
        // Activating the session while paused would interrupt other apps' audio.
        if desiredPlaying { assertAudioSession() }
        let np = NowPlaying.shared
        let live = playbackProgress()
        let liveDur = live?.dur ?? 0
        let duration = liveDur > 0 ? liveDur : np.duration
        if duration > 0 { np.duration = duration }
        let livePos = live?.pos ?? 0
        let elapsed = livePos > 0 ? livePos : np.currentTime

        LockScreenCover.shared.load(for: np.currentSong, next: np.nextSong)
        nowPlayingInfo = Self.lockScreenInfo(for: np, duration: duration, elapsed: elapsed)
        publishNowPlaying(nowPlayingInfo, isPlaying: np.isPlaying)
        lastProgressPush = (elapsed, Date(), np.queueSongs.count)
        Log.player.info(
            "NOW_PLAYING_PUBLISH title='\(np.title)' artist='\(np.artist)' " +
            "duration=\(duration) rate=\(nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate] ?? 0) " +
            "artwork=\(np.thumbnailUIImage != nil) keys=\(nowPlayingInfo.keys.count)"
        )
        WidgetSync.shared.refresh()
    }

    /// Everything the lock screen and Control Center show for the current song.
    private static func lockScreenInfo(for np: NowPlaying, duration: Double, elapsed: Double) -> [String: Any] {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: np.title,
            MPMediaItemPropertyArtist: np.artist,
            MPMediaItemPropertyAlbumTitle: np.albumTitle,
            MPNowPlayingInfoPropertyPlaybackRate: playbackRate(np),
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackQueueIndex: np.queueIndex,
            MPNowPlayingInfoPropertyPlaybackQueueCount: np.queueSongs.count
        ]
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        info[MPNowPlayingInfoPropertyIsLiveStream] = PlayerController.shared.isLiveStream
        if let image = np.thumbnailUIImage {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        return info.merging(LockScreenCover.shared.entries(for: np.videoId)) { $1 }
    }

    private static func playbackRate(_ np: NowPlaying) -> Double {
        np.isPlaying ? PlaybackSpeed.shared.rate : 0
    }

    private func publishNowPlaying(_ info: [String: Any], isPlaying: Bool) {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
    }

    func updateNowPlayingArtwork() {
        let np = NowPlaying.shared
        if let image = np.thumbnailUIImage {
            nowPlayingInfo[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        nowPlayingInfo.merge(LockScreenCover.shared.entries(for: np.videoId)) { $1 }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
        WidgetSync.shared.refresh()
    }

    /// `onlyIfDrifted`: the 0.25 s progress timer passes true, so the lock
    /// screen is only updated when its own clock is off by a second or more
    /// (seek, stall, song change) or the queue length changed.
    func updateNowPlayingProgress(onlyIfDrifted: Bool = false) {
        // Pause, seek and the end of the queue land here; the widget shows no progress.
        if !onlyIfDrifted { WidgetSync.shared.refresh() }
        let np = NowPlaying.shared
        // While a song loads, mpv may still report the one before it.
        guard let props = playbackProgress(), props.dur > 0, !np.isLoadingTrack else {
            // A live stream has no length, but its position still moves.
            if isLiveStream, !np.isLoadingTrack, let position = playbackProgress()?.pos {
                np.currentTime = position
                lastProgress = (position, Date())
            }
            // Nothing is loaded after the last song, and the lock screen must stop counting.
            if !onlyIfDrifted, !nowPlayingInfo.isEmpty {
                nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate] = Self.playbackRate(np)
                nowPlayingInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime] = np.currentTime
                publishNowPlaying(nowPlayingInfo, isPlaying: np.isPlaying)
            }
            return
        }
        let position = positionAfterPendingSeek(props.pos)

        var info = nowPlayingInfo
        info[MPMediaItemPropertyPlaybackDuration] = props.dur
        // Observation notifies on every write, even of an equal value.
        if np.duration != props.dur { np.duration = props.dur }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
        np.currentTime = position
        lastProgress = (position, Date())
        info[MPNowPlayingInfoPropertyPlaybackRate] = Self.playbackRate(np)
        info[MPNowPlayingInfoPropertyPlaybackQueueIndex] = np.queueIndex
        info[MPNowPlayingInfoPropertyPlaybackQueueCount] = np.queueSongs.count
        nowPlayingInfo = info
        let now = Date()
        if onlyIfDrifted, lockScreenClockHolds(position: position, at: now, np: np) { return }
        lastProgressPush = (position, now, np.queueSongs.count)
        publishNowPlaying(info, isPlaying: np.isPlaying)
    }

    /// Length and position of the song playing: on the Cast device while casting, otherwise in mpv.
    private func playbackProgress() -> (dur: Double, pos: Double)? {
        let cast = CastController.shared
        if cast.isCasting {
            // Until the device has the current song, its numbers belong to the one before.
            guard cast.remoteVideoId == NowPlaying.shared.videoId else { return nil }
            let progress = cast.position()
            return (progress.dur, progress.pos)
        }
        let isLive = isLiveStream
        return withMpv { mpv in
            var dur = Double(0)
            if !isLive { mpv_get_property(mpv, "duration", MPV_FORMAT_DOUBLE, &dur) }
            var pos = Double(0)
            mpv_get_property(mpv, "time-pos", MPV_FORMAT_DOUBLE, &pos)
            return (dur, pos)
        }
    }

    /// The seek target until mpv gets within a second of it or the seek times out.
    private func positionAfterPendingSeek(_ position: Double) -> Double {
        guard let seek = pendingSeek else { return position }
        if abs(position - seek.target) > 1, Date() < seek.deadline { return seek.target }
        pendingSeek = nil
        return position
    }

    /// True when the lock screen's own clock is still within a second of `position` and the queue length is unchanged.
    private func lockScreenClockHolds(position: Double, at now: Date, np: NowPlaying) -> Bool {
        guard np.isPlaying, let last = lastProgressPush, last.queueCount == np.queueSongs.count else { return false }
        return abs(position - last.position - now.timeIntervalSince(last.at) * PlaybackSpeed.shared.rate) < 1
    }
}

// MARK: - Remote commands

extension PlayerController {
    nonisolated static func registerRemoteControlSupport() {
        MainActor.assumeIsolated {
            UIApplication.shared.beginReceivingRemoteControlEvents()
            Log.player.info("REMOTE_COMMANDS launch-time beginReceivingRemoteControlEvents")
        }
    }

    func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        Self.handle(center.playCommand, "play") { [weak self] in self?.setPaused(false) }
        Self.handle(center.pauseCommand, "pause") { [weak self] in self?.setPaused(true) }
        Self.handle(center.togglePlayPauseCommand, "togglePlayPause") { [weak self] in self?.togglePlayPause() }
        Self.handle(center.nextTrackCommand, "next") { NowPlaying.shared.playNext() }
        Self.handle(center.previousTrackCommand, "previous") { NowPlaying.shared.restartOrPlayPrevious() }

        center.changePlaybackPositionCommand.removeTarget(nil)
        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = event.positionTime
            Log.player.info("REMOTE_COMMAND seek fired to=\(position)")
            Task { @MainActor [weak self] in self?.seek(to: position) }
            return .success
        }
        observeAppLifecycle()
    }

    /// Replaces the command's handler with `action`, run on the main actor.
    private static func handle(_ command: MPRemoteCommand, _ name: String, action: @escaping @MainActor () -> Void) {
        command.removeTarget(nil)
        command.isEnabled = true
        command.addTarget { _ in
            Log.player.info("REMOTE_COMMAND \(name) fired")
            Task { @MainActor in action() }
            return .success
        }
    }

    /// Keeps the lock screen and the audio session current across background and foreground.
    private func observeAppLifecycle() {
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                // Keep the audio session alive while the screen is locked so
                // auto-advance can keep playing without user interaction.
                if self.desiredPlaying {
                    self.assertAudioSession()
                }
                self.setNowPlayingMetadata()
                self.updateNowPlayingProgress()
            }
            for delaySeconds in [0.6, 3] as [Double] {
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(delaySeconds * 1_000_000_000))
                    guard let self, UIApplication.shared.applicationState != .active else { return }
                    self.setNowPlayingMetadata()
                    self.updateNowPlayingProgress()
                }
            }
        }

        NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.assertAudioSession()
                self.updateNowPlayingProgress()
            }
        }
    }
}
