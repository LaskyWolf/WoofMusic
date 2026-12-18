"""Check docs/devices.md: the rules for moving the music by reading the app's code,
and the message, queue, saved session and bar rules by running it, which needs Swift.

Usage: python3 scripts/check_devices.py
"""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]


def read(pattern: str) -> str:
    """A file, or every file matching a glob, as one text."""
    return "\n".join(p.read_text() for p in sorted(root.glob(pattern)))


def function(file: str, start: str) -> str:
    """The code of the method that starts like this, without its comments."""
    code = re.search(rf"^    (?:private )?func {re.escape(start)}.*?^    }}$", read(file), re.M | re.S)
    assert code, f"{file} has no {start}"
    return re.sub(r"//.*", "", code[0])


def in_order(code: str, *parts: str) -> bool:
    return re.search(".*".join(map(re.escape, parts)), code, re.S) is not None


devices = "Trop/Core/Sync/Devices.swift"
now_playing = "Trop/Core/Player/NowPlaying*.swift"
player = "Trop/Core/Player/PlayerController*.swift"
times = dict(re.findall(r"let (\w+(?:Time|Interval)) = Duration\.seconds\((\d+)\)", (root / devices).read_text()))
rules = {"answerTime": 15, "movingTime": 30, "arrivalTime": 25, "movedInterval": 3, "movedTime": 60, "sentTime": 90,
         "checkTime": 5, "stayTime": 25}
assert {name: int(times[name]) for name in rules} == rules, "a time in docs/devices.md changed"
assert in_order(
    function(devices, "finishArrival("), "Self.arrivalTime", "setPaused(true)", "endArrival(", "return",
    "isConnected", "isAudible", "moves.append("
), "a song that is too late must be paused, and one that doesn't really play must not be confirmed"
assert "fail(.start" in function(devices, "endArrival("), "the other device must know that the move failed"
assert in_order(
    function(devices, "play(_ message:"), "isAnswer || message.re == nil", "send(.got", "Task {", "finishArrival()"
), "a late answer must not play, and the limit must not depend on the connection"
assert in_order(
    function(devices, "queueStarted("), "sentMessage(", "songIds = []", "songIds.contains(", "setPaused(true)", "send(.paused"
), "only the first `playing` may pause, and each one needs an answer"
leave = function(devices, "leave(")
assert not re.search(r"\b(arrival|sent|moves) = ", leave), "moves must go on after leaving"
assert in_order(function(devices, "leaveSoon("), "record(isLeaving: true)", "Self.stayTime", "leave()"), "the session comes first"
assert in_order(
    function(devices, "leaveSoon("), "beginBackgroundTask", "leave()", "endBackgroundTime()", "leaving = Task"
), "the background time must end when iOS says so"
assert "sentMessage(id, to: device)" in function(devices, "showFailure("), "an unknown `failed` must be ignored"
session = (root / "Trop/Core/Sync/SessionSync.swift").read_text()
assert "interval = Duration.seconds(5 * 60)" in session, "a playing session must be saved at most every 5 minutes"
assert "newAt(after: [last, unsaved]" in session, "two sessions must not get the same `at`"
assert "Devices.shared.isArriving" in (root / "Trop/Core/Player/Crossfade.swift").read_text(), "no crossfade during a move"
assert in_order(
    function(now_playing, "stopped("), "Devices.shared.arrivalFailed", "return", "playAfterEnd("
) and in_order(
    function(now_playing, "playAfterEnd("), "SleepTimer", "isRepeatOn", "playNext("
), "a moved song that ends must not start another one"
for name in ("setPaused(_ paused:", "stop()"):
    assert "wasPlayingBeforeInterruption = false" in function(player, name), "a paused song must stay paused after a call"
