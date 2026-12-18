# Rebuild plan

WoofMusic iOS is audited and trimmed feature by feature into the shared `Core/` + `UI/` layout of `WoofMusicDesktop/docs/STRUCTURE.md`, with WoofPlay as the style target. Users update from 2.x to the rebuilt app without losing data or settings.

Status: approved. Feature scope is decided (all kept except CarPlay). Work happens on `rebuild/main`.

Numbers below were measured on `release/2.0` at `a2e8491` (now in `main` as `7cf15c0`) (`git blame` against `upstream/main` for the Trop share). Targets are estimates.

## 1. Approach

The rebuild happens inside the existing Xcode target, one feature at a time. Each slice audits one feature against its Rust module and WoofPlay's naming, trims it, and must build and pass CI before the next slice starts.

Why not an empty new project: there is no Swift compiler on the Linux machine, so an empty project could not be run or tested until every feature exists. Replacing one feature at a time keeps a working app after each slice, and each slice is verified on its own.

What a slice does:

- The Rust `trop` crate was ported from this Swift code, so most Core files already match it by name and behaviour. Code that matches and works stays.
- Delete dead and duplicated code, split files over ~700 lines by topic, rename files that break section 2.1, and add tests where a behaviour has none.
- Rewrite a part only when it is wrong, hard to read, or far from the Rust or WoofPlay shape. The PR says why.
- Data formats stay byte-compatible (section 4). The database migrations file is carried over unchanged.

## 2. Today vs target

| | Today | WoofPlay | Target |
|---|---|---|---|
| Swift lines (app target) | 45.7k | 27k | ~33k |
| Swift files (app target) | 284 | 86 | ~110 |
| Lines per file | ~160 | ~300 | ~300 |
| Trop (upstream) share | 29% | — | — |

Every feature stays except CarPlay. The size comes from trimming, not from dropping features. The goal is the same structure as WoofPlay and WoofMusic Desktop (section 2.1); the line count is secondary.

### 2.1 Same structure in every Woof app

- Feature folders: the ones in `STRUCTURE.md`, `Trop/Core/<Feature>/` for logic and `Trop/UI/<Feature>/` for screens. No other top-level folders.
- Core file names mirror the desktop's Rust files: `Core/Player/MixPlanner.swift` ↔ `crates/trop/src/player/mix_planner.rs`. Where the Rust crate has one file for a topic, Swift has one file too. A Swift-only topic gets a name a Rust port would reuse.
- UI file names follow WoofPlay: one screen per file, named after the screen (`HomeView.swift`, `SearchScreen.swift` style), shared widgets in `UI/Design/`.
- A file over ~700 lines is split by topic, not by type (no `Models.swift` + `Helpers.swift` pairs).
- No layer folders inside a feature (`Models/`, `ViewModels/`, `Services/`). Subfolders only where `STRUCTURE.md` names one (`Player/Lyrics`, `Integrations/<Service>`).
- Same patterns as WoofPlay: `@Observable` models, `async`/`await` for network calls, settings read through one store.

Before slice S2, check WoofPlay's and the desktop's moved trees (their moves are in progress) and copy any convention they settled on that this list doesn't cover.

Not counted above and carried over as they are: `Shared/` (1.6k, used by the widget target), `WoofWidgets/` (0.7k), `WoofShare/` (0.06k).

## 3. Feature inventory

Lines per feature after the folder map in `WoofMusicDesktop/docs/structure-plan/woofmusic-ios.csv`. "Trop %" is the share of lines still from the upstream fork.

