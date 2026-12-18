import SwiftUI
import XCTest
@testable import Trop

/// The playlist header's kind line and cover, who may edit, and a render of the page.
@MainActor
final class PlaylistDetailViewTests: XCTestCase {
    private func info(songCount: Int = 0, duration: Int = 0, isCollaborative: Bool = false) -> PlaylistDetailInfo {
        PlaylistDetailInfo(
            title: "Road Trip", songCount: songCount, duration: duration,
            playlistId: "PL1", songs: [], isCollaborative: isCollaborative
        )
    }

    func testEmptyPlaylistSaysOnlyPlaylist() {
        XCTAssertEqual(PlaylistDetailView.kindLine(for: info()), "Playlist")
    }

    func testOneSongIsSingular() {
        XCTAssertEqual(PlaylistDetailView.kindLine(for: info(songCount: 1)), "Playlist · 1 song")
    }

    func testKindLineListsCountAndLength() {
        XCTAssertEqual(
            PlaylistDetailView.kindLine(for: info(songCount: 50, duration: 12310)),
            "Playlist · 50 songs · \(12310.formattedDuration)"
        )
    }

    func testPlaylistArtWinsOverSongCovers() {
        XCTAssertEqual(PlaylistDetailView.coverArt(thumbnailUrl: "p", songArtwork: ["a", "b", "c", "d"]), .image("p"))
    }

    func testFourSongCoversMakeAMosaic() {
        XCTAssertEqual(PlaylistDetailView.coverArt(thumbnailUrl: nil, songArtwork: ["a", "b", "c", "d"]), .mosaic(["a", "b", "c", "d"]))
    }

    func testFewerThanFourSongCoversShowTheFirst() {
        XCTAssertEqual(PlaylistDetailView.coverArt(thumbnailUrl: nil, songArtwork: ["a", "b"]), .image("a"))
    }

    func testNoArtShowsTheGradient() {
        XCTAssertEqual(PlaylistDetailView.coverArt(thumbnailUrl: nil, songArtwork: []), .gradient)
    }

    func testLoadedSharedPlaylistIsCollaborative() {
        let model = PlaylistDetailViewModel(autoPlaylistRoute: .likedSongs)
        XCTAssertFalse(model.isCollaborative)
        model.playlist = info(isCollaborative: true)
        XCTAssertTrue(model.isCollaborative)
    }

    func testSongWithoutRowIdCannotMoveInASyncedPlaylist() {
        let model = PlaylistDetailViewModel(autoPlaylistRoute: .likedSongs)
        let song = SongItem(videoId: "v1", title: "Night Drive", artists: [], duration: 157, isExplicit: false)
        XCTAssertFalse(model.canMove(song))
    }

    func testAutoPlaylistCannotBeEdited() {
        let view = PlaylistDetailView(autoPlaylistRoute: .topSongs(limit: 50))
        XCTAssertFalse(view.isEditable)
        XCTAssertFalse(view.ownsPlaylist)
        XCTAssertFalse(view.canEditSongs)
    }

    func testCollaboratorIconIsAMenuSizedPicture() {
        let plain = CollaboratorIcon.make(avatar: nil, crowned: false)
        let crowned = CollaboratorIcon.make(avatar: nil, crowned: true)
        XCTAssertEqual(plain.size, CGSize(width: 44, height: 44))
        XCTAssertNotEqual(plain.pngData(), crowned.pngData())
    }

    func testLoadingPageRenders() {
        let page = NavigationStack { PlaylistDetailView(autoPlaylistRoute: .likedSongs) }
            .environment(SettingsStore(saved: nil))
            .environment(MiniPlayerScrollState())
        XCTAssertNotNil(ImageRenderer(content: page.frame(width: 390, height: 300)).uiImage)
    }
}
