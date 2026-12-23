import XCTest
@testable import TropLogic

/// Play Next order, radio refreshes, jumps, removal and restoring a saved queue.
final class PlayQueueTests: XCTestCase {
    private func song(_ id: String, unavailable: Bool = false) -> SongItem {
        SongItem(videoId: id, title: id, artists: [], duration: 0, isExplicit: false, isUnavailable: unavailable ? true : nil)
    }

    private func songs(_ ids: String...) -> [SongItem] { ids.map { song($0) } }

    private func ids(_ queue: PlayQueue) -> [String] { queue.songs.map(\.videoId) }

    func testPlayNextIsFirstInFirstOut() {
        var q = PlayQueue()
        q.set(songs("past", "current", "regular"), startIndex: 1)
        for id in ["first", "second", "third"] { q.enqueueNext(song(id)) }
        XCTAssertEqual(ids(q), ["past", "current", "first", "second", "third", "regular"])
        // After a Play Next song starts, new ones still go after the block.
        q.index += 1
        q.enqueueNext(song("fourth"))
        XCTAssertEqual(ids(q), ["past", "current", "first", "second", "third", "fourth", "regular"])
        q.remove(at: 3)
        q.enqueueNext(song("fifth"))
        XCTAssertEqual(ids(q), ["past", "current", "first", "third", "fourth", "fifth", "regular"])
        q.remove(at: 0)
        q.index -= 1
        q.enqueueNext(song("sixth"))
        XCTAssertEqual(ids(q), ["current", "first", "third", "fourth", "fifth", "sixth", "regular"])

        // A restored queue keeps its Play Next block.
        var restored = PlayQueue.restored(q.songs, index: q.index, playNextEnd: q.playNextEnd)
        restored.enqueueNext(song("seventh"))
        XCTAssertEqual(ids(restored), ["current", "first", "third", "fourth", "fifth", "sixth", "seventh", "regular"])

        // A radio refresh keeps the songs that haven't played yet.
        q.replaceWithRadio(songs("first", "radio"), currentIndex: 0)
        q.enqueueNext(song("last"))
        XCTAssertEqual(ids(q), ["first", "third", "fourth", "fifth", "sixth", "last", "radio"])
    }

    func testDuplicatesAndConsumedSongs() {
        var q = PlayQueue()
        q.set(songs("new", "normal"), startIndex: 0)
        q.enqueueNext(song("new"))
        q.enqueueNext(song("new"))
        XCTAssertEqual(ids(q), ["new", "new", "new", "normal"])
        XCTAssertEqual(q.index, 0)
        q.index = 2
        q.enqueueNext(song("after-consumed"))
        XCTAssertEqual(ids(q), ["new", "new", "new", "after-consumed", "normal"])
        q.enqueueNext(song("gone", unavailable: true))
        XCTAssertEqual(q.songs.count, 5)
    }

    func testJumpsEndThePlayNextBlock() {
        var q = PlayQueue()
        q.set(songs("a", "b", "c", "d"), startIndex: 3)
        q.enqueueNext(song("x"))
        q.move(to: 0)
        q.enqueueNext(song("y"))
        XCTAssertEqual(ids(q), ["a", "y", "b", "c", "d", "x"])
        q.move(to: 1)
        q.enqueueNext(song("z"))
        XCTAssertEqual(ids(q), ["a", "y", "z", "b", "c", "d", "x"])
    }

    func testEmptyQueueAndAppend() {
        var q = PlayQueue()
        q.set([], startIndex: 0)
        q.enqueueNext(song("empty-first"))
        q.enqueueNext(song("empty-second"))
        XCTAssertEqual(ids(q), ["empty-first", "empty-second"])
        q.set(songs("a", "b"), startIndex: 0)
        q.original = songs("b", "a")
        q.append([song("added"), song("gone", unavailable: true)])
        XCTAssertEqual(ids(q), ["a", "b", "added"])
        XCTAssertEqual(q.original?.map(\.videoId), ["b", "a", "added"])
        XCTAssertNil(PlayQueue().original)
    }

