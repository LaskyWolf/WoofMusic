"""Check badges, which need Shared/BadgeKind.swift and so stay out of the Swift package tests."""
from pathlib import Path
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
swift = shutil.which("swift")
if not swift:
    raise SystemExit("Swift is required to run the rule checks")
checks = r'''
// Badges. Day 20,000 after 1970 is a Friday, and the phone is two hours ahead of GMT.
let zone = TimeZone(secondsFromGMT: 7200)!
func play(
    _ day: Int, hour: Int = 20, song: String = "a", artist: String = "A", minutes: Int = 1,
    show: String? = nil, length: Int = 0, isOwnFile: Bool = false
) -> RecapPlay {
    RecapPlay(
        songId: song, date: Date(timeIntervalSince1970: TimeInterval(day * 86_400 + hour * 3600 - 7200)), ms: Int64(minutes * 60_000),
        artist: artist, isEpisode: show != nil, show: show, length: length, isOwnFile: isOwnFile
    )
}
func earned(_ plays: [RecapPlay]) -> Set<BadgeKind> {
    Set(BadgeTally.badges(of: plays, timeZone: zone).filter(\.isUnlocked).map(\.kind))
}
assert(BadgeKind.allCases.count == 50 && Set(BadgeKind.allCases.map(\.name)).count == 50)
assert(earned([]).isEmpty)
assert(earned((0..<2).map { play(20_000 + $0, hour: 0, minutes: 60) }).contains(.nightOwl))
assert(!earned([play(20_000, hour: 0, minutes: 119)]).contains(.nightOwl))
assert(earned([play(20_000, minutes: 120)]) == [.primeTime])
assert(earned((0..<7).map { play(20_000 + $0, song: "\($0)") }) == [.streak])
assert(earned([0, 1, 2, 3, 5, 6, 7].map { play(20_000 + $0, song: "\($0)") }).isEmpty)
assert(earned((0..<10).map { _ in play(20_000) }) == [.firstSteps, .onRepeat])
assert(earned((0..<40).map { play(20_000, song: "\($0)", artist: "\($0 % 2)") }) == [.firstSteps, .fullBowl])
assert(earned((0..<25).map { play(20_000, song: "\($0 % 5)") }) == [.firstSteps, .takeover])
// Halloween, a Friday the 13th, New Year's Day and June 21, with more than a week between them.
assert(earned([20_027, 20_070, 20_089, 20_260].map { play($0, song: "\($0)") }) == [.spookyPup, .blackCat, .newYearPup, .musicDay, .boomerang])
assert(earned((0..<20).map { play(20_000 + $0 * 2) }) == [.firstSteps, .comfortSong])
assert(earned([play(20_000), play(20_180)]) == [.boomerang, .throwback])
assert(earned([play(20_000), play(20_007)]).isEmpty)
assert(earned((20..<22).map { play(20_000, hour: $0, minutes: 45, show: "S") }) == [.podcastPup, .longStory])
assert(earned((0..<10).map { play(20_000 + $0 * 2, song: "\($0)", show: "\($0)") }) == [.firstSteps, .showHopper])
assert(earned((0..<24).map { play(20_000, hour: $0) }).contains(.aroundTheClock))
assert(earned((0..<30).map { play(20_000 + $0, minutes: 30) }).isSuperset(of: [.ironPaw, .goodHabit, .bestBuddy]))
let pack = (0..<500).map { play(20_000 + $0 / 20, song: "\($0)", artist: "\($0 % 10)") }
assert(earned(pack).contains(.packLeader) && !earned(Array(pack.dropLast())).contains(.packLeader))
func songs(length: Int = 0, isOwnFile: Bool = false) -> Set<BadgeKind> {
    earned((0..<10).map { play(20_000, song: "\($0)", length: length, isOwnFile: isOwnFile) }).subtracting([.firstSteps])
}
assert(songs().isEmpty && songs(length: 120).isEmpty && songs(length: 480).isEmpty)
assert(songs(length: 119) == [.shortAndSweet] && songs(length: 481) == [.longJam] && songs(isOwnFile: true) == [.homeTapes])
// A share that drops later doesn't take its badge away, and keeps the day it was earned.
let owl = BadgeTally.badges(of: [play(20_000, hour: 1, minutes: 130), play(20_001, hour: 10, minutes: 900)], timeZone: zone)
assert(owl[0].kind == .nightOwl && owl[0].earnedOn == play(20_000, hour: 1).date && owl[0].progress < 1)
// Time Bender has no date, so it comes after the badges that have one, and before the ones still to earn.
let shelf = BadgeTally.badges(of: [play(20_000), play(20_180)], changedSpeed: true, timeZone: zone).newestFirst
assert(Set(shelf.prefix(2).map(\.kind)) == [.boomerang, .throwback] && shelf[2].kind == .timeBender && shelf[2].earnedOn == nil)
assert(shelf.dropFirst(3).allSatisfy { !$0.isUnlocked } && shelf[3].progress >= shelf[49].progress)

print("PASS: badge goals, days, special dates, shares, song lengths, the day each was earned, and their order")
'''
with tempfile.TemporaryDirectory() as directory:
    path = Path(directory) / "main.swift"
    sources = ["Shared/BadgeKind.swift", "Trop/Profile/BadgeTally.swift"]
    path.write_text("\n".join((root / name).read_text() for name in sources) + checks)
    subprocess.run([swift, str(path)], cwd=directory, check=True)
