import XCTest
@testable import TropLogic

final class RecapTallyTests: XCTestCase {
    private let calendar = Calendar(identifier: .gregorian)
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func play(_ song: String, day: Int, minutes: Int64, artist: String?, episode: Bool = false) -> RecapPlay {
        RecapPlay(songId: song, date: start.addingTimeInterval(Double(day) * 86_400),
                  ms: minutes * 60_000, artist: artist, isEpisode: episode)
    }

    func testCountsWeeksSongsAndArtists() {
        let interval = DateInterval(start: start, duration: 30 * 86_400)
        let plays = [
            play("a", day: 0, minutes: 3, artist: "X"),
            play("a", day: 8, minutes: 3, artist: "X"),
            play("b", day: 29, minutes: 10, artist: "Y"),
            play("ep", day: 1, minutes: 60, artist: "Show", episode: true)
        ]
        let tally = RecapTally(plays: plays, interval: interval, calendar: calendar)
        XCTAssertEqual(tally.totalMs, 76 * 60_000)
        // 30 days make 4 weeks; day 29 lands in the last one.
        XCTAssertEqual(tally.weeklyMs, [63, 3, 0, 10].map { $0 * 60_000 })
        XCTAssertEqual(tally.songPlays, ["a": 2, "b": 1])
        XCTAssertEqual(tally.topSongId, "a")
        // Episodes count towards time, never towards artists.
        XCTAssertEqual(tally.topArtistNames, ["Y", "X"])
        XCTAssertEqual(tally.artistPlays, ["X": 2, "Y": 1])
        XCTAssertEqual(tally.artistTopSong, ["X": "a", "Y": "b"])
    }

    func testEqualCountsPickTheLowerIdAndName() {
        let interval = DateInterval(start: start, duration: 7 * 86_400)
        let plays = [play("z", day: 0, minutes: 2, artist: "B"), play("y", day: 1, minutes: 2, artist: "A")]
        let tally = RecapTally(plays: plays, interval: interval, calendar: calendar)
        XCTAssertEqual(tally.topSongId, "y")
        XCTAssertEqual(tally.topArtistNames, ["A", "B"])
    }
}
