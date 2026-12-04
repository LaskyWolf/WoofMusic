import SwiftUI
import UIKit
import XCTest
@testable import Trop

/// What the app writes for the widgets: songs, Quick Picks payloads, tints and covers.
@MainActor
final class WidgetSyncTests: XCTestCase {
    private func song(_ id: String, title: String = "Night Drive", artists: [String] = ["Pup"]) -> SongItem {
        SongItem(videoId: id, title: title, artists: artists.map { YTArtist(name: $0, id: nil) },
                 duration: 185, isExplicit: false)
    }

    private func state(_ title: String, isPlaying: Bool = true) -> NowPlayingState {
        NowPlayingState(title: title, artist: "Pup", isPlaying: isPlaying, isPodcast: false)
    }

    private func card(_ song: SongItem) throws -> WidgetSong {
        WidgetSong(videoId: song.videoId, title: song.title, artist: "", payload: try JSONEncoder().encode(song))
    }

    private func image(width: CGFloat, height: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    // MARK: - Song changes

    func testFirstWriteIsNoSongChange() {
        XCTAssertFalse(WidgetSync.songChanged(from: nil, to: state("A")))
    }

    func testNewTitleIsASongChange() {
        XCTAssertTrue(WidgetSync.songChanged(from: state("A"), to: state("B")))
    }

    func testPauseIsNoSongChange() {
        XCTAssertFalse(WidgetSync.songChanged(from: state("A"), to: state("A", isPlaying: false)))
    }

    // MARK: - Quick Picks payloads

    func testQuickPickPayloadsDecodeInOrder() throws {
        let songs = [song("v1"), song("v2", title: "Roads")]
        let snapshot = QuickPicksSnapshot(songs: try songs.map { try card($0) })
        XCTAssertEqual(WidgetSync.songs(in: snapshot), songs)
    }

    func testCardsWithoutAPayloadAreSkipped() throws {
        let kept = song("v1")
        let bare = WidgetSong(videoId: "v2", title: "T", artist: "")
        var broken = WidgetSong(videoId: "v3", title: "T", artist: "")
        broken.payload = Data("not json".utf8)
        let snapshot = QuickPicksSnapshot(songs: [bare, try card(kept), broken])
        XCTAssertEqual(WidgetSync.songs(in: snapshot), [kept])
    }

    func testNoSnapshotMeansNoSongs() {
        XCTAssertEqual(WidgetSync.songs(in: nil), [])
    }

    func testSnapshotSurvivesTheFileRoundTrip() throws {
        let snapshot = QuickPicksSnapshot(songs: [try card(song("v1"))], isEnabled: false)
        let data = try JSONEncoder().encode(snapshot)
        XCTAssertEqual(try JSONDecoder().decode(QuickPicksSnapshot.self, from: data), snapshot)
    }

    // MARK: - Widget songs

    func testWidgetSongUsesTheShortTitleAndAllArtists() async {
        let item = song("v1", title: "Night Drive (feat. Rex) [Official Video]", artists: ["Pup", "", "Rex"])
        let shown = await WidgetSync.shared.widgetSong(item)
        XCTAssertEqual(shown.videoId, "v1")
        XCTAssertEqual(shown.title, "Night Drive")
        XCTAssertEqual(shown.artist, "Pup, Rex")
    }

    func testWidgetSongWithoutThumbnailHasNoCover() async {
        let shown = await WidgetSync.shared.widgetSong(song("v1"))
        XCTAssertNil(shown.artwork)
        XCTAssertFalse(shown.isPinned)
        XCTAssertNil(shown.payload)
    }

    // MARK: - Tint

    func testTintIsPackedAsRRGGBB() {
        XCTAssertEqual(WidgetSync.rgb(Color(hex: 0xFF0000)), 0xFF0000)
        XCTAssertEqual(WidgetSync.rgb(Color(hex: 0x00FF00)), 0x00FF00)
        XCTAssertEqual(WidgetSync.rgb(Color(hex: 0x0000FF)), 0x0000FF)
    }

    func testWhiteAndBlackTints() {
        XCTAssertEqual(WidgetSync.rgb(Color(hex: 0xFFFFFF)), 0xFFFFFF)
        XCTAssertEqual(WidgetSync.rgb(Color(hex: 0x000000)), 0)
    }

    // MARK: - Covers

    func testCoverIsScaledToASquare() throws {
        let data = try XCTUnwrap(WidgetSync.jpeg(image(width: 500, height: 300), side: 120, maxBytes: 20_000))
        XCTAssertLessThanOrEqual(data.count, 20_000)
        let decoded = try XCTUnwrap(UIImage(data: data))
        XCTAssertEqual(decoded.size.width * decoded.scale, 120)
        XCTAssertEqual(decoded.size.height * decoded.scale, 120)
    }

    func testCoverTooBigForTheLimitIsDropped() {
        XCTAssertNil(WidgetSync.jpeg(image(width: 300, height: 300), side: 300, maxBytes: 10))
    }
}
