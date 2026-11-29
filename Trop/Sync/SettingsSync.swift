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
    /// The first one, and 3 more if other devices save at the same moment.
    private static let uploads = 4
    /// How many syncs can follow each other because the merged settings needed another change.
    private static let passes = 3

    /// What this iPhone remembers. It's only for the code with this name.
    private struct Saved: Codable {
        let codeName: String
        var sync = SyncState()
        var lastSync: Date?
    }

    private struct Sealed: Codable {
        var v = 1
        let box: String
    }

    private struct Upload: Encodable {
        let data: Sealed
        let baseVersion: Int
    }

    private struct Blob: Decodable {
        let data: Sealed
        let version: Int
    }

    private struct Conflict: Decodable {
        /// Nil if the data was deleted.
        let current: Blob?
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
        var saved = load(code)
        if lastSync != saved.lastSync { lastSync = saved.lastSync }
        if reason == .changed {
            let before = saved.sync
            saved.sync.capture(SyncedSetting.values(), defaults: SyncedSetting.defaults, now: Self.now)
            // A sync changes settings too, and those aren't new.
            guard saved.sync != before else { return }
            save(saved)
        }
        if SyncAccount.shared.isLost, reason != .asked { return }
        if running == code {
            // It may already be past the setting that just changed.
            if reason != .opened { runsAgain = true }
            return
        }
        if reason == .opened, state == .idle, let lastSync, abs(lastSync.timeIntervalSinceNow) < Self.pause { return }
        task?.cancel()
        begin(code)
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
        let path = "blobs/\(Self.blobKey)"
        var saved = load(code)
        let local = saved.sync.capture(SyncedSetting.values(), defaults: SyncedSetting.defaults, now: Self.now)
        save(saved)

        let answer = try await SyncAccount.shared.send(path, code: code, accepting: [404])
        var blob = answer.status == 404 ? nil : try JSONDecoder().decode(Blob.self, from: answer.data)
        var merged: SyncEntries = [:]
        for upload in 0...Self.uploads {
            let remote = try blob.map { try entries(in: $0, code: code) } ?? [:]
            merged = SyncState.merge(local, remote)
            if merged == remote { break }
            guard upload < Self.uploads else { throw SyncError.busy }
            try Task.checkCancellation()
            let body = try self.body(merged, code: code, baseVersion: blob?.version ?? 0)
            let answer = try await SyncAccount.shared.send(path, method: "PUT", code: code, body: body, accepting: [409])
            if answer.status != 409 { break }
            // Another device was faster.
            blob = try JSONDecoder().decode(Conflict.self, from: answer.data).current
        }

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

    private func body(_ entries: SyncEntries, code: String, baseVersion: Int) throws -> Data {
        let content = try JSONEncoder().encode(SyncContent(values: entries))
        let box = try SyncBox.seal(content, code: code, blobKey: Self.blobKey)
        return try JSONEncoder().encode(Upload(data: Sealed(box: box), baseVersion: baseVersion))
    }

    /// Throws if it can't be read, so nothing replaces it: a newer app may have written it.
    private func entries(in blob: Blob, code: String) throws -> SyncEntries {
        guard blob.data.v == 1 else { throw SyncError.needsUpdate }
        let content = try SyncBox.open(blob.data.box, code: code, blobKey: Self.blobKey)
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
