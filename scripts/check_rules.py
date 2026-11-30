"""Run small rules that need no iOS UI: played releases, playlist moves, songs with their music videos, Crate Dig, and badges."""
from pathlib import Path
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
swift = shutil.which("swift")
if not swift:
    raise SystemExit("Swift is required to run the rule checks")
checks = r'''
let single = ReleaseMatch(artist: "Mira Vale", title: "Night Drive (feat. Oto)", albumId: "MPREb_1")
assert(single.includes(artists: "Someone", title: "Other", album: nil, albumId: "MPREb_1"))
assert(single.includes(artists: "Mira Vale, Oto", title: "Night Drive", album: nil, albumId: nil))
assert(single.includes(artists: "mira vale", title: "Night Drive [Official Video]", album: nil, albumId: nil))
assert(single.includes(artists: "Mira Vale", title: "Opening", album: "Night Drive", albumId: "MPREb_2"))
assert(!single.includes(artists: "Mira Vale", title: "Night Drive (Remix)", album: nil, albumId: nil))
assert(!single.includes(artists: "Someone", title: "Night Drive", album: nil, albumId: nil))
assert(!single.includes(artists: "", title: "", album: nil, albumId: nil))
assert(!ReleaseMatch(artist: "", title: "Night Drive", albumId: "MPREb_1").includes(artists: "Mira Vale", title: "Night Drive", album: nil, albumId: nil))
assert(!ReleaseMatch(artist: "Mira Vale", title: "???", albumId: "MPREb_1").includes(artists: "Mira Vale", title: "!!!", album: nil, albumId: nil))

// Playlist moves: the row above names the new place, or the row below when that one has no id.
func move(_ index: Int, _ ids: [String?]) -> [String: String]? { PlaylistReorder.action(for: index, in: ids) as? [String: String] }
assert(move(2, ["a", "b", "c"]) == ["action": "ACTION_MOVE_VIDEO_AFTER", "setVideoId": "c", "movedSetVideoIdPredecessor": "b"])
assert(move(0, ["a", "b", "c"]) == ["action": "ACTION_MOVE_VIDEO_BEFORE", "setVideoId": "a", "movedSetVideoIdSuccessor": "b"])
assert(move(1, [nil, "b", "c"]) == ["action": "ACTION_MOVE_VIDEO_BEFORE", "setVideoId": "b", "movedSetVideoIdSuccessor": "c"])
assert(move(0, [nil, "b"]) == nil)
assert(move(0, ["a"]) == nil)
// When YouTube brings back another order, each row goes after the one above it on the page.
func repairs(_ saved: [String?], _ page: [String?]) -> [[String]] {
    PlaylistReorder.repairs(of: saved, toMatch: page).map {
        [$0["action"], $0["setVideoId"], $0["movedSetVideoIdPredecessor"]].compactMap { $0 as? String }
    }
}
assert(repairs(["a", "b", "c"], ["a", "b", "c"]).isEmpty)
assert(repairs(["a", "b", "c"], ["c", "a", "b"]) == [["ACTION_MOVE_VIDEO_AFTER", "a", "c"], ["ACTION_MOVE_VIDEO_AFTER", "b", "a"]])
assert(repairs(["new", "a", nil, "b"], ["a", "gone", "b", nil]).isEmpty)
assert(repairs(["new", "a", "b"], ["b", "gone", nil, "a"]) == [["ACTION_MOVE_VIDEO_AFTER", "a", "b"]])
assert(PlaylistReorder.landing(from: [0], to: 3) == 2)
assert(PlaylistReorder.landing(from: [2], to: 0) == 0)
assert(PlaylistReorder.landing(from: [1], to: 1) == nil)
assert(PlaylistReorder.landing(from: [1], to: 2) == nil)

// A music video is its song's video only when the title, the recording and an artist all match.
func isVideo(_ video: String, by artists: [String] = ["Mira Valé"], _ seconds: Int = 0, of song: String = "Night Drive", _ length: Int = 200) -> Bool {
    VideoMatch.isSameSong(
        .init(title: song, artists: ["Mira Vale", "Oto"], duration: length),
        video: .init(title: video, artists: artists, duration: seconds)
    )
}
assert(isVideo("Night Drive"))
assert(isVideo("Night Drive (Official Video)", 261))
assert(isVideo("Mira Valé - Night Drive [Official Music Video]", 190))
assert(isVideo("night drive (Lyric Video)", by: ["OTO"], 200))
assert(isVideo("Night Drive", of: "Night Drive (feat. Oto)", 200))
assert(isVideo("Night Drive (Live)", of: "Night Drive - Live"))
assert(isVideo("Night Drive (Live)", 200, of: "Night Drive (Live)", 205))
assert(isVideo("Live and Learn (Official Video)", of: "Live and Learn"))
assert(isVideo("夜のドライブ (Official Video)", of: "夜のドライブ"))
assert(!isVideo("Night Drive (Live Video)"))
assert(!isVideo("Night Drive (Official Remix Video)"))
assert(!isVideo("Night Drive (Official Acoustic Video)"))
assert(!isVideo("Night Drive (Dance Performance Video)"))
assert(!isVideo("Night Drive", of: "Night Drive (Slowed)"))
assert(!isVideo("Night Drive (Official Video)", by: ["Someone"]))
assert(!isVideo("Night Drive (Official Video)", by: []))
assert(!isVideo("Night Driver"))
assert(!isVideo("Night Drive", 320 + 1))
assert(!isVideo("Night Drive", 169))
assert(!isVideo("!!!", of: "???"))

// Crate Dig: the right record scores and changes the clue, and a wrong one costs time.
let plainCovers = (0..<CrateDigRound.recordCount).map { $0 < 4 }
for _ in 0..<200 {
    var round = CrateDigRound(plain: plainCovers, isTimed: true)
    assert(round.target != 0 && !plainCovers[round.target])
    for pull in 1...20 {
        let old = round.target
        assert(round.pull(old) && round.found == pull)
        assert(round.target != old && !plainCovers[round.target])
    }
    assert(!round.pull(0) && round.found == 20 && round.timeLeft == CrateDigRound.seconds - CrateDigRound.penalty)
    round.spend(CrateDigRound.seconds - CrateDigRound.penalty - 1)
    assert(!round.isOver)
    // The last penalty can't go below zero, and nothing counts once the round is over.
    assert(!round.pull(0) && round.isOver && round.timeLeft == 0)
    assert(!round.pull(round.target) && round.found == 20)
}
// With fewer than two good covers, every record can be a clue. Without a time limit, time costs nothing.
var untimed = CrateDigRound(plain: (0..<CrateDigRound.recordCount).map { $0 != 5 }, isTimed: false)
untimed.spend(1000)
for _ in 0..<CrateDigRound.recordCount {
    assert(!untimed.isOver && !untimed.pull((untimed.target + 1) % CrateDigRound.recordCount))
    assert(untimed.pull(untimed.target))
}
assert(untimed.isOver && untimed.found == CrateDigRound.recordCount)

func sample(_ color: (Int) -> [UInt8]) -> [UInt8] { (0..<CoverSample.side * CoverSample.side).flatMap { color($0) + [255] } }
let red = sample { _ in [200, 20, 20] }
let stripes = sample { $0 % 2 == 0 ? [200, 20, 20] : [20, 20, 200] }
assert(CoverSample.isSame(red, sample { [UInt8(196 + $0 % 8), 22, 18] }) && !CoverSample.isSame(red, stripes))
assert(!CoverSample.isSame([], []) && !CoverSample.isSame(red, []))
// A colour with different amounts of red, green and blue is still plain.
assert(CoverSample.isPlain(red) && CoverSample.isPlain([]) && !CoverSample.isPlain(stripes))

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
print("PASS: Crate Dig clues, score, penalty, end of a round, no time limit, and same and plain covers")
print("PASS: music videos with tags, an artist prefix, accents, other alphabets and intros; other versions, artists and lengths stay apart")
print("PASS: playlist moves down, up, next to a row without an id, and back to the same place")
print("PASS: album id, single, credits, upload tags, album name, remix, other artist and empty names")
'''
with tempfile.TemporaryDirectory() as directory:
    path = Path(directory) / "main.swift"
    sources = ["Trop/Utilities/SongTitle.swift", "Trop/Activity/ReleaseMatch.swift", "Trop/Services/PlaylistReorder.swift", "Trop/Utilities/VideoMatch.swift", "Trop/Home/CrateDigRound.swift",
               "Shared/BadgeKind.swift", "Trop/Profile/BadgeTally.swift"]
    path.write_text("\n".join((root / name).read_text() for name in sources) + checks)
    subprocess.run([swift, str(path)], cwd=directory, check=True)