| Feature | Core lines | UI lines | Files | Trop % | Verdict | Target lines | Notes |
|---|---:|---:|---:|---:|---|---:|---|
| Player (engine, queue, AutoMix, crossfade, speed, sleep, EQ, music videos, SponsorBlock) | 5,104 | 4,716 | 36 | 23% | trim | 6,000 | `PlayerController` 1,158 + `NowPlaying` 869 + `Crossfade` 838 hold most logic |
| Player/Lyrics | 6,380 (Core + UI) | | 26 | 43% | trim | 4,000 | romanizer keeps its own rules, same output as the desktop |
| Design | — | 4,946 | 25 | 22% | trim | 2,500 | `SongActionsMenu` alone is 1,007 |
| Home | 782 | 1,806 | 10 | 24% | trim | 1,900 | includes Crate Dig (781 today) |
| Detail (album, artist, playlist, podcast) | 913 | 2,582 | 12 | 31% | trim | 2,000 | `PlaylistDetailView` 1,011 |
| Library (library, sync bridge, playlist edits, history) | 1,661 | 1,476 | 20 | 29% | trim | 2,000 | |
| Downloads | 1,462 | 597 | 10 | 31% | trim | 1,400 | `DownloadManager` 1,091 |
| Search | 875 | 592 | 5 | 36% | keep | 1,000 | |
| Explore | 321 | 1,131 | 4 | 15% | trim | 700 | |
| Sync (Woof Cloud, settings sync, play sync, devices, welcome) | 2,904 | 654 | 14 | 0% | keep | 2,600 | format fixed by `docs/*.md` |
| Together (Listen Together) | 1,520 | 283 | 4 | 0% | keep | 1,200 | protocol shared with Metrolist |
| Recap | 788 | 1,117 | 5 | 0% | keep | 1,500 | badges sync, widget reads them |
| Account (auth, cookies, profiles, keychain) | 374 | 976 | 11 | 24% | keep | 900 | per-profile storage paths are a contract |
| Settings (store, screens, diagnostics, updater) | 607 | 1,414 | 14 | 54% | trim | 1,200 | |
| Activity (release bell) | 306 | 286 | 4 | 0% | keep | 450 | |
| Comments | 284 | 307 | 3 | 0% | keep | 400 | |
| Integrations/LastFM | 803 | 508 | 6 | 67% | keep | 700 | |
| Integrations/Discord | 1,024 | 418 | 10 | 57% | keep | 1,000 | official Discord Social SDK (`DiscordSocialBridge.mm`) |
| Integrations/ListenBrainz, Odesli, Shazam, SponsorBlock | 515 | 138 | 10 | 0% | keep | 500 | |
| Platform (widget data, intents, Now Playing info) | 278 | 235 | 4 | 6% | keep | 450 | |
| CarPlay | 177 | | 1 | 0% | **drop** | 0 | needs Apple's CarPlay entitlement; sideloaded ad-hoc builds can't have it |
| App (entry, router, tab shell, deep links) | — | 1,514 | 8 | 18% | trim | 900 | |
| Data (GRDB, entities) | 1,314 | — | 15 | 82% | trim entities, **keep migrations file** | 900 | section 4.1 |
| Network (InnerTube, models, parsers) | 1,553 | — | 10 | 55% | trim | 1,000 | |
| Utilities | 655 | — | 12 | 43% | trim | 400 | |

Other findings:

- The `Marquee` Swift package (SwiftUIKit/Marquee) is linked but never imported; the app has its own `MarqueeText.swift`. Remove the package in slice S2.
- Dependencies kept: GRDB, Nuke, MPVKit (`Libmpv`), SwiftyTube, ffmpeg-kit (built by `build_ipa.sh`), Discord Social SDK.

## 4. Compatibility contract

A user who updates must keep their library, downloads, history, sign-ins, settings and sync. These are fixed; a slice that changes any of them fails review.

### 4.1 Database (GRDB)

