import XCTest
@testable import TropLogic

/// Badge goals, days, special dates, shares, song lengths, the day each was earned, and their order.
/// Day 20,000 after 1970 is a Friday, and the phone is two hours ahead of GMT.
final class BadgeTallyTests: XCTestCase {
    private let zone = TimeZone(secondsFromGMT: 7200)!

    private func play(
        _ day: Int, hour: Int = 20, song: String = "a", artist: String = "A", minutes: Int = 1,
        show: String? = nil, length: Int = 0, isOwnFile: Bool = false
    ) -> RecapPlay {
        RecapPlay(
            songId: song, date: Date(timeIntervalSince1970: TimeInterval(day * 86_400 + hour * 3600 - 7200)), ms: Int64(minutes * 60_000),
            artist: artist, isEpisode: show != nil, show: show, length: length, isOwnFile: isOwnFile
        )
    }

    private func earned(_ plays: [RecapPlay]) -> Set<BadgeKind> {
        Set(BadgeTally.badges(of: plays, timeZone: zone).filter(\.isUnlocked).map(\.kind))
    }

    /// Badges from 10 different songs on one day, without First Steps.
    private func songs(length: Int = 0, isOwnFile: Bool = false) -> Set<BadgeKind> {
        earned((0..<10).map { play(20_000, song: "\($0)", length: length, isOwnFile: isOwnFile) }).subtracting([.firstSteps])
    }

    func testFiftyBadgesWithDifferentNames() {
        assert(BadgeKind.allCases.count == 50)
        assert(Set(BadgeKind.allCases.map(\.name)).count == 50)
        assert(earned([]).isEmpty)
    }

    func testTimeOfDayBadges() {
        assert(earned((0..<2).map { play(20_000 + $0, hour: 0, minutes: 60) }).contains(.nightOwl))
        assert(!earned([play(20_000, hour: 0, minutes: 119)]).contains(.nightOwl))
        assert(earned([play(20_000, minutes: 120)]) == [.primeTime])
        assert(earned((0..<24).map { play(20_000, hour: $0) }).contains(.aroundTheClock))
    }

    func testStreakBadges() {
        assert(earned((0..<7).map { play(20_000 + $0, song: "\($0)") }) == [.streak])
        assert(earned([0, 1, 2, 3, 5, 6, 7].map { play(20_000 + $0, song: "\($0)") }).isEmpty)
        assert(earned((0..<30).map { play(20_000 + $0, minutes: 30) }).isSuperset(of: [.ironPaw, .goodHabit, .bestBuddy]))
    }

    func testSongAndArtistBadges() {
        assert(earned((0..<10).map { _ in play(20_000) }) == [.firstSteps, .onRepeat])
        assert(earned((0..<40).map { play(20_000, song: "\($0)", artist: "\($0 % 2)") }) == [.firstSteps, .fullBowl])
        assert(earned((0..<25).map { play(20_000, song: "\($0 % 5)") }) == [.firstSteps, .takeover])
        assert(earned((0..<20).map { play(20_000 + $0 * 2) }) == [.firstSteps, .comfortSong])
    }

    func testPackLeaderNeedsFiveHundredPlays() {
        let pack = (0..<500).map { play(20_000 + $0 / 20, song: "\($0)", artist: "\($0 % 10)") }
        assert(earned(pack).contains(.packLeader))
        assert(!earned(Array(pack.dropLast())).contains(.packLeader))
    }

    /// Halloween, a Friday the 13th, New Year's Day and June 21, with more than a week between them.
    func testSpecialDatesAndReturns() {
        assert(earned([20_027, 20_070, 20_089, 20_260].map { play($0, song: "\($0)") }) == [.spookyPup, .blackCat, .newYearPup, .musicDay, .boomerang])
        assert(earned([play(20_000), play(20_180)]) == [.boomerang, .throwback])
        assert(earned([play(20_000), play(20_007)]).isEmpty)
    }

    func testPodcastBadges() {
        assert(earned((20..<22).map { play(20_000, hour: $0, minutes: 45, show: "S") }) == [.podcastPup, .longStory])
        assert(earned((0..<10).map { play(20_000 + $0 * 2, song: "\($0)", show: "\($0)") }) == [.firstSteps, .showHopper])
    }

    func testSongLengthAndOwnFileBadges() {
        assert(songs().isEmpty)
        assert(songs(length: 120).isEmpty)
        assert(songs(length: 480).isEmpty)
        assert(songs(length: 119) == [.shortAndSweet])
        assert(songs(length: 481) == [.longJam])
        assert(songs(isOwnFile: true) == [.homeTapes])
    }

    /// A share that drops later doesn't take its badge away, and keeps the day it was earned.
    func testBadgeStaysAfterItsShareDrops() {
        let owl = BadgeTally.badges(of: [play(20_000, hour: 1, minutes: 130), play(20_001, hour: 10, minutes: 900)], timeZone: zone)
        assert(owl[0].kind == .nightOwl)
        assert(owl[0].earnedOn == play(20_000, hour: 1).date)
        assert(owl[0].progress < 1)
    }

    /// Time Bender has no date, so it comes after the badges that have one, and before the ones still to earn.
    func testNewestFirstOrder() {
        let shelf = BadgeTally.badges(of: [play(20_000), play(20_180)], changedSpeed: true, timeZone: zone).newestFirst
        assert(Set(shelf.prefix(2).map(\.kind)) == [.boomerang, .throwback])
        assert(shelf[2].kind == .timeBender)
        assert(shelf[2].earnedOn == nil)
        assert(shelf.dropFirst(3).allSatisfy { !$0.isUnlocked })
        assert(shelf[3].progress >= shelf[49].progress)
    }
}