    func testRestoreClampsAndDropsAStalePlayNextEnd() {
        let three = songs("a", "b", "c")
        XCTAssertEqual(PlayQueue.restored(three, index: nil, playNextEnd: nil).index, 0)
        XCTAssertEqual(PlayQueue.restored(three, index: 9, playNextEnd: nil).index, 2)
        XCTAssertEqual(PlayQueue.restored(three, index: -1, playNextEnd: nil).index, 0)
        XCTAssertEqual(PlayQueue.restored(three, index: 0, playNextEnd: 2).playNextEnd, 2)
        XCTAssertNil(PlayQueue.restored(three, index: 2, playNextEnd: 2).playNextEnd)
        XCTAssertNil(PlayQueue.restored(three, index: 0, playNextEnd: 5).playNextEnd)
    }

    func testPlayableIndexSkipsSongsThatCantPlay() {
        let mixed = songs("a", "b", "saved", "c", "saved2")
        func playable(after index: Int, step: Int) -> Int? {
            PlayQueue.playableIndex(in: mixed, after: index, step: step) { $0.videoId.hasPrefix("saved") }
        }
        XCTAssertEqual(playable(after: -1, step: 1), 2)
        XCTAssertEqual(playable(after: 2, step: 1), 4)
        XCTAssertNil(playable(after: 4, step: 1))
        XCTAssertEqual(playable(after: 4, step: -1), 2)
        XCTAssertNil(playable(after: 2, step: -1))
        XCTAssertNil(PlayQueue.playableIndex(in: [], after: 0, step: 1) { _ in true })
    }

    func testAvailableKeepsTheStartOnItsSong() {
        let list = [song("a"), song("x", unavailable: true), song("b"), song("y", unavailable: true)]
        XCTAssertEqual(PlayQueue.available(list, startIndex: 0).songs.map(\.videoId), ["a", "b"])
        XCTAssertEqual(PlayQueue.available(list, startIndex: 0).startIndex, 0)
        XCTAssertEqual(PlayQueue.available(list, startIndex: 1).startIndex, 1)
        XCTAssertEqual(PlayQueue.available(list, startIndex: 2).startIndex, 1)
        XCTAssertEqual(PlayQueue.available(list, startIndex: 3).startIndex, 1)
        XCTAssertTrue(PlayQueue.available([song("x", unavailable: true)], startIndex: 0).songs.isEmpty)
    }

    func testASongRemovedWhileShuffledStaysRemovedAfterUnshuffle() {
        var q = PlayQueue()
        q.set(songs("c", "a", "e", "b", "d"), startIndex: 0)
        q.original = songs("a", "b", "c", "d", "e")
        q.remove(at: 2)
        XCTAssertEqual(ids(q), ["c", "a", "b", "d"])
        XCTAssertEqual(q.original?.map(\.videoId), ["a", "b", "c", "d"])
        q.remove(at: 9)
        XCTAssertEqual(q.original?.count, 4)
    }

    func testARadioEndsWithFiveSongsLeft() {
        var q = PlayQueue()
        q.set((0..<10).map { song("\($0)") }, startIndex: 3)
        XCTAssertFalse(q.isRadioEnding)
        q.index = 4
        XCTAssertTrue(q.isRadioEnding)
        XCTAssertFalse(PlayQueue().isRadioEnding)
    }

    func testNewSongsLeavesOutQueuedRepeatedAndUnavailableOnes() {
        var q = PlayQueue()
        q.set(songs("a", "b"), startIndex: 0)
        let radio = songs("b", "c", "c") + [song("gone", unavailable: true), song("d")]
        XCTAssertEqual(q.newSongs(in: radio).map(\.videoId), ["c", "d"])
    }
}
