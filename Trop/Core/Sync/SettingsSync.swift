//
//  SettingsSync.swift
//  Trop
//

import Foundation
import Observation
import UIKit

/// Keeps the settings the same on every device with the sync code, including the desktop app.
/// `docs/settings-sync.md` explains the rules, which both apps follow.
@MainActor
@Observable
final class SettingsSync {
    static let shared = SettingsSync()

    enum State: Equatable {
        case idle, syncing
        case failed(String)
    }

    enum Reason {
        /// The app opened or came back online.
        case opened
        /// A setting may have changed here.
        case changed
        /// The person asked for it, or there's another code.
        case asked
    }

    private(set) var state = State.idle
    private(set) var lastSync: Date?

    @ObservationIgnored private var task: Task<Void, Never>?
    /// The code being synced.
    @ObservationIgnored private var running: String?
    @ObservationIgnored private var runsAgain = false
    @ObservationIgnored private var isWatching = false
    /// Waits a moment after a change, because a slider makes many.
    @ObservationIgnored private var changeTask: Task<Void, Never>?
    @ObservationIgnored private var backgroundTime = UIBackgroundTaskIdentifier.invalid

    private static let blobKey = "woofmusic.settings"
    private static let savedKey = "settingsSync.state"
    private static let changeDelay = Duration.seconds(2)
    /// Between the syncs that start when the app opens.
    private static let pause: TimeInterval = 60
    /// How many syncs can follow each other because the merged settings needed another change.
    private static let passes = 3

    /// What this iPhone remembers. It's only for the code with this name.
    private struct Saved: Codable {
        let codeName: String
        var sync = SyncState()
        var lastSync: Date?
    }

    private struct Format: Decodable {
        let format: Int
    }

    private init() {}

    // MARK: - Starting

    func start(_ reason: Reason) {
        SyncAccount.shared.reload()
        watchChanges()
        guard let code = SyncAccount.shared.code else {
            stop()
            lastSync = nil
            return
        }
        guard captureChange(reason, code: code), shouldBegin(reason, code: code) else { return }
        task?.cancel()
        begin(code)
    }

    /// Shows the saved last sync for the code; a `.changed` start also saves
    /// the settings as they are now. False when nothing really changed.
    private func captureChange(_ reason: Reason, code: String) -> Bool {
        var saved = load(code)
        if lastSync != saved.lastSync { lastSync = saved.lastSync }
        guard reason == .changed else { return true }
        let before = saved.sync
        saved.sync.capture(SyncedSetting.values(), defaults: SyncedSetting.defaults, now: Self.now)
        // A sync changes settings too, and those aren't new.
        guard saved.sync != before else { return false }
        save(saved)
        return true
    }

    /// Not for a lost code unless asked, not while the same code is syncing,
    /// and not when the app opens shortly after the last sync.
    private func shouldBegin(_ reason: Reason, code: String) -> Bool {
        if SyncAccount.shared.isLost, reason != .asked { return false }
        if running == code {
            // It may already be past the setting that just changed.
            if reason != .opened { runsAgain = true }
            return false
        }
        if reason == .opened, state == .idle, let lastSync, abs(lastSync.timeIntervalSinceNow) < Self.pause { return false }
        return true
    }

    /// Before the app closes, a change that's still waiting is saved and synced.
    func finishChanges() {
        guard changeTask != nil else { return }
        changeTask?.cancel()
        changeTask = nil
        start(.changed)
    }

    private func watchChanges() {
        guard !isWatching else { return }
        isWatching = true
        withObservationTracking {
            _ = SyncedSetting.values()
        } onChange: {
            Task { @MainActor in
                // This runs once for each tracking, so it starts again.
                self.isWatching = false
                self.watchChanges()
                self.waitThenSync()
            }
        }
    }

    private func waitThenSync() {
        changeTask?.cancel()
        changeTask = Task {
            try? await Task.sleep(for: Self.changeDelay)
            guard !Task.isCancelled else { return }
            changeTask = nil
            start(.changed)
        }
    }

