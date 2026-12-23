//
//  PlayerController+Mpv.swift
//  Trop
//

import Foundation
import Libmpv
import MediaPlayer
import Combine
import AVFoundation
import UIKit
import os

// MARK: - mpv lifecycle & event loop

extension PlayerController {
    func startMpv() {
        mpvAccessQueue.async { [weak self] in
            guard let self else { return }
            _ = setenv("MVK_CONFIG_LOG_LEVEL", "1", 1)
            guard let mpv = Self.createHandle() else { return }
            self._mpv = mpv
            Log.player.info("mpv handle published — event loop starting")

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.applyPlaybackSettings()
                if let url = self.pendingURL {
                    self.pendingURL = nil
                    Log.player.info("mpv ready: loading deferred stream")
                    let pauseValue = self.desiredPlaying ? "no" : "yes"
                    let speedValue = Self.fmt(PlaybackSpeed.shared.rate)
                    let pitchValue = Self.fmt(PlaybackSpeed.shared.pitchFactor)
                    _ = self.withMpv { mpv in
                        mpv_set_property_string(mpv, "pause", pauseValue)
                        mpv_set_property_string(mpv, "speed", speedValue)
                        mpv_set_property_string(mpv, "pitch", pitchValue)
                        return ["loadfile", url, "replace"].withUnsafeCArg { mpv_command(mpv, $0) }
                    }
                }
            }

            self.eventLoopThread = self.startEventLoop(mpv)
        }
    }

    nonisolated static func createHandle() -> OpaquePointer? {
        guard let mpv = mpv_create() else {
            Log.player.error("mpv_create failed")
            return nil
        }
        applyMpvStartupOptions(mpv)
        Log.player.info("mpv initializing...")
        let initResult = mpv_initialize(mpv)
        guard initResult >= 0 else {
            let errStr = String(cString: mpv_error_string(initResult))
            Log.player.error("mpv_initialize failed: \(initResult) (\(errStr))")
            mpv_destroy(mpv)
            return nil
        }
        Log.player.info("mpv initialized successfully")
        applyPostInitProperties(mpv)
        applyObservedProperties(mpv)
        return mpv
    }

    nonisolated func startEventLoop(_ mpv: OpaquePointer) -> Thread {
        let thread = Thread { [weak self] in
            guard let self else { return }
            self.isRunning = true
            self.eventLoop(mpv)
        }
        thread.name = "com.686udjie.PlayerController.eventLoop"
        thread.start()
        return thread
    }

    nonisolated private static func applyMpvStartupOptions(_ mpv: OpaquePointer) {
        mpv_set_option_string(mpv, "vo", "null")
        mpv_set_option_string(mpv, "vid", "no")
        mpv_set_option_string(mpv, "force-window", "no")
        mpv_set_option_string(mpv, "msg-level", "all=error")

        #if targetEnvironment(simulator)
        mpv_set_option_string(mpv, "hwdec", "no")
        mpv_set_option_string(mpv, "audio-exclusive", "no")
        #else
        mpv_set_option_string(mpv, "hwdec", "videotoolbox")
        mpv_set_option_string(mpv, "audio-exclusive", "yes")
        #endif

        mpv_set_option_string(mpv, "keep-open", "no")
        mpv_set_option_string(mpv, "cache", "yes")
        mpv_set_option_string(mpv, "cache-secs", "120")
        mpv_set_option_string(mpv, "demuxer-max-bytes", "200M")
        mpv_set_option_string(mpv, "gapless-audio", "yes")
    }

    nonisolated private static func applyPostInitProperties(_ mpv: OpaquePointer) {
        if let caPath = Bundle.main.path(forResource: "cacert", ofType: "pem") {
            mpv_set_property_string(mpv, "tls-ca-file", caPath)
            Log.player.info("mpv tls-ca-file set: \(caPath)")
        } else {
            Log.player.warning("mpv cacert.pem not found in main bundle")
        }
        let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15" +
            " (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
        mpv_set_property_string(mpv, "user-agent", userAgent)
    }

    nonisolated private static func applyObservedProperties(_ mpv: OpaquePointer) {
        mpv_observe_property(mpv, 0, "duration", MPV_FORMAT_DOUBLE)
    }

    nonisolated fileprivate func eventLoop(_ mpv: OpaquePointer) {
        // The file that the next events are about.
        var entry: Int64 = 0
        while isRunning {
            // Blocks until an event; deinit calls mpv_wakeup to end the loop.
            guard let event = mpv_wait_event(mpv, -1) else { continue }
            if event.pointee.event_id == MPV_EVENT_START_FILE, let data = event.pointee.data {
                entry = data.load(as: mpv_event_start_file.self).playlist_entry_id
            }
            // The crossfade deck reports to the crossfade only.
            guard mpv == _mpv else {
                handleDeckEvent(event)
                continue
            }
            switch event.pointee.event_id {
            case MPV_EVENT_NONE:
                break
            case MPV_EVENT_FILE_LOADED:
                handleFileLoaded(mpv, entry: entry)
            case MPV_EVENT_PROPERTY_CHANGE:
                handlePropertyChange(event)
            case MPV_EVENT_START_FILE:
                Log.player.debug("TRANSITION START_FILE")
            case MPV_EVENT_END_FILE:
                handleEndFile(event)
            case MPV_EVENT_IDLE where isCrossfading:
                // The outgoing song ended before the mix swapped decks: going
                // idle closed the audio session under the incoming deck.
                Task { @MainActor in self.restoreAudioOutput() }
            default:
                break
            }
        }
        if _mpv == mpv { _mpv = nil }
        mpv_destroy(mpv)
    }

    nonisolated private func handleDeckEvent(_ event: UnsafeMutablePointer<mpv_event>) {
        switch event.pointee.event_id {
        case MPV_EVENT_FILE_LOADED:
            spareHasAudio = true
            Task { @MainActor in Crossfade.shared.deckLoaded() }
        case MPV_EVENT_IDLE:
            guard spareHasAudio else { return }
            spareHasAudio = false
            Task { @MainActor in self.restoreAudioOutput() }
        case MPV_EVENT_END_FILE:
            guard let data = event.pointee.data,
                  data.load(as: mpv_event_end_file.self).reason == MPV_END_FILE_REASON_ERROR else { return }
            Task { @MainActor in Crossfade.shared.deckFailed() }
        default:
            break
        }
    }

    nonisolated private func handleFileLoaded(_ mpv: OpaquePointer, entry: Int64) {
        let aoPtr = mpv_get_property_string(mpv, "current-ao")
        if let aoPtr { mpv_free(aoPtr) }
        let deck = MpvDeck(handle: mpv)
        Task { @MainActor [weak self] in
            // A late event of a song that another one replaced, or that was stopped.
            guard let self, deck == self.activeDeck, entry >= self.lastEntry else { return }
            let loadedId = self.pendingVideoId
            let actuallyPlaying = self.unpauseIfWanted()
            Log.player.debug("TRANSITION FILE_LOADED videoId=\(loadedId ?? "nil") playing=\(actuallyPlaying)")
            self.playState.send(actuallyPlaying ? .playing : .paused)
            NowPlaying.shared.isPlaying = actuallyPlaying
            NowPlaying.shared.isLoadingTrack = false
            Task { await PlaybackStateService.shared.setPlaying(actuallyPlaying) }
            self.markLoaded(loadedId)
            SwitchFade.shared.incomingLoaded()
            self.assertAudioSession()
            self.setNowPlayingMetadata()
            let checkId = loadedId
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard self.currentVideoId == checkId else { return }
                self.updateNowPlayingArtwork()
                self.updateNowPlayingProgress()
            }
        }
    }

    /// Starts the loaded file when play is wanted; true when it is playing.
    /// On the main actor, like every pause: none can come in between and be undone.
    private func unpauseIfWanted() -> Bool {
        // A song that was loading when casting began stays paused on the phone.
        let shouldPlay = desiredPlaying && !CastController.shared.isCasting
        return withMpv { mpv -> Bool in
            var pauseFlag = Int32(1)
            mpv_get_property(mpv, "pause", MPV_FORMAT_FLAG, &pauseFlag)
            if pauseFlag != 0, shouldPlay {
                var unpause = Int32(0)
                mpv_set_property(mpv, "pause", MPV_FORMAT_FLAG, &unpause)
                mpv_get_property(mpv, "pause", MPV_FORMAT_FLAG, &pauseFlag)
            }
            return pauseFlag == 0
        } ?? false
    }

    /// The loaded song becomes the current one and jumps to a saved position meant for it.
    private func markLoaded(_ loadedId: String?) {
        if let loadedId {
            currentVideoId = loadedId
            pendingVideoId = nil
        }
        // It stays for a song that's still on its way.
        if let resume = resumeAfterLoad, resume.videoId == loadedId || resume.videoId != NowPlaying.shared.videoId {
            resumeAfterLoad = nil
            if resume.videoId == loadedId { seek(to: resume.time) }
        }
    }

    /// A song ended or failed: hand over to the mix, or stop and let `NowPlaying` advance.
    private func fileEnded(videoId: String?, isEof: Bool, isError: Bool) {
        if isError || isEof { NowPlaying.shared.isLoadingTrack = false }
        if isError, videoId != nil {
            Task { await PlaybackStateService.shared.stopTracking() }
        }
        if isEof, isCrossfading, !Crossfade.shared.hasPromoted {
            Crossfade.shared.outgoingEnded()
        } else if isEof {
            Crossfade.shared.finishNow()
            playState.send(.stopped)
            NowPlaying.shared.stopped(videoId: videoId, isEof: true)
        } else if isError {
            SwitchFade.shared.end()
            currentVideoId = nil
            playState.send(.stopped)
            NowPlaying.shared.stopped(videoId: videoId, isEof: false)
        } else {
            Log.player.debug("END_FILE non-EOF ignored for auto-advance")
        }
    }

    nonisolated private func handlePropertyChange(_ event: UnsafeMutablePointer<mpv_event>) {
        guard let prop = event.pointee.data?.load(as: mpv_event_property.self),
              let namePtr = prop.name else { return }
        let name = String(cString: namePtr)

        if name == "duration", prop.format == MPV_FORMAT_DOUBLE {
            let newDur: Double = prop.data?.load(as: Double.self) ?? 0
            if newDur > 0 {
                Task { @MainActor in
                    guard !self.isLiveStream else { return }
                    NowPlaying.shared.duration = newDur
                    self.setNowPlayingMetadata()
                }
            }
        }
    }

    nonisolated private func handleEndFile(_ event: UnsafeMutablePointer<mpv_event>) {
        guard let data = event.pointee.data else { return }
        let endFile = data.load(as: mpv_event_end_file.self)
        let reason = endFile.reason
        let isEof = reason == MPV_END_FILE_REASON_EOF
        let isError = reason == MPV_END_FILE_REASON_ERROR
        // A stream that fails before FILE_LOADED only has a pending id.
        let stoppedVideoId = isError ? (self.pendingVideoId ?? self.currentVideoId) : self.currentVideoId
        Task { @MainActor [weak self] in
            guard let self else { return }
            let videoId = stoppedVideoId
            Log.player.debug(
                "TRANSITION END_FILE reason=\(reason.rawValue) isEof=\(isEof) isError=\(isError) stoppedVideoId=\(videoId ?? "nil")"
            )
            self.fileEnded(videoId: videoId, isEof: isEof, isError: isError)
        }
    }
}
