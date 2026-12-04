// swift-tools-version: 6.0
import PackageDescription

/// The app's logic that builds without its UI or database, tested on a Mac with `swift test`.
/// The app itself builds from Trop.xcodeproj; this package only lists files to test.
let package = Package(
    name: "TropLogic",
    platforms: [.macOS(.v15)],
    dependencies: [
        // The same YouTube client the app uses, at the version the Xcode project resolves.
        .package(url: "https://github.com/686udjie/SwiftyTube.git", exact: "0.0.9"),
    ],
    targets: [
        .target(
            name: "TropLogic",
            dependencies: ["SwiftyTube"],
            path: ".",
            sources: [
                "Shared/BadgeKind.swift",
                "Trop/Activity/ActivityJSON.swift",
                "Trop/Activity/ReleaseMatch.swift",
                "Trop/Audio/Lyrics/Providers/LyricsHTTP.swift",
                "Trop/Audio/Lyrics/Providers/LyricsProvider.swift",
                "Trop/Audio/Lyrics/Providers/MusixmatchProvider.swift",
                "Trop/Audio/Lyrics/Romanizer/LyricsRomanizer+Arabic.swift",
                "Trop/Audio/Lyrics/Romanizer/LyricsRomanizer+Armenian.swift",
                "Trop/Audio/Lyrics/Romanizer/LyricsRomanizer+Chinese.swift",
                "Trop/Audio/Lyrics/Romanizer/LyricsRomanizer+Cyrillic.swift",
                "Trop/Audio/Lyrics/Romanizer/LyricsRomanizer+Devanagari.swift",
                "Trop/Audio/Lyrics/Romanizer/LyricsRomanizer+Georgian.swift",
                "Trop/Audio/Lyrics/Romanizer/LyricsRomanizer+Greek.swift",
                "Trop/Audio/Lyrics/Romanizer/LyricsRomanizer+Hebrew.swift",
                "Trop/Audio/Lyrics/Romanizer/LyricsRomanizer+Japanese.swift",
                "Trop/Audio/Lyrics/Romanizer/LyricsRomanizer+Korean.swift",
                "Trop/Audio/Lyrics/Romanizer/LyricsRomanizer+Thai.swift",
                "Trop/Audio/Lyrics/Romanizer/LyricsRomanizer.swift",
                "Trop/Audio/MixFrame.swift",
                "Trop/Audio/MixPlanner.swift",
                "Trop/Audio/PlayQueue.swift",
                "Trop/Audio/TrackAnalyzer.swift",
                "Trop/Auth/ProfileStorage.swift",
                "Trop/Components/GlyphMotion.swift",
                "Trop/Detail/AlbumPageParser.swift",
                "Trop/Detail/ArtistPageParser.swift",
                "Trop/Detail/DetailModels.swift",
                "Trop/Detail/PlaylistPageParser.swift",
                "Trop/Detail/PodcastPageParser.swift",
                "Trop/Discord/DiscordActivity.swift",
                "Trop/Discord/DiscordActivityBuilder.swift",
                "Trop/Discord/DiscordDefaults.swift",
                "Trop/Discord/DiscordPresence.swift",
                "Trop/Discord/DiscordTemplateRenderer.swift",
                "Trop/History/ShelfDates.swift",
                "Trop/Home/CrateDigRound.swift",
                "Trop/ListenTogether/ListenTogetherProtocol.swift",
                "Trop/Networking/Models/HomePage.swift",
                "Trop/Networking/Models/HomePageParser.swift",
                "Trop/Networking/Models/YTItem.swift",
                "Trop/Networking/SwiftyTubeShared.swift",
                "Trop/Profile/BadgeTally.swift",
                "Trop/Search/SearchParser.swift",
                "Trop/Services/DownloadFiles.swift",
                "Trop/Services/LocalSong.swift",
                "Trop/Services/PlaylistReorder.swift",
                "Trop/Services/RadioOptions.swift",
                "Trop/Services/RadioParser.swift",
                "Trop/Settings/AppVersion.swift",
                "Trop/Utilities/LetterboxBounds.swift",
                "Trop/Utilities/Log.swift",
                "Trop/Utilities/MusicLink.swift",
                "Trop/Utilities/ShazamLink.swift",
                "Trop/Utilities/SongTitle.swift",
                "Trop/Utilities/VideoMatch.swift"
            ]
        ),
        .testTarget(name: "TropLogicTests", dependencies: ["TropLogic"], path: "TropTests"),
    ],
    swiftLanguageModes: [.v5]
)