- File: `Application Support/trop.sqlite` for the first profile, `Application Support/Profiles/<uuid>/trop.sqlite` for the others (`ProfileStorage.databaseURL`).
- `DatabasePool` with migrations `v1` … `v12` registered in that order and under those names. GRDB records applied names in `grdb_migrations`; renaming or reordering one re-runs or skips it.
- `DatabaseMigrations.swift` moves to `Core/Data/` unchanged. New schema changes are new migrations `v13`, `v14`, … at the end.
- Tables: `song`, `artist`, `album`, `playlist`, `playlist_song_map`, `event`, `play_count`, `format`, `episode`, `podcast`, `podcast_episode_map`, `downloaded_track`, `speed_dial`, `album_song`, `deleted_play`. The Swift type for `event` is `PlayEvent`; the table name stays `event`.
- Entities may be rewritten, but column names and value encodings (dates as GRDB text, booleans as integers) must stay.
- Guard: `scripts/check_compat.py` hashes `DatabaseMigrations.swift` up to the end of `v12` and checks that `DatabaseService` registers `v1`…`v12` in order. `TropAppTests/DatabaseServiceTests` runs the migrations on an empty database.

### 4.2 UserDefaults

- `UserDefaults.standard` holds device-wide keys; each extra profile has a suite `profile.<uuid>` (`ProfileStorage.defaults`).
- Keys measured today: 55 `settings.*` keys in `SettingsStore`, 14 `discord*` keys, 7 `shareCard.*`, `lastfm*`/`scrobble*`, `listenBrainz.userName`, `profile.activeStorage`, `profile.storageOwners`, `profile.currentAccount`, `nowPlaying.queue`/`queueIndex`/`repeat`/`shuffle`/`playNextEnd`, `Search.history`/`historyNewestFirst`/`sort`, `episode.positions.v1`, `playback.podcastSpeeds`, `activity.*`, `devices.id`, `devices.hiddenSession`, `playSync.state`, `settingsSync.state`, `crateDig.best`, `sleepTimerLastMinutes`, `welcome.isDone`, `recap.dismissedMonth`, `artistKindCache.v2`, `playlistHeaderCache`, `lyricsProviderOrder` (JSON data).
- Rule: every key keeps its name and value type. A key of a dropped feature is left in place, not deleted, so a downgrade still works.
- Guard: `scripts/check_compat.py` checks that every name in `scripts/compat_names.txt` (UserDefaults keys, keychain services and accounts, blob keys, file names, app group) is still a string literal in the app. A removed name must be removed from the list on purpose.

### 4.3 Keychain

- `SecureStore` services: `com.trop.app` (Google session, profiles list, cookies; `KeychainStorage`), `com.trop.lastfm.token`, `com.trop.discord.token`, `com.trop.woofcloud.sync` (Woof Cloud code), `com.woofmusic.listenbrainz`, `com.woofmusic.odesli`.
- Account names are prefixed per profile: plain name for the first profile, `<uuid>.<name>` for others (`ProfileStorage.scoped`).
- `TropApp` deletes the old `com.trop.spotify.canvas` item at launch; the rebuild keeps that cleanup.
- Rule: service, account names and stored encodings stay. The keychain survives reinstall, so a mismatch silently signs the user out.

### 4.4 Woof Cloud

Specified in `docs/settings-sync.md`, `docs/play-sync.md`, `docs/devices.md`, checked by `scripts/check_*.py` with `scripts/*_cases.json`. Blobs: `woofmusic.settings`, `woofmusic.live`, `woofmusic.session`, play weeks. The desktop implements the same files in `crates/trop/src/settings/` (`settings_sync.rs`, `play_sync.rs`, `devices.rs`, `woof_cloud.rs`). The rebuild changes neither format nor docs.

### 4.5 App group and widgets

- App group `group.com.laskywolf.Music` in `Trop/Trop.entitlements` and `WoofWidgets/WoofWidgets.entitlements`.
- Files in the group container: `nowplaying.json`, `quickpicks.json`, `stats.json` (written by `WidgetSync`, read by `Shared/NowPlayingShared.swift`). The JSON shapes are defined in `Shared/`, which the rebuild does not change.
- Bundle ID, URL schemes, Siri intents and Shortcuts names stay, or existing shortcuts break.

### 4.6 Files

- Downloads: `Documents/Downloads/` (first profile) or `Documents/Profiles/<uuid>/Downloads/`. `downloaded_track.local_path` points into it.

