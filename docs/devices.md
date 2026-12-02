# Devices

WoofMusic on iPhone and WoofMusic Desktop show what each other plays, control it, and move it from one to the other. Both apps must follow this page. They talk through Woof Cloud's relay, which can't read what they say.

## The connection

- A WebSocket to `/api/sync/live/woofmusic` on Woof Cloud (`https` becomes `wss`), with the sync code in the `Authorization: Bearer` header. Redirects are turned off.
- Woof Cloud sends every text frame to the account's other sockets on the same channel. It keeps nothing. It closes a socket with a frame over 256 KB (code 1009), and answers 429 when the account already has 10 sockets on the channel.
- It answers `ping` with `pong` without passing it on. An app sends one every 30 s and connects again if nothing came for 75 s.
- Each connection sends the device's id in the `Woof-Device` header. Woof Cloud closes the older socket of the same device and channel with code 4000. An app that gets a 4000 on the connection it still uses shares its id with another device, for example after a backup was restored. It makes a new id, waits 2 s and connects again.
- A 401 stops all syncing. A 404 means the server is older than this feature: the app tries again after 1 hour. After any other failure it tries again after 2 s, then twice as long each time, up to 60 s. A connection that lasted 60 s starts again from 2 s.
- When the network comes back or changes, the app comes to the front or the computer wakes up, the app tries again at once, even after a 404, and the waits start over. If a connection is open, the app sends a `ping` instead. Without any answer for 5 s, it closes the connection and opens a new one.
- An iPhone in the background stays connected while it plays. When the music stops, or the app goes to the background without playing, it saves its session (below). It stays connected for as long as iOS gives it time, up to 25 s, and still answers `command` and `take`. Then it sends `bye`. After that, iOS stops the app, and only the saved session can move its music.

Each frame is `{"v": 1, "box": "…"}`, encrypted like `woofmusic.settings`, with `woofmusic.live` as the authenticated data. An app ignores a frame it can't decrypt or doesn't understand.

## Messages

Every message has `type`, `from` (the sender's device id), `id` (a random text) and `at` (the sender's clock, in milliseconds since 1970). An app ignores a message whose `id` it has seen on this connection. A message with a `to` is only for that device. `command`, `take`, `queue`, `got`, `playing`, `paused` and `failed` need a `to`: without one they're ignored. Unknown fields and types are ignored.

`device` is `{"id": "…", "name": "…", "kind": "phone" | "computer"}`. The id is random, made once and saved on the device. The name is at most 40 characters.

| `type` | Other fields | Meaning |
| --- | --- | --- |
| `hello` | `device` | Sent after connecting. Every other device answers with its `state`. One from a known device updates its name, but keeps its song until its next `state`. |
| `state` | `device`, `song` or null, `playing`, `position`, `duration` | What the device plays. Sent when the song changes, it plays, pauses or seeks, and every 20 s. |
| `bye` | | The device is closing. |
| `command` | `to`, `action`, `position` | `action` is `play`, `pause`, `next`, `previous` or `seek`. Only `seek` has a `position`. |
| `take` | `to` | "Give me what you play." The answer is a `queue` to the sender, or `failed`. |
| `queue` | `to`, `re`, `songs`, `index`, `position`, `shuffle`, `repeat` | What to play here, from `songs[index]` at `position`. `shuffle` and `repeat` are true or false. `re` is the id of the `take` it answers. Without `re`, someone sent it from the other device. |
| `got` | `to`, `queue` | The device accepts the queue with this id, and its song is loading. Sent at once. |
| `playing` | `to`, `queue` | The queue with this id started: the device that sent it pauses. |
| `paused` | `to`, `queue` | The answer to each `playing`, whether or not it paused anything. |
| `failed` | `to`, `re`, `reason` | `re` is the id of the `take`, `queue` or `command` it answers. `local`: the song is a file on that device. `empty`: nothing is playing. `busy`: it's a Listen Together guest, which the room controls. `start`: the song of the queue couldn't start, or took over 25 s. |

- Positions and durations are in seconds.
- A `song` is `{"id", "title", "artists": [{"name", "id"}], "album", "albumId", "thumbnail", "duration", "explicit", "type"}`. Only `id` and `title` are always there. `type` is YouTube's `musicVideoType`.
- `position` is where it was when the message was sent. A device shows it moving on from when the message arrived, because clocks differ.
- A device not heard from for 50 s is gone.

## Moving the music

