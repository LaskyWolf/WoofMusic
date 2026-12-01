# Play sync

WoofMusic on iPhone and WoofMusic Desktop share each account's plays through Woof Cloud, so History, Recap and the badges are the same on every device with the same sync code. Both apps must follow this page. `scripts/play_sync_cases.json` holds the cases both have to pass.

## The account

Each Google account's plays are kept apart. Its id is the first of these that the app has:

1. `DATASYNC_ID`, saved at sign-in: split it at `||` and take the last part that isn't empty.
2. The account's email, without spaces around it.

Without either, or when signed out, plays don't sync.

Blob keys aren't encrypted, so they hold a name instead of the id: the first 16 bytes, as lowercase hex, of HMAC-SHA256 over the lowercase id. The HMAC's key is 32 bytes of HKDF-SHA256 with the sync code (16 characters, no dashes) as input, the salt `woof-cloud-sync` and the info `woofmusic accounts v1`.

Test: code `7KQ2-M9XD-4FHT-0WCB`, id `Pup@Example.com`, name `a6fb37e844ffc6139b328d026d59fc33`.

## What is stored

One blob for each week with plays: `woofmusic.plays.<name>.<week>`. `week` is the play's time in milliseconds since 1970, divided by 604800000 and rounded down. It is encrypted like `woofmusic.settings`, with its own blob key as the authenticated data. The JSON inside is:

```json
{
  "format": 1,
  "plays": {"1764430000123 dQw4w9WgXcQ": 212000, "1764430300456 kJQP7kiw5Fk": -1},
  "songs": {
    "dQw4w9WgXcQ": {
      "title": "Never Gonna Give You Up", "artist": "Rick Astley", "album": "Whenever You Need Somebody",
      "duration": 213, "thumbnail": "https://…", "episode": false, "video": false, "uploaded": false
    }
  }
}
```

- A play's key is its time, in milliseconds since 1970, a space and the song's id. That is also what makes a play unique in the `event` table.
- Its value is how long it played, in whole milliseconds. −1 means it was deleted.
- `songs` has each song with a play that wasn't deleted. Only `title` is always there. `artist` is `song.artist_name` and `duration` is in seconds. A missing text is null, a missing number is 0 and a missing `episode`, `video` or `uploaded` is false.
- Songs added from files sync too, so their plays count. Only the device with the file can play them.
- An app keeps the keys it doesn't know, at every level.
- An app that reads a `format` above 1 stops and asks for an update. It saves nothing.
- If a blob can't be decrypted or read, the app shows an error and never replaces it.

Plays recorded in Incognito or with Track Play History off don't exist, so they don't sync. A played song's like, downloads and place in the library don't sync here.

## Deleted plays

The table `deleted_play (song_id TEXT, timestamp TEXT, PRIMARY KEY (song_id, timestamp))` holds the plays deleted on this device. Deleting a play adds it there in the same transaction. A missing row isn't a deleted play: a database that was lost or replaced gets its plays back.

## Merging

`merge(local, remote)`, for each key in `plays`: −1 if either side has −1, else the higher number. For each id in `songs`: the remote one if it's there, else the local one, then only the songs that still have a play above −1. Everything else comes from `remote`.

## One sync

1. `GET /api/sync/blobs`. Keep the keys of this account's weeks.
2. Read this device's weeks: its plays, its deleted plays (−1) and their songs.
3. For each week on either side, skip it if its version and this device's content are the ones after the last sync. Otherwise, newest week first:
   1. `GET` the blob, unless the list doesn't have it. Without one, `remote` is empty and `baseVersion` is 0.
   2. `merged = merge(local, remote)`. If it differs from `remote`, `PUT` it. On a 409, go back to merging with `current`, at most 3 times. `current` is null if the blob was deleted.
   3. In one transaction, change this device to match `merged`:
      - A play of −1: delete it from `event` and add it to `deleted_play`.
      - A play this device doesn't have, unless it's in `deleted_play`: add the song's row if it's missing (not liked, not in the library, no play time), then the `event`. Only if the `event` was added, add its time to the song's `total_play_time` and 1 to its `play_count` for the play's local month.
      - A play with a higher number than here: raise `event.play_time`, and add the difference to `total_play_time`. Read the number again in this transaction, because the song may still be playing.
   4. Remember the blob's version and this device's content, as a hash, for step 3. Read the content again for the hash: if it isn't what was merged, the week syncs next time too.

What is remembered belongs to one sync code and one account. Without it, every week is merged again, which changes nothing.

A play is first saved with the time so far, and grows while the song plays. Apps sync when they open, when a song ends, when History, Recap or the badges open, and every 15 minutes, but not more than once a minute. A sync that changed something here refreshes what shows plays.

A 401 stops all syncing, as `settings-sync.md` says.

`timeBender` in the synced settings is the one badge that isn't worked out from plays: it's true once a show's speed was changed on any device, and it never turns false again.
