import XCTest
@testable import TropLogic

/// A music video is its song's video only when the title, the recording and an artist all match.
final class VideoMatchTests: XCTestCase {
    func testSameSong() {
        // A music video is its song's video only when the title, the recording and an artist all match.
        func isVideo(_ video: String, by artists: [String] = ["Mira Valé"], _ seconds: Int = 0, of song: String = "Night Drive", _ length: Int = 200) -> Bool {
            VideoMatch.isSameSong(
                .init(title: song, artists: ["Mira Vale", "Oto"], duration: length),
                video: .init(title: video, artists: artists, duration: seconds)
            )
        }
        assert(isVideo("Night Drive"))
        assert(isVideo("Night Drive (Official Video)", 261))
        assert(isVideo("Mira Valé - Night Drive [Official Music Video]", 190))
        assert(isVideo("night drive (Lyric Video)", by: ["OTO"], 200))
        assert(isVideo("Night Drive", of: "Night Drive (feat. Oto)", 200))
        assert(isVideo("Night Drive (Live)", of: "Night Drive - Live"))
        assert(isVideo("Night Drive (Live)", 200, of: "Night Drive (Live)", 205))
        assert(isVideo("Live and Learn (Official Video)", of: "Live and Learn"))
        assert(isVideo("夜のドライブ (Official Video)", of: "夜のドライブ"))
        assert(!isVideo("Night Drive (Live Video)"))
        assert(!isVideo("Night Drive (Official Remix Video)"))
        assert(!isVideo("Night Drive (Official Acoustic Video)"))
        assert(!isVideo("Night Drive (Dance Performance Video)"))
        assert(!isVideo("Night Drive", of: "Night Drive (Slowed)"))
        assert(!isVideo("Night Drive (Official Video)", by: ["Someone"]))
        assert(!isVideo("Night Drive (Official Video)", by: []))
        assert(!isVideo("Night Driver"))
        assert(!isVideo("Night Drive", 320 + 1))
        assert(!isVideo("Night Drive", 169))
        assert(!isVideo("!!!", of: "???"))
    }
}
