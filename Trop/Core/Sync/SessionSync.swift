//
//  SessionSync.swift
//  Trop
//

import Foundation
import Observation

/// Saves what this iPhone last played on Woof Cloud, and reads what another device saved.
/// `docs/devices.md` explains the rules. `Devices` says when to save and read.
@MainActor
@Observable
final class SessionSync {
    static let shared = SessionSync()

    /// The last one read or saved, from any device.
    private var last: SavedSession?
    /// The `at` of the offer that was closed.
    private var hiddenAt = UserDefaults.standard.integer(forKey: SessionSync.hiddenKey)

    @ObservationIgnored private var code: String?
    /// What Woof Cloud last held, so a save doesn't read it first. Nil when that isn't known.
    @ObservationIgnored private var known: (content: Data?, version: Int)?
    /// Not saved yet. It stays until Woof Cloud answers.
    @ObservationIgnored private var unsaved: SavedSession?
    @ObservationIgnored private var mustRead = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var timer: Task<Void, Never>?

    /// What this iPhone did when it was last recorded.
    @ObservationIgnored private var recorded: DeviceQueue?
    @ObservationIgnored private var recordedAt = ContinuousClock.now
    @ObservationIgnored private var songId: String?
    @ObservationIgnored private var wasPlaying = false
    /// The last song that really played here.
    @ObservationIgnored private var playedId: String?

    private static let blobKey = "woofmusic.session"
    private static let hiddenKey = "devices.hiddenSession"
    /// While music plays.
    private static let interval = Duration.seconds(5 * 60)
    /// Skipping several songs saves only the last one.
    private static let delay = Duration.seconds(2)
    /// A paused song's position can still change a little.
    private static let samePlace: Double = 1

    private init() {}

    /// Forgets what belongs to the code before.
    func use(_ newCode: String?) {
        task?.cancel()
        task = nil
        timer?.cancel()
        code = newCode
        known = nil
        last = nil
        unsaved = nil
        mustRead = false
        startOver()
    }

    /// What plays next here is new, even if this iPhone played the same song before.
    func startOver() {
        songId = nil
        recorded = nil
        playedId = nil
    }

    // MARK: - This iPhone's session

    /// Records what plays here when the song changes, when it stops, and every 5 minutes while it plays.
    /// `isLeaving` also records anything else that changed, and saves it at once.
    func record(isLeaving: Bool = false) {
        let devices = Devices.shared
        guard code != nil, !devices.isArriving, let id = devices.sharedSongId else { return }
        let isPlaying = devices.isPlaying
        guard hasPlayed(id, isPlaying: isPlaying) else { return }
        let isNew = changed(to: id, isPlaying: isPlaying)
        if isNew || isDue(isPlaying) || isLeaving, let queue = devices.queue, isPlaying || !isRecorded(queue) {
            save(queue)
        }
        if isLeaving { sync() }
    }

    /// A restored song that hasn't played doesn't count.
    private func hasPlayed(_ id: String, isPlaying: Bool) -> Bool {
        guard playedId != id else { return true }
        guard isPlaying, !NowPlaying.shared.isLoadingTrack, PlayerController.shared.isAudible else { return false }
        playedId = id
        return true
    }

    /// True when the song changed or just stopped.
    private func changed(to id: String, isPlaying: Bool) -> Bool {
        let isNew = id != songId || (wasPlaying && !isPlaying)
        songId = id
        wasPlaying = isPlaying
        return isNew
    }

    private func isDue(_ isPlaying: Bool) -> Bool {
        isPlaying && recordedAt.duration(to: .now) >= Self.interval
    }

    private func save(_ queue: DeviceQueue) {
        recorded = queue
        recordedAt = .now
        // After `unsaved` too: with the same `at`, the second one would be dropped.
        let at = SavedSession.newAt(after: [last, unsaved], now: Self.now)
        unsaved = SavedSession(at: at, device: Devices.shared.me, queue: queue)
        sync(after: Self.delay)
    }

    nonisolated private static var now: Int { Int(Date().timeIntervalSince1970 * 1000) }

    /// A song that's still paused keeps its `at`.
    private func isRecorded(_ queue: DeviceQueue) -> Bool {
        guard var recorded, abs((recorded.position ?? 0) - (queue.position ?? 0)) < Self.samePlace else { return false }
        recorded.position = queue.position
        return recorded == queue
    }

    // MARK: - Another device's session

    /// What can go on here, unless its device is connected or something plays here.
    var offer: SavedSession? {
        let now = Self.now
        guard let last, unsaved?.replaces(last, now: now) != true,
              last.isOffered(to: Devices.shared.me.id, at: now, hiddenAt: hiddenAt) else { return nil }
        return last
    }

    /// Until another one is saved.
    func hide(_ session: SavedSession) {
        hiddenAt = session.at
        UserDefaults.standard.set(hiddenAt, forKey: Self.hiddenKey)
    }

    func read() {
        mustRead = true
        sync()
    }

    // MARK: - Woof Cloud

    /// Reads if it must, and saves what isn't saved yet. After a failure, the next call tries again.
    func sync(after wait: Duration = .zero) {
        timer?.cancel()
        guard wait == .zero else {
            timer = Task {
                try? await Task.sleep(for: wait)
                guard !Task.isCancelled else { return }
                sync()
            }
            return
        }
        guard task == nil, let code else { return }
        task = Task {
            while mustRead || unsaved != nil {
                let isDone = await update(code)
                guard !Task.isCancelled else { return }
                guard isDone else { break }
            }
            task = nil
        }
    }

    /// False if Woof Cloud didn't answer, or doesn't know the code any more.
    private func update(_ code: String) async -> Bool {
        let mine = unsaved
        let current = mustRead ? nil : known
        mustRead = false
        do {
            let (merged, version) = try await SyncBlob.update(
                Self.blobKey, code: code, known: current, isCurrent: { SyncAccount.shared.code == code },
                merge: { try Self.merge($0, mine: mine) }
            )
            guard !Task.isCancelled else { return false }
            known = (merged.content, version)
            if last != merged.session { last = merged.session }
        } catch {
            guard dropsUnsaved(after: error, code: code) else { return false }
        }
        // There may be a newer one by now.
        if let mine, unsaved?.at == mine.at { unsaved = nil }
        return true
    }

    /// The session Woof Cloud ends up with and its content, plus what to save:
    /// this iPhone's session when it replaces the saved one, else nothing.
    nonisolated private static func merge(
        _ content: Data?, mine: SavedSession?
    ) throws -> (merged: (session: SavedSession?, content: Data?), save: Data?) {
        let saved = try content.map { try open($0) }
        guard let mine, mine.replaces(saved, now: now) else { return ((saved, content), nil) }
        let new = try JSONEncoder().encode(mine)
        return ((mine, new), new)
    }

    /// After a failed update: false when it can be tried again (no answer, busy,
    /// unknown code, or cancelled); true when the session can't be read or saved
    /// and this iPhone's unsaved one is dropped.
    private func dropsUnsaved(after error: Error, code: String) -> Bool {
        guard !Task.isCancelled else { return false }
        known = nil
        switch error as? SyncError {
        case .noAnswer, .busy:
            // The next one reads it first.
            return false
        case .unknownCode:
            SyncAccount.shared.markLost(true, code: code)
            return false
        default:
            Log.player.error("Devices: saved session: \(error.localizedDescription)")
            last = nil
            return true
        }
    }

    nonisolated private static func open(_ data: Data) throws -> SavedSession {
        guard let session = SavedSession(data) else { throw SyncError.unreadable }
        return session
    }
}
