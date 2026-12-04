import XCTest
@testable import TropLogic

/// Crate Dig clues, score, penalty, end of a round, no time limit, and same and plain covers.
final class CrateDigRoundTests: XCTestCase {
    /// The first 4 covers are plain, the rest are good clues.
    private let plainCovers = (0..<CrateDigRound.recordCount).map { $0 < 4 }

    /// A cover sample where pixel `index` has the colour `color(index)`.
    private func sample(_ color: (Int) -> [UInt8]) -> [UInt8] {
        (0..<CoverSample.side * CoverSample.side).flatMap { color($0) + [255] }
    }

    private var red: [UInt8] { sample { _ in [200, 20, 20] } }

    /// Red and blue pixels in turn.
    private var stripes: [UInt8] {
        sample { $0 % 2 == 0 ? [200, 20, 20] : [20, 20, 200] }
    }

    /// A timed round with a good first clue.
    private func newRound() -> CrateDigRound {
        let round = CrateDigRound(plain: plainCovers, isTimed: true)
        assert(round.target != 0)
        assert(!plainCovers[round.target])
        return round
    }

    /// Pulls the right record 20 times. Each pull scores and moves the clue to another good cover.
    private func pullTwentyRight(_ round: inout CrateDigRound) {
        for pull in 1...20 {
            let old = round.target
            assert(round.pull(old))
            assert(round.found == pull)
            assert(round.target != old)
            assert(!plainCovers[round.target])
        }
    }

    func testRightRecordScoresAndChangesTheClue() {
        for _ in 0..<200 {
            var round = newRound()
            pullTwentyRight(&round)
        }
    }

    func testWrongRecordCostsTimeUntilTheRoundIsOver() {
        for _ in 0..<200 {
            var round = newRound()
            pullTwentyRight(&round)
            assert(!round.pull(0))
            assert(round.found == 20)
            assert(round.timeLeft == CrateDigRound.seconds - CrateDigRound.penalty)
            round.spend(CrateDigRound.seconds - CrateDigRound.penalty - 1)
            assert(!round.isOver)
            // The last penalty can't go below zero, and nothing counts once the round is over.
            assert(!round.pull(0))
            assert(round.isOver)
            assert(round.timeLeft == 0)
            assert(!round.pull(round.target))
            assert(round.found == 20)
        }
    }

    /// With fewer than two good covers, every record can be a clue. Without a time limit, time costs nothing.
    func testUntimedRoundEndsAfterEveryRecord() {
        var untimed = CrateDigRound(plain: (0..<CrateDigRound.recordCount).map { $0 != 5 }, isTimed: false)
        untimed.spend(1000)
        for _ in 0..<CrateDigRound.recordCount {
            assert(!untimed.isOver)
            assert(!untimed.pull((untimed.target + 1) % CrateDigRound.recordCount))
            assert(untimed.pull(untimed.target))
        }
        assert(untimed.isOver)
        assert(untimed.found == CrateDigRound.recordCount)
    }

    func testSameCovers() {
        assert(CoverSample.isSame(red, sample { [UInt8(196 + $0 % 8), 22, 18] }))
        assert(!CoverSample.isSame(red, stripes))
        assert(!CoverSample.isSame([], []))
        assert(!CoverSample.isSame(red, []))
    }

    /// A colour with different amounts of red, green and blue is still plain.
    func testPlainCovers() {
        assert(CoverSample.isPlain(red))
        assert(CoverSample.isPlain([]))
        assert(!CoverSample.isPlain(stripes))
    }
}
