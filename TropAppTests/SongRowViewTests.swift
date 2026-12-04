import SwiftUI
import XCTest
@testable import Trop

/// The downloaded label under a playlist title, what VoiceOver says for a song, and a row render.
@MainActor
final class SongRowViewTests: XCTestCase {
    private func song(_ id: String, available: Bool = true) -> SongItem {
        SongItem(
            videoId: id, title: "Song \(id)", artists: [YTArtist(name: "Mira Vale", id: "UC1")],
            duration: 157, isExplicit: false, isUnavailable: available ? nil : true
        )
    }

    func testNoSavedSongShowsNoLabel() {
        XCTAssertNil(DownloadedSongsLabel.caption(songs: [song("a"), song("b")], downloadedIds: []))
    }

    func testEverySongSavedSaysDownloaded() {
        XCTAssertEqual(DownloadedSongsLabel.caption(songs: [song("a"), song("b")], downloadedIds: ["a", "b"]), "Downloaded")
    }

    func testSomeSongsSavedShowsTheCount() {
        XCTAssertEqual(
            DownloadedSongsLabel.caption(songs: [song("a"), song("b"), song("c")], downloadedIds: ["b"]),
            "1 of 3 downloaded"
        )
    }

    func testUnavailableSongsAreNotCounted() {
        let songs = [song("a"), song("b", available: false)]
        XCTAssertEqual(DownloadedSongsLabel.caption(songs: songs, downloadedIds: ["a"]), "Downloaded")
        XCTAssertNil(DownloadedSongsLabel.caption(songs: songs, downloadedIds: ["b"]))
    }

    func testPlayableSongHasNoAvailabilityValue() {
        XCTAssertEqual(SongRowView.availabilityLabel(isPlayable: true, isAvailable: true), "")
    }

    func testAvailableSongThatCannotPlayIsNotDownloaded() {
        XCTAssertEqual(SongRowView.availabilityLabel(isPlayable: false, isAvailable: true), "Not downloaded")
    }

    func testGreyedOutSongIsUnavailable() {
        XCTAssertEqual(SongRowView.availabilityLabel(isPlayable: false, isAvailable: false), "Unavailable")
    }

    func testRowRendersInBothModes() {
        for selecting in [false, true] {
            let row = SongRowView(song: song("a"), onTap: {}, isSelecting: selecting, isSelected: selecting)
                .environment(SettingsStore(saved: nil))
            let renderer = ImageRenderer(content: row.frame(width: 390, height: 300))
            XCTAssertNotNil(renderer.uiImage, "selecting: \(selecting)")
        }
    }
}
