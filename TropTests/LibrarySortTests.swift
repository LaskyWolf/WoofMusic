import XCTest
@testable import TropLogic

/// Library's order, the same as the desktop app's.
final class LibrarySortTests: XCTestCase {
    func testSavedIsNewestFirstAndNameKeepsTheList() {
        let day = { (n: Double) in Date(timeIntervalSince1970: n * 86_400) }
        // In name order: a and d have no date, b and c were saved the same day.
        let items: [(String, Date?)] = [("a", nil), ("b", day(2)), ("c", day(2)), ("d", nil), ("e", day(1))]
        let names = { (sort: LibrarySort) in sort.sorted(items) { $0.1 }.map(\.0).joined() }
        XCTAssertEqual(names(.saved), "bcead")
        XCTAssertEqual(names(.name), "abcde")
    }

    func testStoredValuesMatchTheDesktop() {
        XCTAssertEqual(LibrarySort.allCases.map(\.rawValue), ["saved", "name"])
    }
}
