import XCTest
@testable import TropLogic

/// Download file names, and the progress of a run of downloads.
final class DownloadFilesTests: XCTestCase {
    func testStem() {
        XCTAssertEqual(DownloadFiles.stem(title: "Song", artist: "Band", videoId: "abc123"), "Band - Song")
        XCTAssertEqual(DownloadFiles.stem(title: "Song", artist: "", videoId: "abc123"), "Song")
        XCTAssertEqual(DownloadFiles.stem(title: "", artist: "Band", videoId: "abc123"), "abc123")
    }

    func testSanitize() {
        XCTAssertEqual(DownloadFiles.sanitize("AC/DC: Back?"), "AC-DC- Back-")
        XCTAssertEqual(DownloadFiles.sanitize("  ..Intro..  "), "Intro")
        XCTAssertEqual(DownloadFiles.sanitize("..."), "Untitled")
        let long = DownloadFiles.sanitize(String(repeating: "è", count: 200))
        XCTAssertLessThanOrEqual(long.utf8.count, 150)
    }

    func testFileNameRoundTrip() {
        let name = "Band - Song [dQw4w9WgXcQ].m4a"
        XCTAssertEqual(DownloadFiles.videoId(from: name), "dQw4w9WgXcQ")
        XCTAssertEqual(DownloadFiles.displayTitle(fromFileName: name), "Band - Song")
        XCTAssertNil(DownloadFiles.videoId(from: "Band - Song.m4a"))
        XCTAssertNil(DownloadFiles.videoId(from: "Song [abc].m4a"))
        XCTAssertEqual(DownloadFiles.displayTitle(fromFileName: "[dQw4w9WgXcQ].m4a"), "[dQw4w9WgXcQ].m4a")
    }

    func testBatchNeedsTwoStartedSongs() {
        XCTAssertNil(DownloadBatch(ids: ["a", "b"], downloads: ["a": .downloading(0.5), "b": .notStarted]))
        XCTAssertNil(DownloadBatch(ids: ["a"], downloads: [:]))
    }

    func testBatchProgress() throws {
        let downloads: [String: DownloadState] = [
            "a": .completed, "b": .failed("No Wi-Fi"), "c": .downloading(0.5), "d": .failed("Later"), "x": .completed
        ]
        let batch = try XCTUnwrap(DownloadBatch(ids: ["a", "b", "c", "d"], downloads: downloads))
        XCTAssertEqual(batch.total, 4)
        XCTAssertEqual(batch.completed, 1)
        XCTAssertEqual(batch.failed, 2)
        XCTAssertEqual(batch.fraction, 3.5 / 4, accuracy: 1e-9)
        XCTAssertFalse(batch.isDone)
        XCTAssertTrue(DownloadBatch(ids: ["a", "b"], downloads: downloads)?.isDone == true)
        XCTAssertTrue(DownloadState.downloading(0).isDownloading)
        XCTAssertFalse(DownloadState.completed.isDownloading)
    }
}
