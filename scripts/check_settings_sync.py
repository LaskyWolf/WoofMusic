"""Run the settings sync rules of docs/settings-sync.md on the app's own code.

Usage: python3 scripts/check_settings_sync.py
"""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]

# The app syncs exactly the keys in the document.
listed = re.search(r"^`settings\.` followed by: (.+?)\. Also `lyricsProviderOrder`\.$", (root / "docs/settings-sync.md").read_text(), re.M)
documented = set(re.findall(r"`(\w+)`", listed[1]))
source = (root / "Trop/Core/Sync/SyncedSetting.swift").read_text()
table = source.split("private static let all: [SyncedSetting] = [")[1].split("\n    ]\n")[0]
names = re.findall(r'^        (?:(?:toggle|option|text|number)\("(\w+)", \\\.(\w+)|(\w+)),?', table, re.M)
synced = [name or other for name, _, other in names]
assert all(name == path for name, path, _ in names if name), "a key doesn't match its setting"
assert len(synced) == len(set(synced)) and set(synced) == documented | {"lyricsProviderOrder"}, set(synced) ^ documented
store = (root / "Trop/Core/Settings/SettingsStore.swift").read_text()
assert all(f'static let {name} = "settings.{name}"' in store for name in documented), "a synced key isn't a saved key"
print("PASS: synced keys match the document and the saved keys")

swift = shutil.which("swift")
if not swift:
    print("BLOCKED: the sync rules need a Swift toolchain")
    raise SystemExit(2)

