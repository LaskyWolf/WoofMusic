// swift-tools-version: 6.0
import PackageDescription

/// The app's logic that needs only Foundation, tested on a Mac with `swift test`.
/// The app itself builds from Trop.xcodeproj; this package only lists files to test.
let package = Package(
    name: "TropLogic",
    platforms: [.macOS(.v15)],
    targets: [
        .target(
            name: "TropLogic",
            path: ".",
            sources: [
                "Shared/BadgeKind.swift",
                "Trop/Activity/ReleaseMatch.swift",
                "Trop/Audio/MixFrame.swift",
                "Trop/Audio/MixPlanner.swift",
                "Trop/Audio/TrackAnalyzer.swift",
                "Trop/Home/CrateDigRound.swift",
                "Trop/Profile/BadgeTally.swift",
                "Trop/Services/PlaylistReorder.swift",
                "Trop/Utilities/SongTitle.swift",
                "Trop/Utilities/VideoMatch.swift",
            ]
        ),
        .testTarget(name: "TropLogicTests", dependencies: ["TropLogic"], path: "TropTests"),
    ],
    swiftLanguageModes: [.v5]
)
