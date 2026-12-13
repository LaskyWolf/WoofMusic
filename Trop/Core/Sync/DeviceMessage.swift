//
//  DeviceMessage.swift
//  Trop
//
//  What the devices with the same sync code tell each other. `docs/devices.md` explains the rules.
//  `scripts/check_devices.py` runs this file, so it can only use Foundation, YTArtist and LocalSong.
//

import Foundation

struct Device: Codable, Equatable, Sendable {
    static let maxNameLength = 40

    let id: String
    let name: String
    /// "phone" or "computer".
    let kind: String
}

struct DeviceSong: Codable, Equatable {
    let id: String
    let title: String
    var artists: [YTArtist]?
    var album: String?
    var albumId: String?
    var thumbnail: String?
    var duration: Double?
    var explicit: Bool?
    /// YouTube's `musicVideoType`.
    var type: String?
}

/// One with a type, action or reason this app doesn't know can't be decoded, so it's ignored.
struct DeviceMessage: Codable {
    enum Kind: String, Codable {
        case hello, state, bye, command, take, queue, got, playing, paused, failed
    }

    enum Action: String, Codable {
        case play, pause, next, previous, seek
    }

    enum Reason: String, Codable {
        case local, empty, busy, start
    }

    let type: Kind
    let from: String
    var id = UUID().uuidString
    var at = Int(Date().timeIntervalSince1970 * 1000)
    var to: String?

    var device: Device?
    /// Two optionals: a `state` without a song has a null here, and the other types leave it out.
    var song: DeviceSong??
    var playing: Bool?
    var position: Double?
    var duration: Double?

    var action: Action?

    var songs: [DeviceSong]?
    var index: Int?
    var shuffle: Bool?
    var `repeat`: Bool?

    /// The `queue` that `got`, `playing` and `paused` are about.
    var queue: String?
    /// The message that a `queue` or `failed` answers.
    var re: String?
    var reason: Reason?
}

// MARK: - Queue

/// What to play: `songs[index]`, from `position`.
struct DeviceQueue: Codable, Equatable {
    var songs: [DeviceSong]
    var index: Int
    var position: Double?
    var shuffle: Bool?
    var `repeat`: Bool?

    var song: DeviceSong? { songs.indices.contains(index) ? songs[index] : nil }
    /// The song, and the one after it, which may start by itself.
    var firstIds: Set<String> { song == nil ? [] : Set(songs[index...].prefix(2).map(\.id)) }
}

extension DeviceMessage {
    /// What a `queue` message holds.
    var contents: DeviceQueue? {
        get {
            guard let songs, let index else { return nil }
            return DeviceQueue(songs: songs, index: index, position: position, shuffle: shuffle, repeat: `repeat`)
        }
        set {
            songs = newValue?.songs
            index = newValue?.index
            position = newValue?.position
            shuffle = newValue?.shuffle
            `repeat` = newValue?.repeat
        }
    }

    private static let maxSongs = 300
    private static let maxSongsBefore = 50
    /// Woof Cloud closes a connection that sends a frame over 256 KB, and encryption makes the songs longer.
    private static let maxSongsSize = 150_000

    /// The part of a queue that can go to another device, and where `current` is in it.
    /// `current` can't be a song added from files: those are left out.
    static func songsToSend(_ queue: [DeviceSong], current: Int) -> (songs: [DeviceSong], index: Int) {
        let before = Array(queue[..<current].filter { !LocalSong.isLocal($0.id) }.suffix(maxSongsBefore))
        let rest = queue[current...].filter { !LocalSong.isLocal($0.id) }
        let songs = Array((before + rest).prefix(maxSongs))

        // Each song has a comma or a bracket, and there's one more bracket.
        let encoder = JSONEncoder()
        let sizes = songs.map { ((try? encoder.encode($0))?.count ?? 0) + 1 }
        var size = sizes.reduce(1, +)
        let index = before.count
        var first = 0
        var end = songs.count
        while size > maxSongsSize, end - first > 1 {
            if end > index + 1 {
                end -= 1
                size -= sizes[end]
            } else {
                size -= sizes[first]
                first += 1
            }
        }
        return (Array(songs[first..<end]), index - first)
    }
}

// MARK: - Saved session

