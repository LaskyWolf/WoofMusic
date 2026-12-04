import XCTest
@testable import Trop

/// Which provider's lyrics win, and the provider list.
final class LyricsManagerTests: XCTestCase {
    private let synced = [LyricLine(text: "One", startTime: 1), LyricLine(text: "Two", startTime: 2)]
    private let plain = [LyricLine(text: "One", startTime: nil), LyricLine(text: "Two", startTime: nil)]

    private func hit(_ order: Int, _ lines: [LyricLine], _ name: String) -> LyricsManager.ProviderHit {
        LyricsManager.ProviderHit(order: order, lines: lines, providerName: name)
    }

    func testSyncedLyricsRankByProviderOrder() {
        XCTAssertEqual(hit(2, synced, "A").rank, 2)
    }

    func testPlainLyricsRankBehindEverySyncedOne() {
        XCTAssertEqual(hit(0, plain, "A").rank, 1_000)
        XCTAssertLessThan(hit(4, synced, "B").rank, hit(0, plain, "A").rank)
    }

    func testFirstHitBecomesTheWinner() {
        XCTAssertEqual(LyricsManager.better(hit(3, synced, "A"), than: nil)?.providerName, "A")
    }

    func testALowerRankReplacesTheWinner() {
        XCTAssertEqual(LyricsManager.better(hit(1, synced, "B"), than: hit(3, synced, "A"))?.providerName, "B")
    }

    func testAHigherOrEqualRankKeepsTheWinner() {
        XCTAssertEqual(LyricsManager.better(hit(5, synced, "B"), than: hit(3, synced, "A"))?.providerName, "A")
        XCTAssertEqual(LyricsManager.better(hit(3, synced, "B"), than: hit(3, synced, "A"))?.providerName, "A")
        XCTAssertEqual(LyricsManager.better(nil, than: hit(3, synced, "A"))?.providerName, "A")
    }

    func testNoWinnerIsNeverSettled() {
        XCTAssertFalse(LyricsManager.isSettled(nil, pending: []))
    }

    func testWinnerIsSettledWhenOnlyLaterProvidersArePending() {
        XCTAssertTrue(LyricsManager.isSettled(hit(2, synced, "A"), pending: [3, 4]))
        XCTAssertTrue(LyricsManager.isSettled(hit(2, synced, "A"), pending: []))
    }

    func testAnEarlierPendingProviderCanStillWin() {
        XCTAssertFalse(LyricsManager.isSettled(hit(2, synced, "A"), pending: [1]))
    }

    /// Any pending provider could still bring synced lyrics.
    func testPlainWinnerWaitsForEveryPendingProvider() {
        XCTAssertFalse(LyricsManager.isSettled(hit(0, plain, "A"), pending: [4]))
    }

    func testSearchResultPreviewsTwoLines() {
        let lines = synced + [LyricLine(text: "Three", startTime: 3)]
        let result = LyricsManager.LyricSearchResult(lines: lines, providerName: "A", sortOrder: 0)
        XCTAssertEqual(result.previewText, "One\nTwo")
        XCTAssertTrue(result.isSynced)
    }

    func testSearchResultWithoutTimesIsNotSynced() {
        let result = LyricsManager.LyricSearchResult(lines: plain, providerName: "A", sortOrder: 0)
        XCTAssertFalse(result.isSynced)
    }

    func testEveryDefaultIdHasAProvider() {
        for id in LyricsProviderRegistry.defaultOrder {
            XCTAssertEqual(LyricsProviderRegistry.provider(for: id)?.id, id)
        }
        XCTAssertEqual(Set(LyricsProviderRegistry.all.map(\.id)), Set(LyricsProviderRegistry.defaultOrder))
    }

    func testUnknownIdHasNoProvider() {
        XCTAssertNil(LyricsProviderRegistry.provider(for: "nope"))
    }
}
