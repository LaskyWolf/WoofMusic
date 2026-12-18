import XCTest
@testable import TropLogic

/// `TrackAnalyzer.versionOffset`: where a song starts in its video, and no
/// fit for another recording.
final class VersionOffsetTests: XCTestCase {
    /// Bursts of noise of varied loudness, like a song's sections.
    private func song(seconds: Int) -> [Float] {
        let sampleRate = TrackAnalyzer.sampleRate
        var seed: UInt32 = 7
        return (0..<seconds * sampleRate).map { i in
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let noise = Float(seed >> 8) / Float(1 << 24) - 0.5
            let beat = Float((i / (sampleRate / 3)) * 2_654_435_761 % 97) / 97
            return noise * (0.1 + beat)
        }
    }

    func testFindsAVideosIntro() {
        let sampleRate = TrackAnalyzer.sampleRate
        let song = song(seconds: 60)
        let intro = [Float](repeating: 0.001, count: sampleRate * 7 + sampleRate / 2)
        let offset = TrackAnalyzer.versionOffset(song: song, video: intro + song)
        XCTAssertEqual(offset ?? -1, 7.5, accuracy: 0.06)
        XCTAssertEqual(TrackAnalyzer.versionOffset(song: song, video: song), 0)
        XCTAssertNil(TrackAnalyzer.versionOffset(song: song, video: song.reversed()))
    }
}