## 5. Trim vs carry over

| Layer | Trop % | Plan | Spec |
|---|---:|---|---|
| Data | 82% | carry over `DatabaseMigrations.swift`; trim service and entities | `crates/trop/src/database/`, `tests/database_test.rs` |
| Integrations/LastFM | 67–75% | trim | `last_fm/`, `tests/scrobbling_test.rs`, `fixtures/last_fm/` |
| Network | 55–63% | trim; parsers one file per page kind | `networking/`, `home/`, `search/`, `detail/`, `tests/*_parser_test.rs`, `fixtures/trop/*.json` |
| Account | 57–60% | trim; keep keychain and profile paths (4.3) | — (desktop uses its own keyring) |
| Settings | 53–62% | trim store toward one table of keys + defaults | `settings/settings_store.rs`, `settings_defaults.json`, 31 tests |
| Player transitions | 23% | trim | `audio/mix_planner.rs`, `crossfade.rs`, `track_analyzer.rs`, `tests/crossfade_test.rs` |
| Lyrics | 43% | trim | `audio/lyrics/`, `tests/lyrics_test.rs`, `tests/lyrics_romanizer_test.rs`, `fixtures/lyrics/` |
| Sync | 0% | trim, same format | `settings/*sync*.rs`, `woof_cloud.rs`, `tests/woof_cloud_test.rs`, `tests/sync_services_test.rs` |
| Library edits, downloads | 29–31% | trim | `services/`, `tests/playlist_edits_test.rs`, `tests/download_manager_test.rs` |
| Recap | 0% | trim | `profile/` (13 tests), `fixtures/trop/recap_cases.json` |
| Shared, widgets, share extension | 0% | carry over | — |

The Rust files have the same names in snake_case (`MixPlanner.swift` ↔ `mix_planner.rs`). The crate has 358 tests. Where Swift and Rust disagree, today's Swift behaviour wins for iOS, and the difference is noted in the slice's PR.

Shared fixtures: Swift tests read the JSON in `WoofMusicDesktop/crates/fixtures/`, copied into `TropTests/Fixtures/` by the first slice that uses them, since CI checks out only this repo. Same input, same expected output on both platforms.

## 6. Slices

Each slice is one feature, one PR into the rebuild branch, and can be done by one subagent. Each slice:

1. Reads the old files of the feature (listed in the CSV) and the matching Rust module first.
2. Trims the feature in `Trop/Core/<Feature>/` and `Trop/UI/<Feature>/` following section 1 and 2.1 (Core names mirror the Rust files, UI names follow WoofPlay).
3. Fixes the callers of anything renamed or deleted.
4. Ports or adds tests: logic under `TropTests/` (listed in `Package.swift`, runs with `swift test`), view models under `TropAppTests/`.
5. Passes CI (section 7) and the slice's device check.