assert in_order(
    re.search(r"func handleFileLoaded\(.*?\n    }\n", read(player), re.S)[0],
    "Task { @MainActor", "entry >= self.lastEntry", "return", "self.pendingVideoId", "self.unpauseIfWanted()", "isLoadingTrack = false"
) and "desiredPlaying" in function(player, "unpauseIfWanted("), "a late event must not count as the next song's, and a pause must not be undone"
assert in_order(
    re.search(r"    @MainActor\n.*?func resolveAndPlay\(.*?\n    }\n", (root / "Trop/Core/Player/PlaybackManager.swift").read_text(), re.S)[0],
    "pausedWhileLoading = startsPaused", "await"
), "a pause must not be lost when a song starts loading"
assert in_order(
    function(now_playing, "skipFailedSong("), "Devices.shared.arrivalFailed", "return", "queueIndex = next"
), "a moved song that fails must not start another one"
assert in_order(
    function(now_playing, "playCurrentSong("), "skipFailedSong(", "afterResolve?()"
), "`afterResolve` would end the move before `skipFailedSong` sees it"
assert in_order(
    function(now_playing, "recoverFromPlaybackFailure("), "pendingVideoId != videoId", "resumeOnLoad(", "startsPaused:"
), "a retry must keep the position of a song that never loaded, and stay paused"
print("PASS: moving the music (from reading the code)")

swift = shutil.which("swift")
if not swift:
    print("BLOCKED: the rules need a Swift toolchain")
    raise SystemExit(2)