/// The last music played on a device, so it can go on elsewhere when that device isn't connected.
struct SavedSession: Codable, Equatable {
    private static let currentFormat = 1
    private static let maxAge = 24 * 60 * 60 * 1000
    /// How far ahead another device's clock can be.
    private static let maxAhead = 5 * 60 * 1000

    private struct Format: Decodable {
        let format: Int
    }

    private(set) var format = SavedSession.currentFormat
    /// When the device was last in this state, in milliseconds since 1970.
    let at: Int
    let device: Device
    let queue: DeviceQueue

    init(at: Int, device: Device, queue: DeviceQueue) {
        self.at = at
        self.device = device
        self.queue = queue
    }

    /// Nil if it can't be read. Then nothing may replace it.
    init?(_ data: Data) {
        // The format first: a newer one may keep the rest another way.
        guard let format = try? JSONDecoder().decode(Format.self, from: data).format, format <= Self.currentFormat,
              let session = try? JSONDecoder().decode(SavedSession.self, from: data) else { return nil }
        self = session
    }

    /// The `at` of something new. It comes after the others, even if this clock is a little behind.
    static func newAt(after others: [SavedSession?], now: Int) -> Int {
        others.reduce(now) { latest, other in
            guard let other, !other.isAhead(of: now) else { return latest }
            return max(latest, other.at + 1)
        }
    }

    /// Whether this is newer than what's saved. One from a clock that's wrong counts as older.
    func replaces(_ saved: SavedSession?, now: Int) -> Bool {
        guard let saved, !saved.isAhead(of: now) else { return true }
        return at > saved.at
    }

    private func isAhead(of now: Int) -> Bool { at > now + Self.maxAhead }

    /// Whether it can go on here, if its device isn't connected and nothing plays here. `hiddenAt` is the closed one's `at`.
    func isOffered(to id: String, at now: Int, hiddenAt: Int) -> Bool {
        device.id != id && queue.song != nil && at != hiddenAt && at > now - Self.maxAge && !isAhead(of: now)
    }
}

// MARK: - Another device

/// Another device, with what it plays. Its clock may differ, so every time here is this iPhone's.
struct RemoteDevice: Identifiable {
    var device: Device
    private(set) var song: DeviceSong?
    private(set) var isPlaying = false
    /// When the last message came.
    var heard: ContinuousClock.Instant

    private var duration: Double = 0
    private var lastPosition: Double = 0
    private var lastState: ContinuousClock.Instant
    /// When it last started or stopped playing. Nil if it was paused since it was first heard.
    private var turned: ContinuousClock.Instant?

    private static let maxSilence = Duration.seconds(50)
    /// How long it stays in the bar after it pauses.
    private static let pauseLinger = Duration.seconds(5 * 60)

    var id: String { device.id }

    init(_ device: Device, at now: ContinuousClock.Instant) {
        self.device = device
        heard = now
        lastState = now
    }

    mutating func update(with state: DeviceMessage, at now: ContinuousClock.Instant) {
        let wasPlaying = isPlaying
        song = state.song.flatMap { $0 }
        isPlaying = song != nil && state.playing == true
        if isPlaying != wasPlaying { turned = now }
        duration = max(0, state.duration ?? 0)
        lastPosition = max(0, state.position ?? 0)
        lastState = now
    }

    func isGone(at now: ContinuousClock.Instant) -> Bool {
        heard.duration(to: now) >= Self.maxSilence
    }

    /// How much of the song has played, from 0 to 1.
    func progress(at now: ContinuousClock.Instant) -> Double {
        guard duration > 0 else { return 0 }
        let moved = isPlaying ? lastState.duration(to: now) / Duration.seconds(1) : 0
        return min(1, (lastPosition + moved) / duration)
    }

    private func belongsInBar(at now: ContinuousClock.Instant) -> Bool {
        guard song != nil else { return false }
        if isPlaying { return true }
        guard let turned else { return false }
        return turned.duration(to: now) < Self.pauseLinger
    }

    /// The device for the bar: of those that play, the one that started last. If none plays, the one that paused last.
    /// Only a start counts: each message would put another device in the bar otherwise.
    static func forBar(_ devices: [RemoteDevice], at now: ContinuousClock.Instant) -> RemoteDevice? {
        devices
            .filter { $0.belongsInBar(at: now) }
            .max { first, second in
                guard first.isPlaying == second.isPlaying else { return second.isPlaying }
                return (first.turned ?? now) < (second.turned ?? now)
            }
    }
}