checks = r'''
func check(_ isRight: Bool, _ name: String = "", line: Int = #line) {
    guard !isRight else { return }
    print("FAIL: line \(line) of the checks \(name)")
    exit(1)
}

struct Cases: Decodable {
    struct Capture: Decodable { let name: String, local: SyncValues, entries: SyncEntries?, now: Int, result: SyncEntries }
    struct Merge: Decodable { let name: String, entries: SyncEntries, remote: SyncEntries, result: SyncEntries }
    let capture: [Capture], merge: [Merge]
}
let cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
check(!cases.capture.isEmpty && !cases.merge.isEmpty)
for item in cases.capture { check(SyncState.capture(item.local, into: item.entries, now: item.now) == item.result, item.name) }
for item in cases.merge { check(SyncState.merge(item.entries, item.remote) == item.result, item.name) }
print("PASS: \(cases.capture.count + cases.merge.count) cases shared with the desktop app")

// Values come back as they were, and times stay whole numbers.
let json = #"{"format":1,"values":{"a":{"v":[null,true,1,1.5,"x",{"b":[]}],"t":1764430000000}}}"#
let content = try JSONDecoder().decode(SyncContent.self, from: Data(json.utf8))
check(content.values["a"]?.v == .list([.null, .bool(true), .number(1), .number(1.5), .text("x"), .object(["b": .list([])])]))
let written = String(decoding: try JSONEncoder().encode(content), as: UTF8.self)
check(written.contains(#""t":1764430000000"#) && !written.contains("1.0"), written)
check(try JSONDecoder().decode(SyncContent.self, from: Data(written.utf8)).values == content.values)

let defaults: SyncValues = ["tab": .number(0), "theme": .text("system"), SyncState.autoMix: .bool(false), SyncState.crossfade: .bool(false)]
func settings(_ changes: SyncValues = [:]) -> SyncValues { defaults.merging(changes) { $1 } }
func sync(_ state: inout SyncState, _ local: SyncValues, _ merged: SyncEntries, at now: Int) -> (changes: SyncValues, needsSync: Bool) {
    state.finish(local, defaults: defaults, merged: merged, now: now) { key, value in key != "tab" || value != .number(1) }
}

// A new account gets only what isn't a default, and a device that joins takes the account's values.
var state = SyncState()
check(state.capture(settings(["theme": .text("dark")]), defaults: defaults, now: 100) == ["theme": SyncEntry(v: .text("dark"), t: 0)])
var result = sync(&state, settings(["theme": .text("dark")]), ["theme": SyncEntry(v: .text("light"), t: 0)], at: 100)
check(result.changes == ["theme": .text("light")] && !result.needsSync)

// Once applied, it isn't a change made here. Going back to the default is one.
check(state.capture(settings(["theme": .text("light")]), defaults: defaults, now: 200)["theme"]?.t == 0)
check(state.capture(settings(), defaults: defaults, now: 300)["theme"] == SyncEntry(v: .text("system"), t: 300))

// A value this app doesn't offer stays, until the person picks another.
state = SyncState()
let library: SyncEntries = ["tab": SyncEntry(v: .number(1), t: 50), "other": SyncEntry(v: .null, t: 5)]
result = sync(&state, settings(), library, at: 100)
check(result.changes.isEmpty && !result.needsSync)
check(state.capture(settings(), defaults: defaults, now: 200) == library)
check(state.capture(settings(["tab": .number(2)]), defaults: defaults, now: 300)["tab"] == SyncEntry(v: .number(2), t: 300))

// A setting this app gets in an update takes the account's value.
state = SyncState()
let old: SyncEntries = ["theme": SyncEntry(v: .text("dark"), t: 50)]
_ = state.finish([:], defaults: [:], merged: old, now: 100) { _, _ in true }
check(state.capture(settings(), defaults: defaults, now: 200) == old)
check(sync(&state, settings(), old, at: 200).changes == ["theme": .text("dark")])

// A change made during a sync stays, and syncs again.
state = SyncState()
_ = state.capture(settings(), defaults: defaults, now: 100)
result = sync(&state, settings(["theme": .text("dark")]), ["theme": SyncEntry(v: .text("light"), t: 90)], at: 110)
check(result.changes.isEmpty && result.needsSync && state.entries?["theme"] == SyncEntry(v: .text("dark"), t: 110))

// AutoMix and Crossfade are never both on: the newer one stays, or AutoMix, and the other one syncs as off.
for (crossfadeTime, off) in [(60, SyncState.autoMix), (50, SyncState.crossfade)] {
    state = SyncState()
    let both = [SyncState.autoMix: SyncEntry(v: .bool(true), t: 50), SyncState.crossfade: SyncEntry(v: .bool(true), t: crossfadeTime)]
    let on = off == SyncState.autoMix ? SyncState.crossfade : SyncState.autoMix
    result = sync(&state, settings(), both, at: 100)
    check(result.changes == [on: .bool(true)] && result.needsSync)
    check(state.entries?[off] == SyncEntry(v: .bool(false), t: 100))
    check(state.capture(settings([on: .bool(true)]), defaults: defaults, now: 200) == state.entries)
}

// A time that can't go up doesn't crash, and the state survives a restart.
check(SyncState.capture(["a": .number(1)], into: ["a": SyncEntry(v: .null, t: .max)], now: 1)["a"]?.t == .max)
check(try JSONDecoder().decode(SyncState.self, from: JSONEncoder().encode(state)) == state)
print("PASS: joining, defaults, values not offered, new settings, changes during a sync, AutoMix or Crossfade")

let code = "7KQ2-M9XD-4FHT-0WCB"
let blobKey = "woofmusic.settings"
let data = Data(#"{"theme":"dark"}"#.utf8)
let box = try SyncBox.seal(data, code: code, blobKey: blobKey, nonce: AES.GCM.Nonce(data: Data(count: 12)))
check(box == "AAAAAAAAAAAAAAAAlwHs12B3qehWOvQ8qDL3pusxI43HkDDGcdzHdnHWHcM=")
check(try SyncBox.open(box, code: code, blobKey: blobKey) == data)
check((try? SyncBox.open(box, code: "0000-0000-0000-0000", blobKey: blobKey)) == nil)
check((try? SyncBox.open(box, code: code, blobKey: "woofmusic.badges")) == nil)
check(try SyncBox.seal(data, code: code, blobKey: blobKey) != SyncBox.seal(data, code: code, blobKey: blobKey))
check(SyncBox.name(of: code) == SyncBox.name(of: code) && SyncBox.name(of: code) != SyncBox.name(of: "0000-0000-0000-0000"))
print("PASS: Woof Cloud's test vector, wrong codes and wrong keys")

check(SyncCode.normalized("w00f dem0-c0de 2026") == "W00F-DEM0-C0DE-2026")
check(SyncCode.normalized("WOOF-DEMO-CODE-2O26") == "W00F-DEM0-C0DE-2026")
check(SyncCode.normalized("iLiL 1111 1111 1111") == "1111-1111-1111-1111")
check(SyncCode.normalized("W00F-DEM0-C0DE") == nil)
check(SyncCode.normalized("W00F-DEM0-C0DE-2026-7") == nil)
check(SyncCode.normalized(String(repeating: "é", count: 16)) == nil)
check(SyncCode.spoken("A1-B2") == "Sync code, A 1 B 2")
print("PASS: typed sync codes")
'''
with tempfile.TemporaryDirectory() as directory:
    path = Path(directory) / "main.swift"
    path.write_text((root / "Trop/Core/Sync/SyncState.swift").read_text() + checks)
    subprocess.run([swift, str(path), str(root / "scripts/settings_sync_cases.json")], cwd=directory, check=True)
