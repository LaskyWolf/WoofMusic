import XCTest
@testable import TropLogic

/// Crate Dig clues, score, penalty, end of a round, no time limit, and same and plain covers.
final class CrateDigRoundTests: XCTestCase {
    func testRound() {
        // Crate Dig: the right record scores and changes the clue, and a wrong one costs time.
        let plainCovers = (0..<CrateDigRound.recordCount).map { $0 < 4 }
        for _ in 0..<200 {
            var round = CrateDigRound(plain: plainCovers, isTimed: true)
            assert(round.target != 0 && !plainCovers[round.target])
            for pull in 1...20 {
                let old = round.target
                assert(round.pull(old) && round.found == pull)
                assert(round.target != old && !plainCovers[round.target])
            }
            assert(!round.pull(0) && round.found == 20 && round.timeLeft == CrateDigRound.seconds - CrateDigRound.penalty)
            round.spend(CrateDigRound.seconds - CrateDigRound.penalty - 1)
            assert(!round.isOver)
            // The last penalty can't go below zero, and nothing counts once the round is over.
            assert(!round.pull(0) && round.isOver && round.timeLeft == 0)
            assert(!round.pull(round.target) && round.found == 20)
        }
        // With fewer than two good covers, every record can be a clue. Without a time limit, time costs nothing.
        var untimed = CrateDigRound(plain: (0..<CrateDigRound.recordCount).map { $0 != 5 }, isTimed: false)
        untimed.spend(1000)
        for _ in 0..<CrateDigRound.recordCount {
            assert(!untimed.isOver && !untimed.pull((untimed.target + 1) % CrateDigRound.recordCount))
            assert(untimed.pull(untimed.target))
        }
        assert(untimed.isOver && untimed.found == CrateDigRound.recordCount)

        func sample(_ color: (Int) -> [UInt8]) -> [UInt8] { (0..<CoverSample.side * CoverSample.side).flatMap { color($0) + [255] } }
        let red = sample { _ in [200, 20, 20] }
        let stripes = sample { $0 % 2 == 0 ? [200, 20, 20] : [20, 20, 200] }
        assert(CoverSample.isSame(red, sample { [UInt8(196 + $0 % 8), 22, 18] }) && !CoverSample.isSame(red, stripes))
        assert(!CoverSample.isSame([], []) && !CoverSample.isSame(red, []))
        // A colour with different amounts of red, green and blue is still plain.
        assert(CoverSample.isPlain(red) && CoverSample.isPlain([]) && !CoverSample.isPlain(stripes))
    }
}