| # | Slice | Depends on | Check |
|---|---|---|---|
| S0 | Compatibility guard: `scripts/check_compat.py` in `checks.yml` | — | runs on Linux; fails on a renamed key or changed migration |
| S1 | Folder move only: files to `Core/`/`UI/` per the CSV, no code changes | S0 | CI build |
| S2 | Data + Network + Utilities; drop `Marquee` package | S1 | parser tests on fixtures, schema snapshot |
| S3 | Design + App shell (tabs, router, deep links) | S2 | app tests, `check_player_surface.py` screenshots |
| S4 | Account (sign-in, profiles, keychain) | S2 | sign in, switch profile, relaunch: still signed in |
| S5 | Player core: engine, queue, Now Playing, speed, sleep, EQ | S3 | `PlayQueueTests`, play/skip/background on device |
| S6 | Player transitions: AutoMix, crossfade, analyzer | S5 | `MixPlannerTests`, `TrackAnalyzerTests`, `CrossfadeTests` vs Rust cases |
| S7 | Player UI: full player, mini player, queue | S5 | `check_player_surface.py` |
| S8 | Lyrics | S5 | `LyricsProviderTests`, romanizer tests, lyrics fixtures |
| S9 | Home | S3 | `HomePageParserTests`, offline Home |
| S10 | Search | S3 | `SearchParserTests` |
| S11 | Explore | S3 | parser fixtures (`explore.json`, `charts.json`, `mood_category.json`) |
| S12 | Detail | S3 | `*PageParserTests` |
| S13 | Library (sync bridge, playlist edits, history) | S12 | `PlaylistReorderTests`, edit a playlist on device |
| S14 | Downloads | S13 | `DownloadFilesTests`; 2.x downloads still play after update |
| S15 | Sync (settings, plays, devices, welcome) | S4 | `check_settings_sync.py`, `check_play_sync.py`, `check_devices.py` |
| S16 | Together | S5 | `ListenTogetherProtocolTests`, room with Metrolist |
| S17 | Recap | S2 | `BadgeTallyTests`, `RecapTallyTests`, `recap_cases.json` |
| S18 | Activity | S2 | `ActivityJSONTests`, `ReleaseMatchTests` |
| S19 | Comments | S5 | comments panel on device |
| S20 | Integrations: one sub-slice each for LastFM, ListenBrainz, Discord, Odesli+Shazam, SponsorBlock | S5 | Rust test cases ported; scrobble on device |
| S21 | Settings screens + diagnostics + updater | all above | every key in the S0 list has a screen or is marked internal |
| S22 | Platform: widget data, intents; delete CarPlay | S5 | widgets show data after update |
| S23 | Upgrade test: install 2.x, fill data, install rebuild over it | all | checklist in section 7 |

S9–S12 and S16–S20 can run in parallel; they touch different folders. S5 → S6/S7/S8 run in order because they share the player.

## 7. Verification

No Swift compiler on the Linux machine. Every build and test runs on GitHub Actions macOS runners:

- `checks.yml`: privacy check, `swift test`, settings/play/devices sync checks, player surface screenshots in Simulator.
- `checks.yml` job `app-tests`: `build_ipa.sh` with `RUN_APP_TESTS=1`, runs `TropAppTests` in Simulator.
- `nightly.yml`: builds the IPA for a device test.

`checks.yml` runs on pull requests and on `workflow_dispatch`. Pushing `rebuild/*` branches and opening PRs into `rebuild/main` is allowed (section Decisions).

Rust ports: a slice that ports logic with Rust tests copies the Rust test cases (inputs and expected outputs) into the Swift test.

Device upgrade checklist (S23):

- Install the last 2.x IPA, sign in with two Google accounts, download an album, play songs, set AutoMix, link Last.fm and the Woof Cloud code.
- Install the rebuild IPA over it.
- Expected: both accounts signed in, library and history present, the album plays offline, AutoMix on, Last.fm linked, settings sync shows no conflict, widgets show the current song.

## 8. Branches

- The rebuild branch is `rebuild/main`, cut from `main` at `7cf15c0` (the `release/2.0` merge). Slices are PRs into `rebuild/main`.
- Fixes on `main` during the rebuild: merge `main` into `rebuild/main` before each slice. A fix in a file the rebuild already deleted is re-applied by hand in the new file and listed in the slice PR.
- `rebuild/main` merges into `main` once S23 passes, as release 3.0.
- Until then `main` keeps shipping 2.x builds.

## Decisions

Decided:

- All features stay, including lyric share cards, the romanizer with its own rules, Crate Dig, the sleep-end animation, all five lyrics providers, podcasts, devices handoff and Listen Together. Each is trimmed in the new structure.
- CarPlay is dropped: its entitlement is not available to sideloaded ad-hoc builds.
- Target size is ~33k lines. Consistency with WoofPlay and the desktop comes before line count.
- CI access: standing OK to push `rebuild/*` branches, open PRs into `rebuild/main` (never `main`), and run `checks.yml` on them. Merging still needs a separate OK per PR.
