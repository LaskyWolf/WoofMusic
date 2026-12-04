import XCTest
@testable import TropLogic

/// How Home maps YouTube's shelves and orders every section.
final class HomePageTests: XCTestCase {
    private func song(_ id: String, explicit: Bool = false) -> YTItem {
        .song(SongItem(videoId: id, title: id, artists: [], duration: 0, isExplicit: explicit))
    }

    private func shelf(_ title: String, _ items: [YTItem]) -> HomePage.Section {
        HomePage.Section(title: title, items: items)
    }

    func testServerShelvesBecomeTheAppsOwnKinds() {
        let picks = HomeSections.fromServer(shelf("Quick picks", [song("a")]), index: 0, showQuickPicks: true)
        XCTAssertEqual(picks.id, "quick_picks")
        XCTAssertEqual(picks.items.count, 1)
        XCTAssertTrue(HomeSections.fromServer(shelf("Quick picks", [song("a")]), index: 0, showQuickPicks: false).items.isEmpty)
        XCTAssertEqual(HomeSections.fromServer(shelf("Listen again", []), index: 1, showQuickPicks: true).id, "keep_listening")
        XCTAssertEqual(HomeSections.fromServer(shelf("Forgotten favorites", []), index: 2, showQuickPicks: true).id, "forgotten_favorites")
        XCTAssertEqual(HomeSections.fromServer(shelf("Mixed for you", []), index: 3, showQuickPicks: true).id, "homepage_3")
    }

    func testHiddenShelves() {
        XCTAssertTrue(HomeSections.isHiddenServerShelf("From your library"))
        XCTAssertTrue(HomeSections.isHiddenServerShelf("Shorts for you"))
        XCTAssertFalse(HomeSections.isHiddenServerShelf("Mixed for you"))
    }

    func testOrderingDropsDedupesAndSortsByWeight() {
        let sections: [HomeSection] = [
            .homePageSection(shelf("Mixed for you", [song("m")]), index: 0),
            .homePageSection(shelf("Shorts", [song("s")]), index: 1),
            .fromTheCommunity(items: []),
            .quickPicks(items: [song("q")]),
            .keepListening(items: [song("k1")]),
            .keepListening(items: [song("k1"), song("k2")]),
            .dailyDiscover(items: [song("d", explicit: true)])
        ]
        let ordered = HomeSections.ordered(sections, hideExplicit: false, showQuickPicks: true)
        XCTAssertEqual(ordered.map(\.id), ["keep_listening", "quick_picks", "daily_discover", "homepage_0"])
        XCTAssertEqual(ordered.first?.items.count, 2)

        // Hiding explicit songs empties Daily Discover; empty Quick Picks stays while it is on.
        let clean = HomeSections.ordered([.quickPicks(items: []), .dailyDiscover(items: [song("d", explicit: true)])],
                                         hideExplicit: true, showQuickPicks: true)
        XCTAssertEqual(clean.map(\.id), ["quick_picks"])
        XCTAssertTrue(HomeSections.ordered([.quickPicks(items: [song("q")])], hideExplicit: false, showQuickPicks: false).isEmpty)
    }

    func testEqualWeightsKeepFirstSeenOrder() {
        let ordered = HomeSections.ordered([
            .similarRecommendation(items: [song("a")], title: "B"),
            .similarRecommendation(items: [song("b")], title: "A")
        ], hideExplicit: false, showQuickPicks: true)
        XCTAssertEqual(ordered.map(\.id), ["similar_B", "similar_A"])
    }

    func testWithItemsKeepsTheKind() {
        let section = HomeSection.homePageSection(shelf("Mixed", [song("a")]), index: 4)
        let replaced = section.with(items: [song("b"), song("c")])
        XCTAssertEqual(replaced.id, "homepage_4")
        XCTAssertEqual(replaced.displayTitle, "Mixed")
        XCTAssertEqual(replaced.items.count, 2)
    }

    func testOnlyLibrarySectionsWaitForEnrichedTitles() {
        XCTAssertTrue(HomeSection.keepListening(items: []).showsEnrichedSongs)
        XCTAssertTrue(HomeSection.forgottenFavorites(items: []).showsEnrichedSongs)
        XCTAssertFalse(HomeSection.quickPicks(items: []).showsEnrichedSongs)
    }
}
