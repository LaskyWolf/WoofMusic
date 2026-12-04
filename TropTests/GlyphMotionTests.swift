import XCTest
@testable import TropLogic

/// The icons' movements: each lands where the icon rests, and moves smoothly in between.
final class GlyphMotionTests: XCTestCase {
    func testEveryMovementEndsAtRest() {
        let all: [GlyphScript] = [
            .pauseStamp(size: 42), .playShoot(size: 17), .repeatTurn, .repeatOneTurn, .stackIn, .volumePulse, .routeShift,
            .arrowDrop, .downloadDone, .pinStick, .followArtist, .bookmarkDrop, .playAll, .spinBack, .deflate, .clockBack,
            .bubblePop, .bellRing, .glassesOn, .glassesOff, .crossSwap, .pop
        ]
        // A movement that ends elsewhere makes the icon jump when it stops.
        for script in all {
            let end = script.pose(at: script.duration)
            XCTAssertEqual([end.scaleX, end.scaleY, end.x, end.y, end.opacity], [1, 1, 0, 0, 1])
            XCTAssertEqual(end.rotation.truncatingRemainder(dividingBy: 360), 0)
        }
        // A quarter turn looks the same on a plus.
        XCTAssertEqual(GlyphScript.plusTurn.pose(at: GlyphScript.plusTurn.duration).rotation, 90)
    }

    func testPoseEasesBetweenKeys() {
        let script = GlyphScript(keys: [.init(0, s: 0), .init(1, s: 2)])
        XCTAssertEqual(script.pose(at: 0.5).scaleX, 1)
        XCTAssertLessThan(script.pose(at: 0.25).scaleX, 0.5)
        XCTAssertEqual(script.pose(at: -1).scaleX, 0)
        XCTAssertEqual(script.pose(at: 9).scaleX, 2)
        XCTAssertEqual(GlyphScript(keys: []).pose(at: 0).scaleX, 1)
    }

    func testBurstSpreadsAcrossTheArc() {
        let bits = GlyphScript.burst(3, spread: 90, reach: 20, stagger: 0.1, life: 0.5, size: 3)
        XCTAssertEqual(bits.map(\.angle), [-135, -90, -45])
        XCTAssertEqual(bits.map(\.delay), [0, 0.1, 0.2])
        XCTAssertEqual(GlyphScript.burst(1, spread: 90, reach: 20, life: 0.5, size: 3).first?.angle, -90)
    }
}
