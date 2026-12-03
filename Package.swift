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
            path: "Trop",
            sources: [
                "Activity/ReleaseMatch.swift",
                "Audio/MixFrame.swift",
                "Audio/MixPlanner.swift",
                "Audio/TrackAnalyzer.swift",
                "Home/CrateDigRound.swift",
                "Services/PlaylistReorder.swift",
                "Utilities/SongTitle.swift",
                "Utilities/VideoMatch.swift",
            ]
        ),
        .testTarget(name: "TropLogicTests", dependencies: ["TropLogic"], path: "TropTests"),
    ],
    swiftLanguageModes: [.v5]
)
