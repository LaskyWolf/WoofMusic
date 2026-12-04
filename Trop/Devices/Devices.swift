//
//  Devices.swift
//  Trop
//

import Combine
import Foundation
import Observation
import UIKit

/// The other devices with this sync code: what they play, controlling it, and moving the music between them.
/// `docs/devices.md` explains the rules, which the desktop app follows too.
@MainActor
@Observable
final class Devices {
    static let shared = Devices()

    /// A `take` or `queue` that someone sent from here, until the music has moved or can't.
    private struct Request {
        let id: String
        let device: String
        /// The music comes to this iPhone.
        let isTake: Bool
        /// The other device has the queue, and its song is loading there.
        var isAccepted = false
        let start = ContinuousClock.now
    }

    /// A queue from another device whose song hasn't started here yet.
    private struct Arrival {
        let id: String
        let device: String
        let songId: String
        let start = ContinuousClock.now
        /// Its song may already be loaded here, so loading must begin before it can be done.
        var hasBegunLoading = false
        var hasLoaded = false
    }

    /// A queue that has started here. The other device hasn't said that it paused.
    private struct Moved {
        let id: String
        let device: String
        let start = ContinuousClock.now
        /// Nil if it must be told now.
        var told: ContinuousClock.Instant?
    }

    /// A `take`, `queue` or `command` that another device may still answer.
    private struct Sent {
        let type: DeviceMessage.Kind
        let device: String
        /// `firstIds` of a queue, until the first `playing`. This iPhone pauses then, if it plays one of them.
        var songIds: Set<String> = []
        let time = ContinuousClock.now
    }

    /// What the others show for this iPhone.
    private struct Told {
        let songId: String?
        let isPlaying: Bool
        let position: Double
        let duration: Double
        let time = ContinuousClock.now
    }

    private(set) var others: [RemoteDevice] = []
    /// The music from a device that isn't connected. The bar shows it when it shows no device.
    private(set) var offer: SavedSession?
    private var barId: String?
    private var openedAt: ContinuousClock.Instant?
    private var request: Request?
    private var arrival: Arrival?

    var isConnected: Bool { openedAt != nil }
    /// The device that the bar shows.
    var inBar: RemoteDevice? { others.first { $0.id == barId } }
    var isMoving: Bool { request != nil || arrival != nil }
    var isMovingHere: Bool { isArriving || request?.isTake == true }
    /// Until the song of another device's queue has started, no other one may start here.
    var isArriving: Bool { arrival != nil }

    func isSending(to id: String) -> Bool {
        request?.device == id && request?.isTake == false
    }

    @ObservationIgnored private(set) var me: Device
    /// Nil also when Woof Cloud doesn't know it any more.
    @ObservationIgnored private var code: String?
    @ObservationIgnored private var isAppOpen = false
    @ObservationIgnored private var connection: DeviceConnection?
    /// Also when the connection began.
    @ObservationIgnored private var lastHeard = ContinuousClock.now
    @ObservationIgnored private var lastPing = ContinuousClock.now
    /// When something may have broken the connection. Nil once anything has come since.
    @ObservationIgnored private var checkedAt: ContinuousClock.Instant?
    @ObservationIgnored private var networkChanges = 0
    @ObservationIgnored private var nextTry = ContinuousClock.now
    @ObservationIgnored private var retryDelay = Devices.firstRetryDelay
    /// The messages of this connection.
    @ObservationIgnored private var seen: Set<String> = []
    /// By the messages' ids. They stay after a disconnection.
    @ObservationIgnored private var sent: [String: Sent] = [:]
    @ObservationIgnored private var moves: [Moved] = []
    @ObservationIgnored private var told: Told?
    /// By then, the other devices have had time to say what they play.
    @ObservationIgnored private var offersFrom = ContinuousClock.now
    /// What went wrong while the app wasn't open.
    @ObservationIgnored private var unseenProblem: (title: String, message: String)?
    /// Runs for as long as this iPhone should be connected.
    @ObservationIgnored private var ticking: Task<Void, Never>?
    @ObservationIgnored private var leaving: Task<Void, Never>?
    @ObservationIgnored private var backgroundTime = UIBackgroundTaskIdentifier.invalid

