"""Run small rules that need no iOS UI: played releases, playlist moves, songs with their music videos, and Crate Dig."""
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
print("PASS: Crate Dig clues, score, penalty, end of a round, no time limit, and same and plain covers")
print("PASS: music videos with tags, an artist prefix, accents, other alphabets and intros; other versions, artists and lengths stay apart")
print("PASS: playlist moves down, up, next to a row without an id, and back to the same place")
print("PASS: album id, single, credits, upload tags, album name, remix, other artist and empty names")
'''
with tempfile.TemporaryDirectory() as directory:
    path = Path(directory) / "main.swift"
    sources = ["Trop/Utilities/SongTitle.swift", "Trop/Activity/ReleaseMatch.swift", "Trop/Services/PlaylistReorder.swift", "Trop/Utilities/VideoMatch.swift", "Trop/Home/CrateDigRound.swift"]
    path.write_text("\n".join((root / name).read_text() for name in sources) + checks)
    subprocess.run([swift, str(path)], cwd=directory, check=True)
