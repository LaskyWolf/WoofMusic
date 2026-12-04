"""Run the play sync rules of docs/play-sync.md on the app's own code.

Usage: python3 scripts/check_play_sync.py
"""
from datetime import datetime, timedelta
from pathlib import Path
import re
import shutil
import sqlite3
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
source = (root / "Trop/Core/Sync/PlayWeek.swift").read_text()

# Times keep their exact millisecond both ways.
read_sql, write_sql = (re.search(rf'static let {name} =\s+"(.+)"\n', source)[1] for name in ("timeSQL", "timestampSQL"))
week = 604_800_000
last = 253_402_300_800_000 // week - 1
database = sqlite3.connect(":memory:")
times = [0, 1, 999, week - 1, week, 1764430000123, 1764430056001, 1764430059999, (last + 1) * week - 1]
for time in times + [1764430000000 + step * 86_399_989 for step in range(1000)]:
    # GRDB saves a Date as "yyyy-MM-dd HH:mm:ss.SSS" in UTC.
    saved = (datetime(1970, 1, 1) + timedelta(milliseconds=time)).isoformat(" ", "milliseconds")
    assert database.execute(f"SELECT {write_sql}", (time // 1000, time % 1000)).fetchone()[0] == saved, time
    assert database.execute(f"SELECT {read_sql} FROM (SELECT ? AS timestamp)", (saved,)).fetchone()[0] == time, time
assert database.execute(f"SELECT {read_sql} FROM (SELECT 'nonsense' AS timestamp)").fetchone()[0] is None
print("PASS: times keep their exact millisecond both ways")

# Every deleted play is remembered.
deletes = [
    (path.name, line.strip())
    for path in (root / "Trop").rglob("*.swift")
    for line in path.read_text().splitlines()
    if re.search(r"\bPlayEvent\.(delete|filter\(.*delete)|DELETE FROM event\b", line)
]
assert sorted(name for name, _ in deletes) == ["DatabaseService.swift", "PlaySync.swift"], deletes
print("PASS: plays are deleted only where deleted_play remembers them")

swift = shutil.which("swift")
if not swift:
    print("BLOCKED: the merge rules need a Swift toolchain")
    raise SystemExit(2)

checks = r'''
func check(_ isRight: Bool, _ name: String = "", line: Int = #line) {
    guard !isRight else { return }
    print("FAIL: line \(line) of the checks \(name)")
    exit(1)
}

struct Cases: Decodable {
    struct Merge: Decodable { let name: String, local: SyncValues, remote: SyncValues, result: SyncValues }
    let merge: [Merge]
}
let cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
check(!cases.merge.isEmpty)
for item in cases.merge {
    guard let local = PlayWeek(item.local), let remote = PlayWeek(item.remote) else {
        check(false, item.name)
        continue
    }
    let merged = local.merged(into: remote)
    check(merged.values == item.result, item.name)
    check(local.merged(into: merged) == merged, "\(item.name), twice")
}
print("PASS: \(cases.merge.count) cases shared with the desktop app")

for broken in [#"{"plays":[]}"#, #"{"plays":{"1 a":"1"}}"#, #"{"plays":{"1 a":1.5}}"#, #"{"songs":{"a":1}}"#, #"{"songs":null}"#] {
    check(PlayWeek(try JSONDecoder().decode(SyncValues.self, from: Data(broken.utf8))) == nil, broken)
}
let play = PlayWeek.play("604800000 a b", in: 1)
check(play?.time == 604_800_000 && play?.songId == "a b")
for key in ["604799999 a", "0604800000 a", "+604800000 a", "604800000", "604800000 ", "x a", ""] {
    check(PlayWeek.play(key, in: 1) == nil, key)
}
check(PlayWeek.week(of: 604_799_999) == 0 && PlayWeek.week(of: 604_800_000) == 1 && PlayWeek.start(of: 2) == 1_209_600_000)
print("PASS: content that can't be read, and play keys")

check(SyncBox.accountName("Pup@Example.com", code: "7KQ2-M9XD-4FHT-0WCB") == "a6fb37e844ffc6139b328d026d59fc33")
print("PASS: the account name's test vector")
'''
with tempfile.TemporaryDirectory() as directory:
    path = Path(directory) / "main.swift"
    path.write_text((root / "Trop/Core/Sync/SyncState.swift").read_text() + source + checks)
    subprocess.run([swift, str(path), str(root / "scripts/play_sync_cases.json")], cwd=directory, check=True)