    private static let idKey = "devices.id"
    private static let connectTime = Duration.seconds(15)
    private static let pingInterval = Duration.seconds(30)
    private static let maxSilence = Duration.seconds(75)
    private static let firstRetryDelay = Duration.seconds(2)
    /// Also how long a connection must last for the delay to start over.
    private static let lastRetryDelay = Duration.seconds(60)
    private static let oldServerDelay = Duration.seconds(60 * 60)
    private static let stateInterval = Duration.seconds(20)
    /// Further than this from where the others show the song is a seek, in seconds.
    private static let seekThreshold: Double = 2
    /// How long an open connection has to answer after something may have broken it.
    private static let checkTime = Duration.seconds(5)
    private static let answerTime = Duration.seconds(15)
    /// From sending a queue that was accepted.
    private static let movingTime = Duration.seconds(30)
    /// How long the song of a queue has to start here.
    private static let arrivalTime = Duration.seconds(25)
    private static let arrivalCheck = Duration.milliseconds(250)
    private static let movedInterval = Duration.seconds(3)
    private static let movedTime = Duration.seconds(60)
    /// Covers `arrivalTime` and `movedTime` together.
    private static let sentTime = Duration.seconds(90)
    private static let offerTime = Duration.seconds(3)
    /// How long it stays connected in the background without playing.
    private static let stayTime = Duration.seconds(25)
    /// Enough of iOS's background time, in seconds, to say `bye`.
    private static let lastBackgroundTime: TimeInterval = 3
    /// For `bye` to leave before the connection closes.
    private static let byeTime = Duration.milliseconds(500)
    /// Woof Cloud closes a connection with this code when one with the same id opens.
    private static let replacedCode = 4000

    private init() {
        me = Self.newDevice(id: UserDefaults.standard.string(forKey: Self.idKey) ?? UUID().uuidString)
    }

    private static func newDevice(id: String) -> Device {
        UserDefaults.standard.set(id, forKey: idKey)
        return Device(id: id, name: String(UIDevice.current.name.prefix(Device.maxNameLength)), kind: "phone")
    }

    // MARK: - Connecting

    /// Stays connected whenever it should, from now on.
    func start() {
        watch()
        update()
    }

    func setAppOpen(_ isOpen: Bool) {
        guard isOpen != isAppOpen else { return }
        isAppOpen = isOpen
        update()
        guard isOpen else {
            SessionSync.shared.record(isLeaving: true)
            return
        }
        offersFrom = .now.advanced(by: isConnected ? Self.offerTime : Self.connectTime)
        checkConnection()
        if let unseenProblem {
            self.unseenProblem = nil
            showProblem(unseenProblem.title, unseenProblem.message)
        }
    }

    private func watch() {
        withObservationTracking {
            let np = NowPlaying.shared
            _ = np.videoId
            _ = np.isPlaying
            _ = np.isLoadingTrack
            _ = SettingsStore.shared.isIncognito
            _ = SyncAccount.shared.code
            _ = SyncAccount.shared.isLost
            _ = Connectivity.shared.changes
        } onChange: {
            Task { @MainActor in
                // This runs once for each tracking, so it starts again.
                self.watch()
                self.update()
            }
        }
    }

    private func update() {
        followAccount()
        if networkChanges != Connectivity.shared.changes {
            networkChanges = Connectivity.shared.changes
            checkConnection()
        }
        SessionSync.shared.record()
        guard code != nil, isAppOpen || isPlaying else {
            leaveSoon()
            return
        }
        stayConnected()
    }

    /// A new sync code (or none) starts over: the old room is left and nothing sent counts.
    private func followAccount() {
        let account = SyncAccount.shared
        let newCode = account.isLost ? nil : account.code
        guard newCode != code else { return }
        leave()
        code = newCode
        sent = [:]
        moves = []
        SessionSync.shared.use(newCode)
        checkConnection()
    }

