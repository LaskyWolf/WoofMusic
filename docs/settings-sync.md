# Settings sync

WoofMusic on iPhone and WoofMusic Desktop share one Woof Cloud blob, `woofmusic.settings`. Both apps must follow this page. `scripts/settings_sync_cases.json` holds the cases both have to pass.

## What is stored

The encrypted JSON is:

```json
{"format": 1, "values": {"settings.audioQuality": {"v": "high", "t": 1764430000000}}}
```

- The keys are the iPhone app's `UserDefaults` keys. The desktop app uses the same names.
- `v` is the value. `t` is when it changed, in milliseconds since 1970, as a JSON integer (`5`, never `5.0`).
- An app keeps every key it doesn't know, with its `v` and `t`.
- Whole numbers stay between −2^53 and 2^53, because the iPhone reads every number as a decimal.
- An app that reads a `format` above 1 stops and asks for an update. It saves nothing.
- If the data can't be decrypted, the app shows an error and saves nothing.

Encryption and the API are described in Woof Cloud's README. The test vector there must pass: code `7KQ2-M9XD-4FHT-0WCB`, key `woofmusic.settings`, text `{"theme":"dark"}`, nonce of 12 zero bytes, box `AAAAAAAAAAAAAAAAlwHs12B3qehWOvQ8qDL3pusxI43HkDDGcdzHdnHWHcM=`.

## Synced keys

`settings.` followed by: `lyricsOffsetSeconds`, `showIntervalIndicator`, `romanizeCurrentTrack`, `translateLyrics`, `translateLanguage`, `audioQuality`, `audioNormalization`, `persistentPlayPause`, `gaplessPlayback`, `autoplaySimilar`, `infiniteRadio`, `fadeOnSwitch`, `crossfadeEnabled`, `crossfadeSeconds`, `autoMixEnabled`, `transitionEffects`, `persistQueue`, `artworkSwipeNavigation`, `skipNonMusic`, `hideVideos`, `hideExplicit`, `addSongsToTop`, `showQuickPicks`, `quickPicksSize`, `contentCountry`, `disabledLyricsProviders`, `downloadQuality`, `wifiOnlyDownloads`, `autoDownloadOnLike`, `autoDownloadNewEpisodes`, `trackSearchHistory`, `trackPlayHistory`, `timeBender`. Also `lyricsProviderOrder`.

`disabledLyricsProviders` and `lyricsProviderOrder` sync as lists of provider ids: `musixmatch`, `lrclib`, `netease`, `kugou`, `genius`. A list with an unknown or repeated id isn't applied. The iPhone also needs all five ids in `lyricsProviderOrder`. Its sixth provider, `youtubemusic`, is never sent. It saves that order as JSON data in `UserDefaults`.

Never synced: everything on the Appearance page (`themeMode`, `accentName`, `matchArtwork`, `coverPages`, `animatedCovers`, `playerBackgroundStyle`, `playerStyle`, `defaultTab`, `libraryLayout`, `lyricsAlignment`, `leftHandedTabBar`), Library's order (`librarySort`), sign-ins and tokens, Incognito, search history, the equalizer (it depends on the headphones or speakers), the Listen Together server and name, the last radio options, and the library sync switches.

Plays sync apart from the settings: see `play-sync.md`. Older versions synced the Appearance page, so its keys can still be in `values`. They stay there like keys an app doesn't know.

`quickPicksSize` is how many songs a page shows: `3x2` is 6 and `3x3` is 9. Each app lays them out its own way.

`timeBender` has no switch: it's the Time Bender badge. It turns true when a podcast has a speed other than 1×, on any device. It never turns false again, so `false` is never uploaded, and an app doesn't apply it.

`autoMixEnabled` and `crossfadeEnabled` are never both on. If both arrive on, the one with the higher `t` stays on; AutoMix stays on when they are equal. Turning the other one off is a new change, with its own `t`, and it syncs.

A value of the wrong type, or one the app doesn't offer, isn't applied. It stays in `values` as it is. The apps differ here:

| Key | iPhone | Desktop |
| --- | --- | --- |
| `translateLyrics`, `translateLanguage`, `artworkSwipeNavigation`, `wifiOnlyDownloads` | Offered | Not offered |

On the iPhone, the settings belong to the device. On the desktop, they belong to the Google account in use, and each account needs the code once.

## How changes are merged

Each device saves two things, and uploads only the first:

- `entries`: its own copy of `values`. It is missing until the first `capture`.
- `seen`: the value each of its settings had at the last `capture`.

`seen` tells a change made on this device from a value this app couldn't apply. Without it, the app would replace every value it doesn't offer with its own.

Before `capture`, the app picks `local`, the settings changed on this device. For each synced key it has a setting for, it compares the setting with its value in `seen`, or with its default value if the key isn't in `entries`. `local` gets the settings that differ.

A key in `entries` but not in `seen` was saved before this app had the setting. It's left out of `local` and `seen`, and step 6 below applies the account's value. Every other setting's value goes into `seen`.

`capture(local, entries, now)` then records those changes:

- `entries` is missing: each key in `local` gets `t` 0.
- The key isn't in `entries`: it gets `t` = `now`.
- The value differs from the one in `entries`: it gets `t` = max(`now`, old `t` + 1).
- Otherwise the entry stays the same.

Numbers are compared by value (6 equals 6.0). `true` never equals 1.

`merge(entries, remote)` keeps, for each key, the entry with the higher `t`. If they are equal, `remote` wins. This is why a device joining an account takes that account's settings.

Apps run `capture` soon after a setting changes, so `t` is the time of the change even when the device is offline.

## One sync

1. Run `capture` and save `entries`.
2. `GET /api/sync/blobs/woofmusic.settings`. A 404 means no data: `remote` is empty and `baseVersion` is 0.
3. `merged = merge(entries, remote)`.
4. If `merged` differs from `remote`, encrypt it with a new random nonce and `PUT` it. On a 409, decrypt `current` and go back to step 3 with it, at most 3 times: that's 4 `PUT`s in all. `current` is null if the data was deleted: `remote` is then empty and `baseVersion` is 0.
5. Run `capture` again, then `result = merge(entries, merged)`. A setting changed during the sync keeps its newer value.
6. Apply each value in `result` that differs from `entries` or whose key isn't in `seen`. Put every setting's value in `seen`. If AutoMix and Crossfade are both on, turn one off after that, so it counts as a change. Run `capture` once more on `result`: what it returns is the new `entries`.
7. Save the settings first, then `entries` and `seen`. In the other order, a crash in between would turn the old settings into new changes. If `entries` differs from `merged`, sync again.

`entries` and `seen` belong to one sync code. Using another code deletes them. Without them, or if they can't be read, the device joins the account again. A 401 means that Woof Cloud no longer has the account: the app says so, keeps the code and the settings, and stops syncing. It may check the code once more when it opens, or when the person asks it to sync.

The code goes only in the `Authorization` header, with redirects turned off. It is stored in the Keychain or the system's secret store, and never in a log, an address or a settings file.
