import XCTest
@testable import Trop

/// Number formatting, the effects graph and C argument lists, without starting mpv.
@MainActor
final class PlayerControllerTests: XCTestCase {
    func testNumbersHaveFourDecimals() {
        XCTAssertEqual(PlayerController.fmt(1), "1.0000")
        XCTAssertEqual(PlayerController.fmt(1.23456), "1.2346")
        XCTAssertEqual(PlayerController.fmt(-24), "-24.0000")
    }

    func testGraphWithoutTempoHasNoEcho() {
        let graph = PlayerController.effectsGraph(echoDelay: nil)
        XCTAssertTrue(graph.hasPrefix("asplit=2[dry][verb];"))
        XCTAssertTrue(graph.contains("volume@dry=1"))
        XCTAssertTrue(graph.contains("volume@verbsend=0"))
        XCTAssertFalse(graph.contains("echosend"))
        XCTAssertTrue(graph.hasSuffix("amix=inputs=2:normalize=0:duration=first"))
    }

    func testGraphEchoRepeatsOnTheBeat() {
        let graph = PlayerController.effectsGraph(echoDelay: 0.5)
        XCTAssertTrue(graph.hasPrefix("asplit=3[dry][echo][verb];"))
        XCTAssertTrue(graph.contains("volume@echosend=0,aecho=0:1:500.0000|1000.0000|1500.0000|2000.0000:0.5000|0.3000|0.1800|0.1080[rep]"))
        XCTAssertTrue(graph.hasSuffix("amix=inputs=3:normalize=0:duration=first"))
    }

    func testEchoHasOneDelayPerRepeat() {
        let graph = PlayerController.effectsGraph(echoDelay: 0.25)
        let echo = graph.components(separatedBy: "aecho=0:1:")[1].components(separatedBy: ":")[0]
        XCTAssertEqual(echo.split(separator: "|").count, MixPlanner.echoRepeats)
    }

    func testFilterLabelsAreDistinct() {
        let labels = [
            PlayerController.bassFilterLabel, PlayerController.highPassLabel,
            PlayerController.lowPassLabel, PlayerController.effectsLabel
        ]
        XCTAssertEqual(Set(labels).count, labels.count)
    }

    func testArgumentListEndsWithNull() {
        let read = ["loadfile", "a b", "replace"].withUnsafeCArg { argv -> [String?] in
            (0..<4).map { index in argv?[index].map { String(cString: $0) } }
        }
        XCTAssertEqual(read, ["loadfile", "a b", "replace", nil])
    }

    func testDecksWithTheSameHandleAreEqual() {
        let one = OpaquePointer(bitPattern: 1)!
        let two = OpaquePointer(bitPattern: 2)!
        XCTAssertEqual(MpvDeck(handle: one), MpvDeck(handle: one))
        XCTAssertNotEqual(MpvDeck(handle: one), MpvDeck(handle: two))
    }
}
