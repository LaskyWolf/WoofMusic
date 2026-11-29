"""Run the matching between played songs and new releases without iOS UI."""
from pathlib import Path
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
swift = shutil.which("swift")
if not swift:
    raise SystemExit("Swift is required to run the release match checks")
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
print("PASS: album id, single, credits, upload tags, album name, remix, other artist and empty names")
'''
with tempfile.TemporaryDirectory() as directory:
    path = Path(directory) / "main.swift"
    sources = ["Trop/Utilities/SongTitle.swift", "Trop/Activity/ReleaseMatch.swift"]
    path.write_text("\n".join((root / name).read_text() for name in sources) + checks)
    subprocess.run([swift, str(path)], cwd=directory, check=True)