    private func begin(_ code: String) {
        running = code
        runsAgain = false
        state = .syncing
        if backgroundTime == .invalid {
            backgroundTime = UIApplication.shared.beginBackgroundTask {
                MainActor.assumeIsolated { SettingsSync.shared.stop() }
            }
        }
        task = Task {
            var problem: Error?
            do {
                for _ in 0..<Self.passes {
                    guard try await sync(code) else { break }
                }
            } catch {
                problem = error
            }
            // A newer sync took over, or will: the code changed.
            guard !Task.isCancelled, code == SyncAccount.shared.code else { return }
            finish(code, problem)
        }
    }

    private func finish(_ code: String, _ problem: Error?) {
        running = nil
        if let problem {
            let error = problem as? SyncError ?? .unreadable
            state = .failed(error.localizedDescription)
            Log.settings.error("Settings sync: \(error.localizedDescription)")
            if error == .unknownCode { SyncAccount.shared.markLost(true, code: code) }
        } else {
            state = .idle
            SyncAccount.shared.markLost(false, code: code)
            if runsAgain {
                begin(code)
                return
            }
        }
        endBackgroundTime()
    }

    /// Also runs when iOS gives the app no more time. The next sync picks up from here.
    private func stop() {
        task?.cancel()
        task = nil
        running = nil
        state = .idle
        endBackgroundTime()
    }

    /// iOS closes an app that keeps this time too long.
    private func endBackgroundTime() {
        guard backgroundTime != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTime)
        backgroundTime = .invalid
    }

    // MARK: - One sync

    /// True when there's something new to sync at the end.
    private func sync(_ code: String) async throws -> Bool {
        var saved = load(code)
        let local = saved.sync.capture(SyncedSetting.values(), defaults: SyncedSetting.defaults, now: Self.now)
        save(saved)

        let merged = try await SyncBlob.update(
            Self.blobKey, code: code, isCurrent: { SyncAccount.shared.code == code },
            merge: { content -> (merged: SyncEntries, save: Data?) in
                let remote = try content.map { try Self.entries(in: $0) } ?? [:]
                let merged = SyncState.merge(local, remote)
                return (merged, merged == remote ? nil : try JSONEncoder().encode(SyncContent(values: merged)))
            }
        ).merged

        try Task.checkCancellation()
        guard code == SyncAccount.shared.code else { throw CancellationError() }
        // Read again: a setting may have changed during the sync.
        saved = load(code)
        let result = saved.sync.finish(
            SyncedSetting.values(), defaults: SyncedSetting.defaults, merged: merged, now: Self.now
        ) { key, value in
            SyncedSetting.change(key, to: value) != nil
        }
        // The settings first: if the app closed in between, the old ones would look like new changes.
        for (key, value) in result.changes { SyncedSetting.change(key, to: value)?() }
        saved.lastSync = .now
        lastSync = saved.lastSync
        save(saved)
        return result.needsSync
    }

    /// Throws if it can't be read, so nothing replaces it: a newer app may have written it.
    nonisolated private static func entries(in content: Data) throws -> SyncEntries {
        let format = try JSONDecoder().decode(Format.self, from: content).format
        guard format <= SyncContent.currentFormat else { throw SyncError.needsUpdate }
        return try JSONDecoder().decode(SyncContent.self, from: content).values
    }

    // MARK: - Saved state

    private static var now: Int { Int(Date.now.timeIntervalSince1970 * 1000) }

    private func load(_ code: String) -> Saved {
        let codeName = SyncBox.name(of: code)
        if let data = UserDefaults.standard.data(forKey: Self.savedKey),
           let saved = try? JSONDecoder().decode(Saved.self, from: data),
           saved.codeName == codeName { return saved }
        return Saved(codeName: codeName)
    }

    private func save(_ saved: Saved) {
        guard let data = try? JSONEncoder().encode(saved) else { return }
        UserDefaults.standard.set(data, forKey: Self.savedKey)
    }
}
