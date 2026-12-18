import XCTest
@testable import TropLogic

/// The desktop app checks the same file: both apps must show these Recap numbers.
final class RecapCasesTests: XCTestCase {
    private struct Case: Decodable {
        let timeZone: String
        let month: String
        let weeks: [Week]
        let expected: Expected
    }

    /// A Woof Cloud week blob: plays keyed "<ms since 1970> <song id>".
    private struct Week: Decodable {
        let plays: [String: Int64]
        let songs: [String: Song]
    }

    private struct Song: Decodable {
        let artist: String
    }

    private struct Expected: Decodable {
        let totalMinutes: Int64
        let plays: Int
        let weeklyMinutes: [Int64]
        let topArtists: [Artist]
    }

    private struct Artist: Decodable {
        let name: String
        let minutes: Int64
    }

    func testSharedRecapCase() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/recap_cases.json")
        let recap = try JSONDecoder().decode(Case.self, from: Data(contentsOf: url))

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: recap.timeZone))
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM"
        let monthStart = try XCTUnwrap(formatter.date(from: recap.month))
        let interval = try XCTUnwrap(calendar.dateInterval(of: .month, for: monthStart))

        let plays = recap.weeks.flatMap { week in
            week.plays.compactMap { key, ms -> RecapPlay? in
                let parts = key.split(separator: " ", maxSplits: 1)
                guard parts.count == 2, let at = Int64(parts[0]) else { return nil }
                let id = String(parts[1])
                return RecapPlay(songId: id, date: Date(timeIntervalSince1970: Double(at) / 1000),
                                 ms: ms, artist: week.songs[id]?.artist, isEpisode: false)
            }
        }
        // RecapService keeps only the period's plays.
        .filter { interval.contains($0.date) && $0.date < interval.end }

        let tally = RecapTally(plays: plays, interval: interval, calendar: calendar)
        let want = recap.expected
        XCTAssertEqual(tally.totalMs / 60_000, want.totalMinutes)
        XCTAssertEqual(plays.count, want.plays)
        XCTAssertEqual(tally.weeklyMs.map { $0 / 60_000 }, want.weeklyMinutes)
        XCTAssertEqual(tally.topArtistNames, want.topArtists.map(\.name))
        XCTAssertEqual(tally.topArtistNames.map { (tally.artistMs[$0] ?? 0) / 60_000 },
                       want.topArtists.map(\.minutes))
    }
}
