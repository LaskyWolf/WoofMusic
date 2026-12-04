import XCTest
@testable import Trop

/// How Home merges and filters YouTube's shelves, and the saved copy of the last page.
@MainActor
final class HomeViewModelTests: XCTestCase {
    private var file: URL!

    override func setUp() {
        super.setUp()
        file = FileManager.default.temporaryDirectory.appending(path: "HomeViewModelTests-\(UUID().uuidString).json")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: file)
        super.tearDown()
    }

    private func song(_ id: String, explicit: Bool) -> YTItem {
        .song(SongItem(videoId: id, title: id, artists: [], duration: 180, isExplicit: explicit))
    }

    private func model(shelves: [HomePage.Section]) -> HomeViewModel {
        let model = HomeViewModel()
        model.homePage = HomePage(chips: [], sections: shelves, continuation: nil)
        return model
    }

    func testHidingExplicitFiltersTheShelf() {
        let model = model(shelves: [HomePage.Section(title: "Fresh finds", items: [song("a", explicit: true), song("b", explicit: false)])])
        model.hideExplicit = true
        XCTAssertEqual(model.homeSections.map(\.items.count), [1])
        model.hideExplicit = false
        XCTAssertEqual(model.homeSections.map(\.items.count), [2])
    }

    func testShelfWithOnlyExplicitSongsDisappears() {
        let model = model(shelves: [HomePage.Section(title: "Fresh finds", items: [song("a", explicit: true)])])
        model.hideExplicit = true
        XCTAssertTrue(model.homeSections.isEmpty)
    }

    func testShelvesThatRepeatLibraryAreHidden() {
        let model = model(shelves: [
            HomePage.Section(title: "From your library", items: [song("a", explicit: false)]),
            HomePage.Section(title: "Fresh finds", items: [song("b", explicit: false)])
        ])
        model.hideExplicit = false
        XCTAssertEqual(model.homeSections.map(\.displayTitle), ["Fresh finds"])
    }

    func testLogoutSignsOut() {
        let model = HomeViewModel()
        model.isLoggedIn = true
        model.handleLogout()
        XCTAssertFalse(model.isLoggedIn)
        XCTAssertTrue(model.homeSections.isEmpty)
    }

    func testClearingTheChipLeavesNoChipLoading() {
        let model = model(shelves: [HomePage.Section(title: "Fresh finds", items: [song("a", explicit: false)])])
        model.toggleChip(nil)
        XCTAssertNil(model.selectedChip)
        XCTAssertFalse(model.isChipLoading)
    }

    func testNoMorePagesLoadFarFromTheEnd() {
        let model = HomeViewModel()
        model.homePage = HomePage(chips: [], sections: [], continuation: "next")
        model.loadMoreIfNeeded(currentIndex: 0, total: 10)
        XCTAssertFalse(model.isLoadingMore)
    }

    func testNoMorePagesLoadWithoutAContinuation() {
        let model = HomeViewModel()
        model.loadMoreIfNeeded(currentIndex: 9, total: 10)
        XCTAssertFalse(model.isLoadingMore)
    }

    func testSavedHomeFileBelongsToTheProfile() {
        XCTAssertEqual(SavedHome.file.lastPathComponent, "home-\(ProfileStorage.active).json")
    }

    func testSavedJSONIsWrittenToTheFile() throws {
        SavedHome.write(["key": "value"], to: file)
        let data = try Data(contentsOf: file)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: String]
        XCTAssertEqual(json, ["key": "value"])
    }

    func testInvalidJSONIsNotWritten() {
        SavedHome.write(["date": Date()], to: file)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testMissingOrUnreadableFileGivesNoPage() throws {
        XCTAssertNil(SavedHome.page(from: file))
        try Data("not json".utf8).write(to: file)
        XCTAssertNil(SavedHome.page(from: file))
    }
}