stubs = r'''
struct YTArtist: Codable, Hashable {
    var name: String
    var id: String?
}
enum LocalSong {
    static func isLocal(_ id: String) -> Bool { id.hasPrefix("local-") }
}
'''
checks = r'''
func check(_ isRight: Bool, _ name: String = "", line: Int = #line) {
    guard !isRight else { return }
    print("FAIL: line \(line) of the checks \(name)")
    exit(1)
}
func read(_ text: String) -> DeviceMessage? { try? JSONDecoder().decode(DeviceMessage.self, from: Data(text.utf8)) }
func written(_ message: DeviceMessage) throws -> [String: Any] {
    try JSONSerialization.jsonObject(with: JSONEncoder().encode(message)) as? [String: Any] ?? [:]
}

// Messages as the desktop app sends them.
let device = #"{"id":"a","name":"Woof PC","kind":"computer","new":1}"#
let song = #"{"id":"s","title":"S","artists":[{"name":"Pup","id":null}],"album":null,"albumId":null,"duration":60,"type":null}"#
let header = #""from":"a","id":"m","at":5,"future":[1]"#
let state = read(#"{"type":"state",\#(header),"device":\#(device),"song":\#(song),"playing":true,"position":3,"duration":60.5}"#)
check(state?.device?.name == "Woof PC" && state?.position == 3 && state?.duration == 60.5)
check(state?.song.flatMap { $0 }?.artists == [YTArtist(name: "Pup", id: nil)])
let empty = read(#"{"type":"state",\#(header),"device":\#(device),"song":null}"#)
check(empty != nil && empty?.song.flatMap { $0 } == nil)
check(read(#"{"type":"command",\#(header),"to":"b","action":"seek","position":12}"#)?.action == .seek)
let queued = read(#"{"type":"queue",\#(header),"to":"b","re":"t","songs":[\#(song)],"index":0,"position":4,"shuffle":true,"repeat":false}"#)
check(queued?.re == "t" && queued?.contents?.song?.id == "s" && queued?.contents?.position == 4)
check(queued?.contents?.shuffle == true && queued?.contents?.repeat == false)
check(read(#"{"type":"queue",\#(header),"to":"b","songs":[\#(song)],"index":1}"#)?.contents?.song == nil)
check(read(#"{"type":"queue",\#(header),"to":"b","songs":[\#(song)],"index":-1}"#)?.contents?.song == nil)
for type in ["got", "playing", "paused"] {
    check(read(#"{"type":"\#(type)",\#(header),"to":"b","queue":"q"}"#)?.queue == "q", type)
}
let failed = read(#"{"type":"failed",\#(header),"to":"b","re":"q","reason":"start"}"#)
check(failed?.re == "q" && failed?.reason == .start)
check(read(#"{"type":"dance",\#(header)}"#) == nil)
check(read(#"{"type":"failed",\#(header),"to":"b","re":"q","reason":"dance"}"#) == nil)
check(read(#"{"type":"bye","from":"a","at":5}"#) == nil)

var stopped = DeviceMessage(type: .state, from: "me")
stopped.song = .some(nil)
check(try written(stopped)["song"] is NSNull)
let bye = DeviceMessage(type: .bye, from: "me")
check(Set(try written(bye).keys) == ["type", "from", "id", "at"])
check(bye.id != stopped.id)
var answer = DeviceMessage(type: .queue, from: "me", to: "a")
answer.re = "t"
answer.contents = queued?.contents
check(Set(try written(answer).keys)
    == ["type", "from", "id", "at", "to", "re", "songs", "index", "position", "shuffle", "repeat"])
print("PASS: messages")

func songs(_ count: Int, title: String = "") -> [DeviceSong] {
    (0..<count).map { DeviceSong(id: "\($0)", title: title) }
}
let long = DeviceMessage.songsToSend(songs(1000), current: 200)
check(long.songs.count == 300 && long.index == 50 && long.songs[long.index].id == "200")
var mixed = songs(5)
mixed[1] = DeviceSong(id: "local-1", title: "")
let shared = DeviceMessage.songsToSend(mixed, current: 3)
check(shared.songs.map(\.id) == ["0", "2", "3", "4"] && shared.index == 2)
// The second list is too big even without the songs after the current one, and the third with only that one.
for (title, isBeforeCut) in [(1000, false), (4000, true), (200_000, true)] {
    let big = DeviceMessage.songsToSend(songs(300, title: String(repeating: "/", count: title / 2)), current: 50)
    check(big.songs[big.index].id == "50", "\(title)")
    check((big.index < 50) == isBeforeCut, "\(title)")
    check(big.index == 50 || big.songs.count == big.index + 1, "\(title)")
    let size = try JSONEncoder().encode(big.songs).count
    check(size <= 150_000 || big.songs.count == 1, "\(title)")
    check(size > 150_000 - title - 100, "\(title)")
}
func firstIds(_ index: Int) -> Set<String> { DeviceQueue(songs: songs(3), index: index).firstIds }
check(firstIds(0) == ["0", "1"] && firstIds(2) == ["2"] && firstIds(3).isEmpty && firstIds(-1).isEmpty)
print("PASS: queues")

// A session as the desktop app saves it.
let hour = 60 * 60 * 1000
let now = 1_764_430_000_123
let savedQueue = #"{"songs":[\#(song)],"index":0,"position":42.5,"shuffle":false,"repeat":true}"#
func session(_ text: String) -> SavedSession? { SavedSession(Data(text.utf8)) }
guard let saved = session(#"{"format":1,"at":\#(now),"device":\#(device),"queue":\#(savedQueue),"new":{}}"#) else {
    print("FAIL: a saved session can't be read")
    exit(1)
}
let queue = saved.queue
check(saved.at == now && saved.device.id == "a")
check(queue.song?.id == "s" && queue.position == 42.5 && queue.repeat == true)
let encoded = try JSONEncoder().encode(saved)
check(SavedSession(encoded) == saved)
let keys = try JSONSerialization.jsonObject(with: encoded) as? [String: Any]
check(Set((keys ?? [:]).keys) == ["format", "at", "device", "queue"] && keys?["format"] as? Int == 1)
check(session(#"{"format":2,"at":\#(now),"device":\#(device),"queue":{}}"#) == nil)
check(session(#"{"at":1}"#) == nil && session("woof") == nil)

func newer(by time: Int) -> SavedSession { SavedSession(at: now + time, device: saved.device, queue: queue) }
let ahead = hour / 12
check(saved.replaces(nil, now: now) && newer(by: 1).replaces(saved, now: now))
check(!newer(by: 0).replaces(saved, now: now) && !newer(by: -1).replaces(saved, now: now))
// One more than 5 minutes ahead counts as older.
check(!saved.replaces(newer(by: ahead), now: now) && saved.replaces(newer(by: ahead + 1), now: now))

// With a clock that's behind, each new one still comes after what was read and what isn't saved yet.
check(SavedSession.newAt(after: [nil, nil], now: now) == now)
check(SavedSession.newAt(after: [newer(by: -1), nil], now: now) == now)
check(SavedSession.newAt(after: [saved, nil], now: now) == now + 1)
check(SavedSession.newAt(after: [newer(by: 10), newer(by: 11)], now: now) == now + 12)
check(SavedSession.newAt(after: [newer(by: ahead), nil], now: now) == now + ahead + 1)
check(SavedSession.newAt(after: [newer(by: ahead + 1), nil], now: now) == now)

func isOffered(_ session: SavedSession, to id: String = "me", after time: Int = 0, hiddenAt: Int = 0) -> Bool {
    session.isOffered(to: id, at: now + time, hiddenAt: hiddenAt)
}
check(isOffered(saved) && !isOffered(saved, to: "a"))
check(isOffered(saved, after: 24 * hour - 1) && !isOffered(saved, after: 24 * hour))
check(isOffered(saved, after: -ahead) && !isOffered(saved, after: -ahead - 1))
check(!isOffered(newer(by: Int.max - now)) && !isOffered(newer(by: Int.min)))
check(!isOffered(saved, hiddenAt: now) && isOffered(newer(by: 1), after: 1, hiddenAt: now))
check(!isOffered(SavedSession(at: now, device: saved.device, queue: DeviceQueue(songs: [], index: 0))))
print("PASS: the saved session")

let start = ContinuousClock.now
func at(_ seconds: Int) -> ContinuousClock.Instant { start.advanced(by: .seconds(seconds)) }
var devices = ["a", "b"].map { RemoteDevice(Device(id: $0, name: $0, kind: "phone"), at: start) }
func update(_ index: Int, playing: Bool, hasSong: Bool = true, at seconds: Int) {
    var state = DeviceMessage(type: .state, from: devices[index].id)
    state.song = .some(hasSong ? DeviceSong(id: "s", title: "S") : nil)
    state.playing = playing
    state.position = 10
    state.duration = 100
    devices[index].update(with: state, at: at(seconds))
}
func inBar(_ seconds: Int) -> String? { RemoteDevice.forBar(devices, at: at(seconds))?.id }
check(inBar(0) == nil)
update(0, playing: true, at: 0)
check(inBar(0) == "a" && devices[0].progress(at: at(20)) == 0.3 && devices[0].progress(at: at(900)) == 1)
// One that was paused all along isn't shown.
update(1, playing: false, at: 1)
check(inBar(1) == "a" && devices[1].progress(at: at(20)) == 0.1)
update(1, playing: true, at: 2)
check(inBar(2) == "b")
// Only starting to play counts, not each message.
update(0, playing: true, at: 3)
check(inBar(3) == "b")
// One that still plays comes before one that paused later than it started.
update(1, playing: false, at: 4)
check(inBar(4) == "a")
// Once none plays, it's the one that paused last, and its messages don't count either.
update(0, playing: false, at: 5)
check(inBar(5) == "a")
update(1, playing: false, at: 20)
check(inBar(20) == "a" && inBar(304) == "a" && inBar(305) == nil)
update(0, playing: false, hasSong: false, at: 21)
check(inBar(22) == "b")
check(!devices[0].isGone(at: at(49)) && devices[0].isGone(at: at(50)))
print("PASS: what the bar shows")
'''
with tempfile.TemporaryDirectory() as directory:
    path = Path(directory) / "main.swift"
    path.write_text((root / "Trop/Core/Sync/DeviceMessage.swift").read_text() + stubs + checks)
    subprocess.run([swift, str(path)], cwd=directory, check=True)
