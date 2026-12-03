import XCTest
@testable import TropLogic

/// Playlist moves down, up, next to a row without an id, back to the same place, and repairs after YouTube reorders.
final class PlaylistReorderTests: XCTestCase {
    func testMovesAndRepairs() {
        // Playlist moves: the row above names the new place, or the row below when that one has no id.
        func move(_ index: Int, _ ids: [String?]) -> [String: String]? { PlaylistReorder.action(for: index, in: ids) as? [String: String] }
        assert(move(2, ["a", "b", "c"]) == ["action": "ACTION_MOVE_VIDEO_AFTER", "setVideoId": "c", "movedSetVideoIdPredecessor": "b"])
        assert(move(0, ["a", "b", "c"]) == ["action": "ACTION_MOVE_VIDEO_BEFORE", "setVideoId": "a", "movedSetVideoIdSuccessor": "b"])
        assert(move(1, [nil, "b", "c"]) == ["action": "ACTION_MOVE_VIDEO_BEFORE", "setVideoId": "b", "movedSetVideoIdSuccessor": "c"])
        assert(move(0, [nil, "b"]) == nil)
        assert(move(0, ["a"]) == nil)
        // When YouTube brings back another order, each row goes after the one above it on the page.
        func repairs(_ saved: [String?], _ page: [String?]) -> [[String]] {
            PlaylistReorder.repairs(of: saved, toMatch: page).map {
                [$0["action"], $0["setVideoId"], $0["movedSetVideoIdPredecessor"]].compactMap { $0 as? String }
            }
        }
        assert(repairs(["a", "b", "c"], ["a", "b", "c"]).isEmpty)
        assert(repairs(["a", "b", "c"], ["c", "a", "b"]) == [["ACTION_MOVE_VIDEO_AFTER", "a", "c"], ["ACTION_MOVE_VIDEO_AFTER", "b", "a"]])
        assert(repairs(["new", "a", nil, "b"], ["a", "gone", "b", nil]).isEmpty)
        assert(repairs(["new", "a", "b"], ["b", "gone", nil, "a"]) == [["ACTION_MOVE_VIDEO_AFTER", "a", "b"]])
        assert(PlaylistReorder.landing(from: [0], to: 3) == 2)
        assert(PlaylistReorder.landing(from: [2], to: 0) == 0)
        assert(PlaylistReorder.landing(from: [1], to: 1) == nil)
        assert(PlaylistReorder.landing(from: [1], to: 2) == nil)
    }

    func testMergePlan() {
        func plan(_ base: Set<String>?, _ local: [String], _ remote: Set<String>) -> [[String]] {
            let p = PlaylistReorder.mergePlan(base: base, local: local, remote: remote)
            return [p.addToRemote, p.removeFromRemote]
        }
        XCTAssertEqual(plan(["a", "b"], ["a", "b", "c"], ["a", "b"]), [["c"], []], "A local add goes up")
        XCTAssertEqual(plan(["a", "b"], ["a"], ["a", "b"]), [[], ["b"]], "A local removal goes up")
        XCTAssertEqual(plan(["a"], ["a"], ["a", "x"]), [[], []], "An online add stays")
        XCTAssertEqual(plan(["a", "b"], ["a", "b"], ["a"]), [[], []], "An online removal isn't undone")
        XCTAssertEqual(plan(["a"], ["a", "c"], ["a", "c"]), [[], []], "A song both sides added isn't added twice")
        XCTAssertEqual(plan(nil, ["a", "c"], ["a", "b"]), [["c"], []], "Without a base only adds go up")
    }
}
