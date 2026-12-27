<div align="center">

<img src=".github/assets/banner.svg" width="100%" alt="Woof Music: YouTube Music, native on iPhone" />

[![iOS 26.2+](https://img.shields.io/badge/iOS-26.2%2B-black?logo=apple)](#install)
[![SwiftUI](https://img.shields.io/badge/Swift-SwiftUI-F05138?logo=swift&logoColor=white)](Trop)
[![Player: mpv](https://img.shields.io/badge/player-mpv-691f69)](https://mpv.io)
[![License: GPLv3](https://img.shields.io/badge/license-GPLv3-blue)](LICENSE.txt)
[![Release](https://img.shields.io/github/v/release/LaskyWolf/WoofMusic?include_prereleases&label=release)](https://github.com/LaskyWolf/WoofMusic/releases)

**A free, open source YouTube Music client for iPhone, written in SwiftUI.**
It plays without ads and mixes songs like a DJ.

<img src=".github/assets/1.png" width="31%" alt="Home" />&nbsp;
<img src=".github/assets/2.png" width="31%" alt="Player" />&nbsp;
<img src=".github/assets/3.png" width="31%" alt="Queue" />

<sub>The app's screens, with music content replaced by placeholders.</sub>

</div>

> [!WARNING]
> **Early stage.** Woof Music is a personal project, provided as is, without any warranty. Expect bugs and missing features.

## Companion app

**[WoofMusic Desktop](https://github.com/LaskyWolf/WoofMusicDesktop)** is the same player for Linux and Windows, written in Rust. The Windows version has not been tested yet. Each app works on its own. Used together:

- with the same Google account, your likes, playlists, albums and artists are on both
- with the same private [sync code](#sync), settings, History, Recap and badges sync between them
- with that code, each one also shows what the other plays, and can take over the music

## Highlights

| | |
| --- | --- |
| 🎧 **AutoMix** | DJ-style transitions: the songs share a tempo (also at half or double speed), the bass swaps on the bar, and each mix picks an effect: sweep, EQ swap, loop, echo, wash, riser or tape stop. Songs whose beats don't match get a timed effect, and two that clash in other ways too can play one after the other instead. |
| 🌊 **Smart Crossfade** | Fades into the next song where the current one winds down. |
| ⬇️ **Real downloads** | Songs, albums and playlists play offline with their covers. Without a connection, Home shows what is saved, and the queue skips the rest. |
| 👤 **Separate accounts** | Each Google account keeps its own library, downloads, history, Recap and linked services. |
| 🧊 **Native iOS 26** | Liquid Glass controls, system menus and zoom transitions, with icons that move when you use them. |

## Features

- Your YouTube Music Home, Explore, moods and genres, with Flow, On Repeat, Rewind and artist mixes, and a For You page in Explore
- Album, playlist, artist, podcast and Downloads pages in the colors of their cover, with a title font that fits the music; each has a switch in Appearance
- The playing song's title and lyrics in fonts that fit it too
- Official animated covers in the player, on album pages and on the Lock Screen, for albums that have one
- AutoMix, equalizer, speed and pitch, landscape player and song comments
- Sleep timer, and sleep sessions that play calm music until it ends
- Radios that keep going: endless with a setting, or longer with a button at the end of the queue
- Songs and artists you block stay out of radios, suggestions and the queue
- Two-column Home, Library, Explore and Downloads on iPhone in landscape
- Crate Dig, a small game on Home while offline: find the record each piece of a cover comes from
- Library sync, playlist editing, offline downloads and multi-select
- Playlists you can edit can be reordered by dragging their songs, and songs you add can go to the top
- Audio files can be added from the Files app, or uploaded to your YouTube Music library, with a long press on Downloads
- Music videos in Search, Home, Explore and artist pages, matched with their songs, with a setting to never show video
- Monthly Woof Recap with 50 badges
- Optional [sync](#sync) with WoofMusic Desktop and your other devices
- Listen Together rooms that work with Metrolist
- Synced lyrics from six providers, translated on the device
- Several Google accounts, search and Incognito mode
- Notifications for new releases from the artists you follow
- Widgets, Siri and Shortcuts, Last.fm, ListenBrainz and Discord
- Opens YouTube, YouTube Music and Shazam links from any app, and Spotify and Apple Music links with an Odesli API key

## Sync

Settings Sync, on the account page at the top of Settings, connects the app to WoofMusic Desktop and to your other devices, through Woof Cloud. Everything is encrypted before it leaves the iPhone. Make a code on one device and enter it on the others. The same code works in every Woof app.

- **Settings** are the same on every device. Appearance, the equalizer, Listen Together and Library Sync stay on each one.
- **Plays** are shared between devices signed in to the same Google account. History, badges and Recap count them all.
- **Devices**, in the player's ⋯ menu, shows what your other devices play, controls it, and moves the music from one to another. When a device isn't connected, its last song and queue can still go on here.

Accounts and downloaded songs stay on each device. Save your code: if you lose it, nobody can get it back for you.

## Speed

- Home opens on the last saved page, or on the sections built from your library, before YouTube answers.
- The next song's stream address is loaded while the current one plays, so skipping starts at once.
- Covers of the neighbouring songs load ahead of a swipe.
- Images are held in a memory-limited cache.

## Privacy

- The app has no analytics. It talks to YouTube Music directly.
- Sync is off until you make or enter a sync code. Your settings, except Appearance, and your plays are then encrypted on the iPhone and saved on Woof Cloud, the project's own server. Each Google account's plays are kept apart, under a name that hides the account. Your Google sign-in, library, search history and downloads are never synced. How it works: [settings](docs/settings-sync.md) and [plays](docs/play-sync.md).
- With a sync code, devices that are on tell each other what they play through Woof Cloud. These messages are encrypted too, and Woof Cloud keeps none of them. It keeps only the last queue you played, also encrypted, so it can go on elsewhere. Incognito songs are never sent. [How it works](docs/devices.md).
- SponsorBlock receives the ID of each song you play. Turn off the non-music skip in Settings to stop that.
- Lyrics providers receive the title and artist of songs they look up.
- YouTube Music receives each play while you are signed in, so it appears in your history.
- Deezer receives the names of the artists you follow, to date their new releases.
- Apple receives the artist, album and title of the music whose animated cover is looked up. Turn off Animated Covers in Appearance to stop that.
- Odesli receives the Spotify and Apple Music links you open, only after you add an API key.
- To check whether a user video is a YouTube Short, youtube.com receives its ID.
- Last.fm, ListenBrainz and Discord receive what you play only after you connect them.
- The log file stays on the iPhone until you share it from Settings.

## Install

You need iOS 26.2 or later and a YouTube Music account.

**From the Flarestore source (easiest):** open https://woof-cloud.wolflasky.workers.dev/woofmusic on your iPhone and tap **Add to SideStore** or **Add to AltStore**, or add `https://woof-cloud.wolflasky.workers.dev/flarestore/source.json` as a source by hand. Install the app from there; updates arrive the same way.

**Or build your own:**

1. Fork this repository.
2. Open the **Actions** tab and run the **iPhone Build** workflow.
3. Download the `WoofMusic-iOS` artifact from the finished run. It contains `WoofMusic-<version>.ipa`.
4. Sideload it with a tool that re-signs apps with your Apple ID: AltStore, SideStore, Feather or KravaSign. AltStore PAL is not supported.
5. Open Woof Music and follow the welcome screen. You can also set up sync and sign in later, in Settings.

### Build on a Mac

You need Xcode.

```bash
./build_ipa.sh
```

The IPA is written to `build/WoofMusic-<version>.ipa`. The version comes from `MARKETING_VERSION` in the Xcode project.

To run the unit tests of the app's logic (AutoMix, song titles, playlist moves and more):

```bash
swift test
```

### Discord Social SDK

Discord Rich Presence uses Discord's Social SDK, a proprietary binary that is not in this repository. Without it the app builds and runs, and Discord login shows an error.

To enable it:
1. Download `DiscordSocialSdk-<version>.zip` (the C++ one) from the Discord Developer Portal.
2. Attach it to a release tagged `discord-sdk` in a **private** repository. A release in a public repository can be downloaded by anyone.
   ```bash
   gh release create discord-sdk --repo <owner>/<private-repo> DiscordSocialSdk-<version>.zip
   ```
3. Create a fine-grained personal access token with read-only **Contents** access to that private repository, then add it and the repository name to this repository's Actions settings:
   ```bash
   gh secret set DISCORD_SDK_TOKEN --repo <owner>/<repo>
   ```
   ```bash
   gh variable set DISCORD_SDK_REPO --repo <owner>/<repo> --body <owner>/<private-repo>
   ```
   The workflow downloads the SDK from there. If it can't, the build continues without it and shows a warning.
4. For a local build, put `discord_partner_sdk.xcframework` in `build/discord/`.

## My projects

| Project | What it is |
| --- | --- |
| **WoofMusic** (this one) | YouTube Music client for iPhone |
| [WoofMusic Desktop](https://github.com/LaskyWolf/WoofMusicDesktop) | YouTube Music client for Linux and Windows, the companion of WoofMusic |
| [WoofPlay](https://github.com/LaskyWolf/WoofPlay) | Video player for iPhone: YouTube, Twitch, your own files and torrents |
| [WoofPhoto](https://github.com/LaskyWolf/WoofPhoto) | iPhone client for your Immich photo server |
| [Flarestore](https://github.com/LaskyWolf/flarestore) | SideStore and AltStore source that installs and updates the Woof apps |
| [HowlStore](https://github.com/LaskyWolf/howlstore) | Software store and system updater for Arch Linux, CachyOS, Fedora and Debian |
| [HowlPeek](https://github.com/LaskyWolf/howlpeek) | Quick file previews for KDE Plasma: select a file in Dolphin and press Space |
| [Yiff 'Em All](https://github.com/LaskyWolf/yiff-em-all) | Finds the pictures you saved on Telegram, Twitter and Bluesky on e621 and favorites them |
| [KDE Connect fork](https://github.com/LaskyWolf/kdeconnect-ios) | KDE Connect for iPhone, with media control, PC volume and screen lock |
| [Swiftgram fork](https://github.com/LaskyWolf/Telegram-iOS) | Unofficial Telegram client for iPhone, without ads and without Swiftgram's own server |

## Credits

Woof Music is a fork of [Trop](https://github.com/686udjie/Trop) by 686udjie.

- [SwiftyTube](https://github.com/686udjie/SwiftyTube): Swift InnerTube client for YouTube Music requests, sign-in and session renewal
- [InnerTubeX](https://github.com/MetrolistGroup/innertubex): extended InnerTube API library for Kotlin
- [zemer-cipher](https://github.com/ZemerTeam/zemer-cipher): YouTube cipher deobfuscation and PoToken generation
- [Metrolist](https://github.com/MetrolistGroup/Metrolist): YouTube Music client for Android
- [mpv](https://mpv.io): audio playback
- [SponsorBlock](https://sponsor.ajay.app): community data on non-music segments

## License

[GPLv3](LICENSE.txt), like Trop. Woof Music is not affiliated with, endorsed or sponsored by Google or YouTube.