    /// Calls off a pending leave and keeps the one-second tick running.
    private func stayConnected() {
        if leaving != nil {
            leaving?.cancel()
            leaving = nil
            endBackgroundTime()
        }
        guard ticking == nil else {
            tick()
            return
        }
        ticking = Task {
            while !Task.isCancelled {
                tick()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// After a failure the next try is now, and an open connection must answer soon.
    private func checkConnection() {
        nextTry = .now
        retryDelay = Self.firstRetryDelay
        if connection != nil {
            checkedAt = .now
            if isConnected { ping() }
        }
        SessionSync.shared.read()
    }

    /// Saves the session first. Until it leaves, the other devices can still control this iPhone.
    private func leaveSoon() {
        guard ticking != nil, leaving == nil else { return }
        if backgroundTime == .invalid {
            backgroundTime = UIApplication.shared.beginBackgroundTask {
                MainActor.assumeIsolated {
                    Devices.shared.leave()
                    Devices.shared.endBackgroundTime()
                }
            }
        }
        SessionSync.shared.record(isLeaving: true)
        leaving = Task {
            let start = ContinuousClock.now
            while start.duration(to: .now) < Self.stayTime,
                  UIApplication.shared.backgroundTimeRemaining > Self.lastBackgroundTime {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
            }
            leave()
        }
    }

    private func leave() {
        leaving?.cancel()
        leaving = nil
        ticking?.cancel()
        ticking = nil
        send(DeviceMessage(type: .bye, from: me.id))
        let old = dropConnection()
        others = []
        offer = nil
        barId = nil
        request = nil
        Task {
            try? await Task.sleep(for: Self.byeTime)
            old?.close()
            if leaving == nil { endBackgroundTime() }
        }
    }

    /// iOS closes an app that keeps this time too long.
    private func endBackgroundTime() {
        guard backgroundTime != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTime)
        backgroundTime = .invalid
    }

    private func connect(_ code: String) {
        let new = DeviceConnection(request: SyncAccount.liveRequest(code: code, deviceId: me.id), code: code)
        connection = new
        lastHeard = .now
        checkedAt = nil
        Task {
            for await event in new.events {
                guard connection === new else { return }
                handle(event)
            }
        }
    }

    @discardableResult
    private func dropConnection() -> DeviceConnection? {
        let old = connection
        connection = nil
        if let openedAt, openedAt.duration(to: .now) >= Self.lastRetryDelay { retryDelay = Self.firstRetryDelay }
        openedAt = nil
        checkedAt = nil
        return old
    }

    private func ping() {
        lastPing = .now
        connection?.ping()
    }

    private func handle(_ event: DeviceConnection.Event) {
        lastHeard = .now
        checkedAt = nil
        switch event {
        case .opened:
            openedAt = .now
            lastPing = .now
            offersFrom = .now.advanced(by: Self.offerTime)
            seen = []
            told = nil
            for index in moves.indices { moves[index].told = nil }
            SessionSync.shared.read()
            var hello = DeviceMessage(type: .hello, from: me.id)
            hello.device = me
            send(hello)
        case .received(let data):
            guard let data, let message = try? JSONDecoder().decode(DeviceMessage.self, from: data) else { return }
            receive(message)
        case .closed(let code):
            Log.player.info("Devices: connection closed, code \(code ?? 0)")
            dropConnection()
            // Nothing to wait for if the first try failed.
            offersFrom = min(offersFrom, .now)
            if code == Self.replacedCode {
                // Another device has this id, for example after a backup was restored. This one gets its own.
                me = Self.newDevice(id: UUID().uuidString)
                retryDelay = Self.firstRetryDelay
            }
            retryLater(after: code)
        }
        tick()
    }

    private func retryLater(after code: Int?) {
        let now = ContinuousClock.now
        switch code {
        case 401:
            // All syncing stops: marking the code as lost also ends this.
            nextTry = now.advanced(by: Self.lastRetryDelay)
            if let syncCode = self.code { SyncAccount.shared.markLost(true, code: syncCode) }
        case 404:
            nextTry = now.advanced(by: Self.oldServerDelay)
        default:
            nextTry = now.advanced(by: retryDelay)
            retryDelay = min(retryDelay * 2, Self.lastRetryDelay)
        }
    }

    /// Runs every second, and after everything that may change what the others should know.
    private func tick() {
        let now = ContinuousClock.now
        if let checkedAt, checkedAt.duration(to: now) >= Self.checkTime {
            // The next one opens at once.
            dropConnection()?.close()
            nextTry = now
        }
        keepConnection(at: now)
        expireRequest(at: now)
        confirmMoves(at: now)
        tellState()
        SessionSync.shared.record()
        refreshBar(at: now)
    }

    /// Closes a silent connection, pings a quiet one, or opens a new one when it's time.
    private func keepConnection(at now: ContinuousClock.Instant) {
        if let connection {
            if lastHeard.duration(to: now) >= (isConnected ? Self.maxSilence : Self.connectTime) {
                connection.close()
            } else if isConnected, lastPing.duration(to: now) >= Self.pingInterval {
                ping()
            }
        } else if let code, now >= nextTry {
            connect(code)
        }
    }

    /// Drops a request that waited too long. Only an unanswered one is a problem to show.
    private func expireRequest(at now: ContinuousClock.Instant) {
        guard let request, request.start.duration(to: now) >= (request.isAccepted ? Self.movingTime : Self.answerTime)
        else { return }
        self.request = nil
        if !request.isAccepted {
            showProblem("\(name(of: request.device)) didn’t answer", "Open Woof Music on it, then try again.")
        }
    }

    private func refreshBar(at now: ContinuousClock.Instant) {
        // Every change here redraws the bar.
        if others.contains(where: { $0.isGone(at: now) }) {
            others.removeAll { $0.isGone(at: now) }
            SessionSync.shared.read()
        }
        let new = isConnected ? RemoteDevice.forBar(others, at: now)?.id : nil
        if new != barId { barId = new }
        let newOffer = possibleOffer(at: now)
        if newOffer != offer { offer = newOffer }
    }

    private func possibleOffer(at now: ContinuousClock.Instant) -> SavedSession? {
        guard barId == nil, now >= offersFrom, !isPlaying, !isMoving, let session = SessionSync.shared.offer,
              !others.contains(where: { $0.id == session.device.id }) else { return nil }
        return session
    }

    // MARK: - Messages

    private func send(_ message: DeviceMessage) {
        guard isConnected, let connection, let data = try? JSONEncoder().encode(message) else { return }
        connection.send(data)
        guard let device = message.to, [.take, .queue, .command].contains(message.type) else { return }
        sent = sent.filter { $0.value.time.duration(to: .now) < Self.sentTime }
        sent[message.id] = Sent(type: message.type, device: device, songIds: message.contents?.firstIds ?? [])
    }

    /// Nil if this iPhone didn't send it to that device, or too long ago.
    private func sentMessage(_ id: String, to device: String) -> Sent? {
        guard let message = sent[id], message.device == device,
              message.time.duration(to: .now) < Self.sentTime else { return nil }
        return message
    }

    /// For `got`, `playing` and `paused`.
    private func send(_ type: DeviceMessage.Kind, queue: String, to device: String) {
        var message = DeviceMessage(type: type, from: me.id, to: device)
        message.queue = queue
        send(message)
    }

    private func fail(_ reason: DeviceMessage.Reason, answering id: String, from device: String) {
        var answer = DeviceMessage(type: .failed, from: me.id, to: device)
        answer.re = id
        answer.reason = reason
        send(answer)
    }

    private func receive(_ message: DeviceMessage) {
        guard message.from != me.id, message.to == nil || message.to == me.id,
              seen.insert(message.id).inserted else { return }
        let now = ContinuousClock.now
        let index = others.firstIndex { $0.id == message.from }
        if let index { others[index].heard = now }
        switch message.type {
        case .hello, .state:
            // A device speaks only for itself.
            guard let device = message.device, device.id == message.from else { return }
            var other = index.map { others[$0] } ?? RemoteDevice(device, at: now)
            other.device = device
            if message.type == .state {
                other.update(with: message, at: now)
            } else {
                // It wants this iPhone's state.
                told = nil
            }
            if let index {
                others[index] = other
            } else {
                others.append(other)
            }
        case .bye:
            others.removeAll { $0.id == message.from }
            SessionSync.shared.read()
        case .command, .take, .queue, .got, .playing, .paused, .failed:
            if message.to == me.id { answer(message) }
        }
    }

    private func answer(_ message: DeviceMessage) {
        switch message.type {
        case .command:
            if let action = message.action { obey(action, message) }
        case .take:
            if let reason = refusal {
                fail(reason, answering: message.id, from: message.from)
            } else {
                sendQueue(to: message.from, answering: message.id)
            }
        case .queue:
            play(message)
        case .got:
            if request?.id == message.queue, request?.device == message.from { request?.isAccepted = true }
        case .playing:
            if let queue = message.queue { queueStarted(queue, on: message.from) }
        case .paused:
            moves.removeAll { $0.id == message.queue && $0.device == message.from }
        case .failed:
            if let reason = message.reason, let id = message.re { showFailure(reason, of: message.from, answering: id) }
        case .hello, .state, .bye:
            break
        }
    }

    private func obey(_ action: DeviceMessage.Action, _ message: DeviceMessage) {
        guard action == .pause || !ListenTogether.shared.isGuest else {
            fail(.busy, answering: message.id, from: message.from)
            return
        }
        let np = NowPlaying.shared
        let player = PlayerController.shared
        guard np.videoId != nil else { return }
        switch action {
        case .play:
            if player.isPaused { player.setPaused(false) }
        case .pause:
            // Even if it's paused: it may be waiting for a phone call to end.
            player.setPaused(true)
        case .next:
            np.playNext()
        case .previous:
            np.playPrevious()
        case .seek:
            guard let position = message.position, !np.isLoadingTrack, np.duration > 0 else { return }
            player.seek(to: min(max(position, 0), np.duration))
        }
    }

    /// `action` is for the bar's buttons, so it's never `seek`.
    func command(_ action: DeviceMessage.Action, on id: String) {
        var message = DeviceMessage(type: .command, from: me.id, to: id)
        message.action = action
        send(message)
    }

    // MARK: - This iPhone's music

    private var song: SongItem? {
        let np = NowPlaying.shared
        guard let song = np.currentSong, song.videoId == np.videoId else { return nil }
        return song
    }

    /// While a song loads, whether it will play.
    var isPlaying: Bool {
        let np = NowPlaying.shared
        return np.isLoadingTrack ? !PlayerController.shared.pausedWhileLoading : np.isPlaying
    }

    /// Until a song has loaded, where it will start.
    private var position: Double {
        let np = NowPlaying.shared
        if let resume = PlayerController.shared.resumeAfterLoad, resume.videoId == np.videoId { return resume.time }
        return np.isLoadingTrack ? 0 : max(0, np.currentTime)
    }

    /// Sends this iPhone's state, unless the others already show it.
    private func tellState() {
        guard isConnected else { return }
        // Incognito doesn't leave this iPhone.
        let song = SettingsStore.shared.isIncognito ? nil : self.song
        let new = toldState(of: song)
        if let told, isShown(new, after: told) { return }
        told = new
        var state = DeviceMessage(type: .state, from: me.id)
        state.device = me
        state.song = .some(song.map { DeviceSong($0) })
        state.playing = new.isPlaying
        state.position = new.position
        state.duration = new.duration
        send(state)
    }

    /// What the others should show for this song. Without a song, nothing plays.
    private func toldState(of song: SongItem?) -> Told {
        let np = NowPlaying.shared
        let songDuration = np.duration > 0 && !np.isLoadingTrack ? np.duration : Double(song?.duration ?? 0)
        return Told(
            songId: song?.videoId,
            isPlaying: song != nil && isPlaying,
            position: song == nil ? 0 : position,
            duration: song == nil ? 0 : songDuration
        )
    }

    private func isShown(_ new: Told, after old: Told) -> Bool {
        let elapsed = old.time.duration(to: new.time)
        let shown = old.position + (old.isPlaying ? elapsed / Duration.seconds(1) : 0)
        return elapsed < Self.stateInterval
            && old.songId == new.songId
            && old.isPlaying == new.isPlaying
            && abs(old.duration - new.duration) < 1
            && abs(shown - new.position) < Self.seekThreshold
    }

    /// Its id, if other devices can have it.
    var sharedSongId: String? { refusal == nil ? song?.videoId : nil }

    /// What another device would play. A song that has ended starts over.
    var queue: DeviceQueue? {
        let np = NowPlaying.shared
        guard let song else { return nil }
        let (songs, index) = DeviceMessage.songsToSend(np.queueSongs.map { DeviceSong($0) }, current: np.queueIndex)
        let length = np.duration > 0 ? np.duration : Double(song.duration)
        let hasEnded = PlayerController.shared.playState.value == .stopped && length > 0 && position >= length - 1
        return DeviceQueue(
            songs: songs,
            index: index,
            position: hasEnded ? 0 : position,
            shuffle: np.isShuffleOn,
            repeat: np.isRepeatOn
        )
    }
}

// MARK: - Moving the music

extension Devices {
    /// Why this iPhone's music can't go to another device. Nil if it can.
    private var refusal: DeviceMessage.Reason? {
        if ListenTogether.shared.isGuest { return .busy }
        guard let song, !SettingsStore.shared.isIncognito else { return .empty }
        return LocalSong.isLocal(song.videoId) ? .local : nil
    }

    func playHere(from id: String) {
        guard isConnected, !isMoving else { return }
        guard !ListenTogether.shared.isGuest else {
            showGuestProblem()
            return
        }
        let take = DeviceMessage(type: .take, from: me.id, to: id)
        request = Request(id: take.id, device: id, isTake: true)
        send(take)
    }

    func play(on id: String) {
        guard isConnected, !isMoving else { return }
        switch refusal {
        case nil:
            if let queue = sendQueue(to: id) { request = Request(id: queue, device: id, isTake: false) }
        case .busy:
            showProblem("You’re in Listen Together", "Leave the room to move your music.")
        case .local:
            showProblem("This song can’t move", "It’s a file on this iPhone.")
        case .empty:
            showNothingToMove()
        case .start:
            // Only for a queue that couldn't start, so never a refusal.
            break
        }
    }

    /// Incognito hides the song from the other devices, so it can't move either.
    private func showNothingToMove() {
        if SettingsStore.shared.isIncognito {
            showProblem("Incognito is on", "Turn it off to move your music.")
        } else {
            showProblem("Nothing to move", "Play a song first.")
        }
    }

    /// Returns the message's id. `take` is the one it answers.
    @discardableResult
    private func sendQueue(to device: String, answering take: String? = nil) -> String? {
        guard let queue else { return nil }
        var message = DeviceMessage(type: .queue, from: me.id, to: device)
        message.re = take
        message.contents = queue
        send(message)
        return message.id
    }

    /// Another device plays the queue with this id. It says so until it gets an answer.
    private func queueStarted(_ id: String, on device: String) {
        if request?.id == id, request?.device == device {
            request = nil
            Haptics.success()
        }
        // Only the first time: someone may have pressed Play since.
        if let songIds = sentMessage(id, to: device)?.songIds {
            sent[id]?.songIds = []
            // Even if it's paused: it may be waiting for a phone call to end.
            if let current = NowPlaying.shared.videoId, songIds.contains(current) { PlayerController.shared.setPaused(true) }
        }
        send(.paused, queue: id, to: device)
    }

    /// Plays another device's queue. That device goes on playing until its song starts here.
    private func play(_ message: DeviceMessage) {
        // A late answer must not start music that nobody waits for.
        let isAnswer = answersRequest(message)
        guard isAnswer || message.re == nil else { return }
        guard !ListenTogether.shared.isGuest else {
            if isAnswer { request = nil }
            fail(.busy, answering: message.id, from: message.from)
            return
        }
        guard let queue = message.contents, let songId = queue.song?.id else { return }
        if isAnswer { request = nil }
        send(.got, queue: message.id, to: message.from)
        let id = message.id
        arrival = Arrival(id: id, device: message.from, songId: songId)
        start(queue, afterResolve: { self.startedLoading(id) })
        // `tick` stops when this iPhone disconnects, but the time limit stays.
        Task {
            while arrival?.id == id {
                try? await Task.sleep(for: Self.arrivalCheck)
                finishArrival()
            }
        }
    }

    /// Whether the message answers this iPhone's pending `take`.
    private func answersRequest(_ message: DeviceMessage) -> Bool {
        request.map { $0.isTake && $0.id == message.re && $0.device == message.from } ?? false
    }

    /// Goes on with the saved session. Its device isn't connected, so there's nobody to ask.
    func playOffer() {
        guard let offer, !isMoving else { return }
        guard !ListenTogether.shared.isGuest else {
            showGuestProblem()
            return
        }
        start(offer.queue)
    }

    func hideOffer() {
        if let offer { SessionSync.shared.hide(offer) }
        offer = nil
    }

    private func start(_ queue: DeviceQueue, afterResolve: (() -> Void)? = nil) {
        guard let songId = queue.song?.id else { return }
        let np = NowPlaying.shared
        np.setQueue(queue.songs.map(\.item), startIndex: queue.index)
        np.isShuffleOn = queue.shuffle ?? false
        np.isRepeatOn = queue.repeat ?? false
        SessionSync.shared.startOver()
        PlayerController.shared.resumeOnLoad(videoId: songId, at: max(0, queue.position ?? 0))
        np.playCurrentSong(logContext: "Devices", afterResolve: afterResolve)
    }

    private func startedLoading(_ id: String) {
        guard arrival?.id == id else { return }
        arrival?.hasBegunLoading = true
        let player = PlayerController.shared
        // A song that couldn't be found leaves the player stopped, with nothing on its way.
        if player.playState.value == .stopped, player.pendingVideoId == nil, let song { _ = arrivalFailed(song.videoId) }
    }

    /// Tells the other device once its song plays here. After the time limit, the song is paused instead.
    private func finishArrival() {
        guard let current = arrival else { return }
        let player = PlayerController.shared
        guard song?.videoId == current.songId else {
            // Something else plays here now.
            arrival = nil
            return
        }
        guard current.start.duration(to: .now) < Self.arrivalTime else {
            // Even if it isn't playing yet, so it doesn't start once it loads.
            player.setPaused(true)
            endArrival("It couldn’t move here in time.")
            return
        }
        guard current.hasBegunLoading, !NowPlaying.shared.isLoadingTrack, player.currentVideoId == current.songId else { return }
        if !current.hasLoaded {
            arrival?.hasLoaded = true
            // Persistent Play/Pause loads it paused if the song before it was.
            if player.playState.value == .paused, !player.pausedWhileLoading { player.setPaused(false) }
        }
        // A lost connection may come back in time.
        guard isConnected, player.playState.value == .playing, player.isAudible else { return }
        arrival = nil
        moves.append(Moved(id: current.id, device: current.device))
        confirmMoves(at: .now)
        Haptics.success()
    }

    /// Says `playing` until the other device says that it paused, even if someone pauses here or picks another song.
    private func confirmMoves(at now: ContinuousClock.Instant) {
        moves.removeAll { $0.start.duration(to: now) >= Self.movedTime }
        guard isConnected else { return }
        for index in moves.indices {
            if let told = moves[index].told, told.duration(to: now) < Self.movedInterval { continue }
            moves[index].told = now
            send(.playing, queue: moves[index].id, to: moves[index].device)
        }
    }

    /// Whether the song that failed or ended here was moving here. It stops then.
    /// The other device still plays it, so no other song may start here.
    func arrivalFailed(_ songId: String, _ problem: String = "The song couldn’t play here.") -> Bool {
        guard arrival?.songId == songId else { return false }
        // Play tries again.
        PlayerController.shared.stop()
        endArrival(problem)
        return true
    }

    private func endArrival(_ problem: String) {
        guard let arrival else { return }
        self.arrival = nil
        fail(.start, answering: arrival.id, from: arrival.device)
        showProblem("The music didn’t move", "\(problem) \(name(of: arrival.device)) still has it.")
    }

    private func showFailure(_ reason: DeviceMessage.Reason, of device: String, answering id: String) {
        guard let message = sentMessage(id, to: device) else { return }
        let isRequest = request?.id == id
        if isRequest { request = nil }
        let deviceName = name(of: device)
        switch reason {
        case .busy:
            if isRequest || message.type == .command {
                showProblem("\(deviceName) is in Listen Together", "The room controls its music.")
            }
        case .local:
            if isRequest { showProblem("This song can’t move", "It’s a file on \(deviceName).") }
        case .empty:
            if isRequest { showProblem("Nothing to move", "\(deviceName) isn’t playing anything.") }
        case .start:
            if message.type == .queue { showProblem("The music didn’t move", "\(deviceName) couldn’t start the song.") }
        }
    }

    private func name(of id: String) -> String {
        others.first { $0.id == id }?.device.name ?? "The other device"
    }

    private func showGuestProblem() {
        showProblem("You’re in Listen Together", "Leave the room to play something else here.")
    }

    private func showProblem(_ title: String, _ message: String) {
        guard isAppOpen else {
            unseenProblem = (title, message)
            return
        }
        Haptics.error()
        showAlert(title: title, message: message)
    }
}

private extension DeviceSong {
    /// Far more than any song lasts, and it still fits in an `Int`.
    static let maxDuration: Double = 1_000_000

    init(_ song: SongItem) {
        self.init(
            id: song.videoId,
            title: song.title,
            artists: song.artists,
            album: song.album,
            albumId: song.albumId,
            thumbnail: song.thumbnailUrl,
            duration: Double(song.duration),
            explicit: song.isExplicit,
            type: song.musicVideoType
        )
    }

    var item: SongItem {
        SongItem(
            videoId: id,
            title: title,
            artists: artists ?? [],
            album: album,
            albumId: albumId,
            duration: Int(min(max(duration ?? 0, 0), Self.maxDuration)),
            thumbnailUrl: thumbnail,
            isExplicit: explicit ?? false,
            musicVideoType: type
        )
    }
}
