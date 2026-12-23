import AVFoundation
import Foundation
import XCTest
@testable import Trop

/// Download bitrates, error messages, and matching saved rows to files, in a temporary folder.
@MainActor
final class DownloadManagerTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("DownloadManagerTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
        try super.tearDownWithError()
    }

    /// Writes a file; the scan skips files under 8 KB.
    @discardableResult
    private func file(_ name: String, bytes: Int = 9_000, in directory: URL? = nil) throws -> URL {
        let url = (directory ?? folder).appendingPathComponent(name)
        try Data(count: bytes).write(to: url)
        return url
    }

    private func track(_ id: String, path: String) -> DownloadedTrackEntity {
        DownloadedTrackEntity(
            id: id, title: "Song", artist: "Band", duration: 200,
            thumbnailUrl: nil, localPath: path, downloadedAt: Date(timeIntervalSince1970: 0)
        )
    }

    func testBitrateFollowsTheQuality() {
        XCTAssertEqual(DownloadManager.transcodeBitrate(for: .auto), 192_000)
        XCTAssertEqual(DownloadManager.transcodeBitrate(for: .high), 192_000)
        XCTAssertEqual(DownloadManager.transcodeBitrate(for: .standard), 96_000)
    }

    func testOnlyARunningDownloadIsActive() {
        XCTAssertFalse(DownloadManager.hasActive([:]))
        XCTAssertFalse(DownloadManager.hasActive(["a": .completed, "b": .failed("x"), "c": .notStarted]))
        XCTAssertTrue(DownloadManager.hasActive(["a": .completed, "b": .downloading(0.4)]))
    }

    func testNetworkErrorsGetPlainMessages() {
        XCTAssertEqual(DownloadManager.userFacingDownloadError(URLError(.notConnectedToInternet)), "No internet connection.")
        XCTAssertEqual(DownloadManager.userFacingDownloadError(URLError(.networkConnectionLost)), "No internet connection.")
        XCTAssertEqual(DownloadManager.userFacingDownloadError(URLError(.timedOut)), "The download timed out.")
        XCTAssertEqual(DownloadManager.userFacingDownloadError(URLError(.badServerResponse)), "Download failed. Try again.")
    }

    func testDownloadErrorsShowTheirDescription() {
        XCTAssertEqual(
            DownloadManager.userFacingDownloadError(DownloadError.invalidStreamURL),
            "The stream URL returned by the server was invalid"
        )
        XCTAssertEqual(
            DownloadManager.userFacingDownloadError(DownloadError.invalidAudio("too small")),
            "The downloaded file isn't playable audio. Try again."
        )
    }

    func testAudioProcessingErrorsAskToTryAgain() {
        let error = NSError(domain: AVFoundationErrorDomain, code: -11800)
        XCTAssertEqual(DownloadManager.userFacingDownloadError(error), "Could not process this track for offline playback. Try again.")
        XCTAssertEqual(DownloadManager.userFacingDownloadError(NSError(domain: "other", code: 1)), "Download failed. Try again.")
    }

    func testStoredFileNameIsFoundInTheFolder() throws {
        let url = try file("Band - Song [dQw4w9WgXcQ].m4a")
        XCTAssertEqual(DownloadManager.resolvedURL(forStoredPath: url.lastPathComponent, in: folder)?.path, url.path)
    }

    func testStoredFullPathIsUsedWhenTheFileIsThere() throws {
        let url = try file("Band - Song [dQw4w9WgXcQ].m4a")
        XCTAssertEqual(DownloadManager.resolvedURL(forStoredPath: url.path, in: folder)?.path, url.path)
    }

    /// The app's folder path changes after a reinstall; the file name still matches.
    func testAnOldFullPathFallsBackToTheFileName() throws {
        let url = try file("Band - Song [dQw4w9WgXcQ].m4a")
        let old = "/var/old-container/Downloads/\(url.lastPathComponent)"
        XCTAssertEqual(DownloadManager.resolvedURL(forStoredPath: old, in: folder)?.path, url.path)
    }

    func testAMissingFileResolvesToNothing() {
        XCTAssertNil(DownloadManager.resolvedURL(forStoredPath: "Gone [dQw4w9WgXcQ].m4a", in: folder))
    }

    func testScanKeepsOnlyFullSizedSongFiles() throws {
        try file("Band - Song [dQw4w9WgXcQ].m4a")
        try file("Tiny [aaaaaaaaaaa].m4a", bytes: 100)
        try file("Other [bbbbbbbbbbb].mp3")
        try file("No id.m4a")
        try file("Mine [local-abc123].mp3")
        let found = DownloadManager.scanDownloadedFiles(in: folder)
        XCTAssertEqual(Set(found.keys), ["dQw4w9WgXcQ", "local-abc123"])
        XCTAssertEqual(found["dQw4w9WgXcQ"]?.lastPathComponent, "Band - Song [dQw4w9WgXcQ].m4a")
    }

    func testScanOfAMissingFolderFindsNothing() {
        XCTAssertTrue(DownloadManager.scanDownloadedFiles(in: folder.appendingPathComponent("none")).isEmpty)
    }

    func testReconcileSortsRowsAndFiles() throws {
        let kept = try file("Kept [keptkeptkep].m4a")
        let moved = try file("Moved [movedmovedm].m4a")
        try file("Orphan [orphanorpha].m4a")
        let rows = [
            track("keptkeptkep", path: kept.lastPathComponent),
            track("movedmovedm", path: "/var/old-container/\(moved.lastPathComponent)"),
            track("missingmiss", path: "Missing [missingmiss].m4a")
        ]

        let plan = DownloadManager.reconcile(rows, in: folder)

        XCTAssertEqual(Set(plan.kept.keys), ["keptkeptkep", "movedmovedm"])
        XCTAssertEqual(plan.pathFixes.map(\.id), ["movedmovedm"])
        XCTAssertEqual(plan.pathFixes.first?.localPath, moved.lastPathComponent)
        XCTAssertEqual(plan.missing.map(\.id), ["missingmiss"])
        XCTAssertEqual(plan.orphans.map(\.videoId), ["orphanorpha"])
        XCTAssertNotNil(plan.orphans.first?.modified)
    }

    /// A row whose stored name is wrong still finds its file by id.
    func testReconcileFindsARenamedFileById() throws {
        let renamed = try file("New Name [keptkeptkep].m4a")
        let plan = DownloadManager.reconcile([track("keptkeptkep", path: "Old Name [keptkeptkep].m4a")], in: folder)
        XCTAssertEqual(plan.kept["keptkeptkep"]?.localPath, renamed.lastPathComponent)
        XCTAssertEqual(plan.pathFixes.count, 1)
        XCTAssertTrue(plan.orphans.isEmpty)
    }

    func testPiecesCoverTheWholeFile() {
        let mb = PieceDownload.pieceBytes
        XCTAssertEqual(PieceDownload.offsets(after: mb, total: 3 * mb + 1), [mb, 2 * mb, 3 * mb])
        XCTAssertEqual(PieceDownload.offsets(after: 10, total: 10), [])
        XCTAssertEqual(PieceDownload.total(inContentRange: "bytes 0-9/3145728"), 3_145_728)
        XCTAssertNil(PieceDownload.total(inContentRange: "bytes 0-9/*"))
    }
}
