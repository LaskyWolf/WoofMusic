import XCTest
@testable import TropLogic

/// The days History and Recap give YouTube Music's history shelves.
final class ShelfDatesTests: XCTestCase {
    private let cal = Calendar.current
    /// Tuesday 17 November 2026, noon.
    private var now: Date { cal.date(from: DateComponents(year: 2026, month: 11, day: 17, hour: 12))! }

    private func ymd(_ date: Date?) -> String {
        guard let date else { return "nil" }
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return "\(c.year!)-\(c.month!)-\(c.day!)"
    }

    func testTitlesThatNameOneDay() {
        let cases = [
            ("Today", "2026-11-17"), (" yesterday ", "2026-11-16"), ("Sunday", "2026-11-15"), ("Tuesday", "2026-11-10"),
            ("November 12", "2026-11-12"), ("December 3", "2025-12-3"), ("Nov 12, 2024", "2024-11-12"), ("Last week", "nil")
        ]
        for (title, want) in cases {
            XCTAssertEqual(ymd(ShelfDates.day(forTitle: title, now: now)), want, title)
        }
    }

    func testPeriodShelvesGetOneDayInside() {
        let cases = [
            ("Today", "2026-11-17"), ("Last week", "2026-11-10"), ("Last month", "2026-10-17"),
            ("September", "2026-9-15"), ("December", "2025-12-15"), ("March 2024", "2024-3-15"), ("Someday", "nil")
        ]
        for (title, want) in cases {
            XCTAssertEqual(ymd(ShelfDates.periodDate(title, now: now, calendar: cal)), want, title)
        }
    }
}
