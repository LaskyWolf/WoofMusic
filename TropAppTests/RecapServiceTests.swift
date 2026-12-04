import Foundation
import XCTest
@testable import Trop

/// Listening streaks, recap periods, and the stats' derived values.
final class RecapServiceTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(_ day: Int, _ hour: Int = 12, month: Int = 3) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    private var today: Date { calendar.startOfDay(for: date(10)) }

    func testDaysInARowEndingTodayCount() {
        let dates = [date(10, 8), date(9, 23), date(8, 1)]
        XCTAssertEqual(RecapService.streak(of: dates, today: today, calendar: calendar), 3)
    }

    func testAStreakEndingYesterdayStillCounts() {
        let dates = [date(9), date(8)]
        XCTAssertEqual(RecapService.streak(of: dates, today: today, calendar: calendar), 2)
    }

    func testAMissedDayEndsTheStreak() {
        let dates = [date(10), date(8), date(7)]
        XCTAssertEqual(RecapService.streak(of: dates, today: today, calendar: calendar), 1)
    }

    func testManyPlaysOnOneDayCountOnce() {
        let dates = [date(10, 1), date(10, 2), date(10, 23)]
        XCTAssertEqual(RecapService.streak(of: dates, today: today, calendar: calendar), 1)
    }

    func testNoPlaysMakeNoStreak() {
        XCTAssertEqual(RecapService.streak(of: [], today: today, calendar: calendar), 0)
        XCTAssertEqual(RecapService.streak(of: [date(5)], today: today, calendar: calendar), 0)
    }

    func testStreakCrossesAMonthEnd() {
        let firstOfApril = calendar.startOfDay(for: date(1, month: 4))
        let dates = [date(1, month: 4), date(31), date(30)]
        XCTAssertEqual(RecapService.streak(of: dates, today: firstOfApril, calendar: calendar), 3)
    }

    /// The periods use the device calendar, so these check how they fit together.
    func testLastMonthEndsWhereThisMonthStarts() {
        let now = date(15)
        let thisMonth = RecapService.month(containing: now)
        let lastMonth = RecapService.lastMonth(from: now)
        XCTAssertTrue(thisMonth.contains(now))
        XCTAssertEqual(lastMonth.end, thisMonth.start)
        XCTAssertGreaterThan(lastMonth.duration, 27 * 86_400)
        XCTAssertLessThan(lastMonth.duration, 32 * 86_400)
    }

    func testMonthToDateRunsFromTheMonthStartToNow() {
        let now = date(15)
        let interval = RecapService.monthToDate(now)
        XCTAssertEqual(interval.start, RecapService.month(containing: now).start)
        XCTAssertEqual(interval.end, now)
    }

    func testStatsWithoutPlaysAreEmptyAndListOnlyUnlockedBadges() {
        let earned = RecapBadge(kind: .nightOwl, isUnlocked: true, earnedOn: date(3), progress: 1, progressText: "1/1")
        let locked = RecapBadge(kind: .earlyBird, isUnlocked: false, earnedOn: nil, progress: 0.5, progressText: "1/2")
        let stats = RecapStats(
            interval: DateInterval(start: date(1), end: date(31)),
            totalMinutes: 0,
            plays: 0,
            weeklyMinutes: [],
            topSong: nil,
            topArtists: [],
            badges: [earned, locked],
            newBadges: []
        )
        XCTAssertTrue(stats.isEmpty)
        XCTAssertEqual(stats.unlocked, [earned])
    }
}
