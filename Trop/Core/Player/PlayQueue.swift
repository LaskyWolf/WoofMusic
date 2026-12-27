//
//  PlayQueue.swift
//  Trop
//

import Foundation

/// The order of the play queue: which song plays, where Play Next songs go, and what survives
/// a radio refresh. Pure, so it can be tested without the player; `NowPlaying` owns one.
struct PlayQueue: Equatable {
    var songs: [SongItem] = []
    var index = 0
    /// The last song added with Play Next that hasn't played yet.
    var playNextEnd: Int?
    /// The order before shuffle, so turning shuffle off restores it.
    var original: [SongItem]?

    /// A saved queue, with its index clamped and a stale Play Next end dropped.
    static func restored(_ songs: [SongItem], index: Int?, playNextEnd: Int?) -> PlayQueue {
        var queue = PlayQueue(songs: songs)
        queue.index = min(max(index ?? 0, 0), max(songs.count - 1, 0))
        if let end = playNextEnd, end > queue.index, songs.indices.contains(end) {
            queue.playNextEnd = end
        }
        return queue
    }

    mutating func set(_ songs: [SongItem], startIndex: Int) {
        self = PlayQueue(songs: songs, index: min(max(startIndex, 0), max(songs.count - 1, 0)))
    }

    /// Appends to the manually requested next songs, ahead of the regular queue.
    mutating func enqueueNext(_ song: SongItem) {
        guard song.isAvailable else { return }
        let at = min(max(index + 1, (playNextEnd ?? index) + 1), songs.count)
        songs.insert(song, at: at)
        playNextEnd = at
    }

    /// Adds songs at the end of the queue, and of the unshuffled order too,
    /// so turning shuffle off keeps them.
    mutating func append(_ added: [SongItem]) {
        let added = added.filter(\.isAvailable)
        songs.append(contentsOf: added)
        original?.append(contentsOf: added)
    }

    /// How many songs a radio has left when Infinite Radio adds more.
    static let radioTail = 5

    var isRadioEnding: Bool {
        !songs.isEmpty && songs.count - 1 - index <= Self.radioTail
    }

    /// The songs of a radio that can play and aren't in the queue yet, each once.
    func newSongs(in radio: [SongItem]) -> [SongItem] {
        var seen = Set(songs.map(\.videoId))
        return radio.filter { $0.isAvailable && seen.insert($0.videoId).inserted }
    }

    /// Songs added with Play Next that have not played yet.
    var pendingPlayNext: [SongItem] {
        guard let end = playNextEnd, end > index, songs.indices.contains(end) else { return [] }
        return Array(songs[(index + 1)...end])
    }

    /// Puts pending Play Next songs back right after the current song.
    mutating func reinsertPlayNext(_ pending: [SongItem]) {
        songs.insert(contentsOf: pending, at: min(index + 1, songs.count))
        playNextEnd = pending.isEmpty ? nil : index + pending.count
    }

    /// Keeps manual additions when an in-flight radio request completes.
    mutating func replaceWithRadio(_ radio: [SongItem], currentIndex: Int) {
        let pending = pendingPlayNext
        set(radio, startIndex: currentIndex)
        reinsertPlayNext(pending)
    }

    /// Moves to a queue entry the user picked. Jumping back, or past the
    /// Play Next songs, ends the Play Next block.
    mutating func move(to newIndex: Int) {
        if newIndex < index || newIndex >= (playNextEnd ?? newIndex) {
            playNextEnd = nil
        }
        index = newIndex
    }

    mutating func remove(at removed: Int) {
        guard songs.indices.contains(removed) else { return }
        let song = songs.remove(at: removed)
        // Turning shuffle off must not bring the song back.
        if let at = original?.firstIndex(where: { $0.videoId == song.videoId }) {
            original?.remove(at: at)
        }
        if let end = playNextEnd, removed <= end {
            playNextEnd = end - 1
        }
    }

    /// The first song past `index` that can play, forwards or backwards.
    static func playableIndex(in songs: [SongItem], after index: Int, step: Int, canPlay: (SongItem) -> Bool) -> Int? {
        var candidate = index + step
        while songs.indices.contains(candidate) {
            if canPlay(songs[candidate]) { return candidate }
            candidate += step
        }
        return nil
    }

    /// The songs without the unavailable ones. The start stays on its song,
    /// or moves to the next available one.
    static func available(_ songs: [SongItem], startIndex: Int) -> (songs: [SongItem], startIndex: Int) {
        let queue = songs.filter(\.isAvailable)
        let before = songs.prefix(max(startIndex, 0)).filter(\.isAvailable).count
        return (queue, min(before, max(queue.count - 1, 0)))
    }
}
