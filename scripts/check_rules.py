"""Run small rules that need no iOS UI: played releases and playlist moves."""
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
print("PASS: playlist moves down, up, next to a row without an id, and back to the same place")
print("PASS: album id, single, credits, upload tags, album name, remix, other artist and empty names")
'''
with tempfile.TemporaryDirectory() as directory:
    path = Path(directory) / "main.swift"
    sources = ["Trop/Utilities/SongTitle.swift", "Trop/Activity/ReleaseMatch.swift", "Trop/Services/PlaylistReorder.swift"]
    path.write_text("\n".join((root / name).read_text() for name in sources) + checks)
    subprocess.run([swift, str(path)], cwd=directory, check=True)
