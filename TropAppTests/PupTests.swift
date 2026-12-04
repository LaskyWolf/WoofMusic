import SwiftUI
import XCTest
@testable import Trop

/// The pup's wag and sad pose, and the reader of its SVG paths.
final class PupTests: XCTestCase {
    func testFastWagSwingsFromLowestToHighestInAFifteenthOfASecond() {
        XCTAssertEqual(PupStance.wag(at: 0, isFast: true), -16, accuracy: 1e-9)
        XCTAssertEqual(PupStance.wag(at: 0.15, isFast: true), 14, accuracy: 1e-9)
    }

    func testSlowWagTakesFourTimesLonger() {
        XCTAssertEqual(PupStance.wag(at: 0, isFast: false), -16, accuracy: 1e-9)
        XCTAssertEqual(PupStance.wag(at: 0.15, isFast: false), -1 - 15 * cos(Double.pi / 4), accuracy: 1e-9)
        XCTAssertEqual(PupStance.wag(at: 0.6, isFast: false), 14, accuracy: 1e-9)
    }

    func testNoSadnessLeavesTheStanceAlone() {
        var stance = PupStance()
        stance.tail = 10
        stance.sadden(by: 0)
        XCTAssertEqual(stance.tail, 10)
        XCTAssertEqual(stance.headTurn, 0)
        XCTAssertEqual(stance.headDrop, 0)
        XCTAssertEqual(stance.head.farEar, 0)
        XCTAssertEqual(stance.head.nearEar, 0)
    }

    func testFullSadnessDroopsEveryPart() {
        var stance = PupStance()
        stance.tail = 10
        stance.sadden(by: 1)
        XCTAssertEqual(stance.headTurn, 18)
        XCTAssertEqual(stance.headDrop, 2)
        XCTAssertEqual(stance.tail, -72)
        XCTAssertEqual(stance.head.farEar, -40)
        XCTAssertEqual(stance.head.nearEar, -50)
    }

    func testHalfSadnessMovesHalfway() {
        var stance = PupStance()
        stance.tail = 10
        stance.sadden(by: 0.5)
        XCTAssertEqual(stance.tail, -31)
        XCTAssertEqual(stance.head.farEar, -20)
    }

    func testNewHeadIsAwakeWithATag() {
        let head = PupHead()
        XCTAssertEqual(head.eye, .open)
        XCTAssertEqual(head.mouth, 0)
        XCTAssertTrue(head.hasTag)
    }

    func testStraightLinesMakeTheExpectedBox() {
        let path = PupShape.path("M0 0L10 0L10 5Z")
        XCTAssertEqual(path.boundingRect, CGRect(x: 0, y: 0, width: 10, height: 5))
    }

    /// A minus sign also starts the next number, as in HowlStore's paths.
    func testNumbersJoinedByMinusSignsAreSplit() {
        let path = PupShape.path("M15.5-17L11-30")
        XCTAssertEqual(path.boundingRect, CGRect(x: 11, y: -30, width: 4.5, height: 13))
    }

    func testCurvesEndOnTheirLastPoint() {
        XCTAssertEqual(PupShape.path("M0 0Q5 5 10 0").currentPoint, CGPoint(x: 10, y: 0))
        XCTAssertEqual(PupShape.path("M0 0C1 1 2 2 3 4").currentPoint, CGPoint(x: 3, y: 4))
    }

    func testEmptyTextMakesAnEmptyPath() {
        XCTAssertTrue(PupShape.path("").isEmpty)
    }

    func testEveryStoredPathHasAShape() {
        let paths = [
            PupShape.tail, PupShape.torso, PupShape.farEar, PupShape.nearEar, PupShape.innerEar,
            PupShape.openMouth, PupShape.smile, PupShape.collar, PupShape.curledTail, PupShape.curledBody,
            PupShape.curledLeg, PupShape.shutEye, PupShape.frontTail, PupShape.frontTorso,
            PupShape.frontMouth, PupShape.frontOpenMouth, PupShape.frontFrown
        ]
        for path in paths {
            XCTAssertFalse(path.isEmpty)
        }
    }
}