- **Play Here** sends `take`. The other device answers with its `queue`. When its song starts here, this device sends `playing`, and only then does the other one pause. So the music goes on there if it can't start here.
- **Play on another device** sends it a `queue`, with the same `playing` at the end.
- A device plays any `queue` without `re` sent to it: only devices with the code can send one. One with `re` plays only if this device still waits for an answer to that `take`, so a late answer can't start music.
- A device that hears nothing 15 s after its own `take` or `queue` says that the other one didn't answer. `got` ends that wait. The sender then shows that the music is moving, until `playing` or `failed` comes or 30 s have passed since it sent the queue.
- A song starts when it really plays: it isn't loading, buffering or paused. The device that gets a `queue` has 25 s from then to send the first `playing`. While it isn't connected it waits, and sends `playing` if it's connected again in time.
- If the song fails, ends before the first `playing` or takes over 25 s, the device never sends `playing`. It sends `failed` with `start`, pauses the song or keeps it from starting, and goes on to no other song. Nothing may start it again but a person: no retry, load, crossfade or end of a phone call. Both devices say that the music didn't move.
- After the first `playing`, the music has moved, and the song goes on even if no `paused` comes. The device sends `playing` again every 3 s, and at once after it connects again, until `paused` comes or 60 s have passed since the first one. Each is a new message with a new `id`. It doesn't stop if someone pauses or picks another song here.
- The sender remembers every `queue` it sent for 90 s. The first `playing` for one pauses it if it plays that song or the one right after it in the `queue`, which may have started by itself. Any other song goes on. During a phone call, it also keeps the music from going on after it. Each later `playing` only gets `paused` again: someone may have pressed play since.
- A `failed` is ignored if its `re` isn't the id of a message that this device sent to that device in the last 90 s.
- `songs` has at most 300: the current one, up to 50 before it, and as many after it as fit. Songs added from files are left out. `index` counts from the first one sent. The order is the one it plays in, so a shuffled queue stays as it is, and `shuffle` is only for showing.
- A frame over 256 KB closes the connection. When the `songs` of a `queue` are over 150,000 bytes as JSON, songs are dropped from the end, then from the front, never the current one, until they fit. `index` goes down by one for each song dropped from the front.
- A song that has ended moves from its start.
- A Listen Together guest answers `take`, `queue` and every `command` but `pause` with `failed` and `busy`. Its music can only be paused.
- Incognito doesn't leave the device: while it's on, the device sends a `state` without a song, and answers `take` with `failed` and `empty`.

## The saved session

The last music played goes on elsewhere even when its device isn't connected. It's one blob, `woofmusic.session`, saved through the API of `settings-sync.md`. It's encrypted like `woofmusic.settings`, with its own key as the authenticated data:

```json
{
  "format": 1,
  "at": 1764430000123,
  "device": {"id": "…", "name": "Woof Phone", "kind": "phone"},
  "queue": {"songs": [], "index": 0, "position": 42.5, "shuffle": false, "repeat": false}
}
```

- `queue` is the one of a `queue` message, with the same limits. `at` is when the device was last in that state, in milliseconds since 1970. It's set when the state changes, not when it's saved. Saving a state that hasn't changed isn't a new one: a song that's still paused keeps its `at`.
- A new state's `at` is now, or 1 ms after the latest session this device read or recorded if that's higher. One more than 5 minutes ahead of this device's clock doesn't count.
- A device saves it when its music pauses or ends, when the song changes, and when it goes to the background or closes. While music plays, it saves at most once every 5 minutes. It saves only a song that has played on it since the app started, so a restored queue doesn't count.
- Nothing is saved in Incognito, for a song from a file, or as a Listen Together guest.
- A saved `at` more than 5 minutes ahead of this device's clock counts as older, so it can be replaced.
- On a 409, the higher `at` stays. A device whose `at` isn't higher drops its own. Otherwise it tries again with the current version, at most 3 times. If a save fails without an answer, it tries again when it's back online.
- A `format` above 1, or a blob that can't be opened, is left as it is and never replaced.
- A device reads it when it opens or comes to the front, when it connects, and when another device says `bye` or is gone.
- The bar offers it when it's from another device that isn't connected, the bar shows no connected device, nothing plays here, and `at` is less than 24 hours ago and at most 5 minutes ahead. Just after the app opens or connects, it waits a moment for the other devices' answers.
- **Play Here** then plays the saved queue from its position, without a `take`. Once the song plays, this device saves its own session, which takes the offer away on the others.
- If two devices take the same session while offline, both play.

## What people see

- When another device plays, a bar shows the song and the device's name, with previous, play or pause, next, and **Play Here**.
- The bar stays for 5 minutes after that device pauses, so it can be resumed from here. It goes away at once when the device sends `bye`, sends a `state` without a song, or is gone.
- When several devices play, the bar shows the one that started last. If none plays, it shows the one that paused last. A repeated `state` that says it's playing doesn't count as a new start.
- The saved session shows its song, "Last played on <device>", **Play Here** and a close button, with no other controls. Closing it hides that session until its `at` changes.
- If a move fails while the app isn't open, it says so when it opens.
- The player has a Devices button. It lists this device and the others with what they play. Choosing one moves the music there.
- It needs a sync code. Without one, Devices says so and opens Settings Sync. While not connected, it says that it's trying.
