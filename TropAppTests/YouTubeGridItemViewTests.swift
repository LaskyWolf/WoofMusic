import SwiftUI
import XCTest
@testable import Trop

/// The line under a feed card's title, and renders of cards and list rows.
@MainActor
final class YouTubeGridItemViewTests: XCTestCase {
    private let mira = YTArtist(name: "Mira Vale", id: "UC1")
    private var song: SongItem {
        SongItem(videoId: "v1", title: "Night Drive", artists: [mira], duration: 157, isExplicit: false)
    }

    private func subtitle(_ item: YTItem) -> String {
        YouTubeGridItemView.subtitle(for: item) { $0 }
    }

    func testArtistCardSaysArtist() {
        XCTAssertEqual(subtitle(.artist(ArtistItem(browseId: "UC1", name: "Mira Vale", isSubscribed: false))), "Artist")
    }

    func testAlbumCardListsItsArtists() {
        let album = AlbumItem(browseId: "MPREb_1", title: "Night Drive", artists: [mira, YTArtist(name: "Juno")], isExplicit: false)
        XCTAssertEqual(subtitle(.album(album)), "Mira Vale, Juno")
    }

    func testAlbumWithoutArtistsHasNoSubtitle() {
        XCTAssertEqual(subtitle(.album(AlbumItem(browseId: "MPREb_1", title: "Night Drive", artists: [], isExplicit: false))), "")
    }

    func testPlaylistCardHasNoSubtitle() {
        XCTAssertEqual(subtitle(.playlist(PlaylistItem(id: "PL1", title: "Road Trip"))), "")
    }

    func testSongCardShowsTheResolvedLength() {
        var asked: [Int] = []
        let line = YouTubeGridItemView.subtitle(for: .song(song)) { known in
            asked.append(known)
            return 200
        }
        XCTAssertEqual(asked, [157])
        XCTAssertEqual(line, song.subtitleLine(duration: 200))
    }

    func testEpisodeCardUsesItsOwnLength() {
        let episode = EpisodeItem(videoId: "e1", title: "Ep 4", artists: [mira], duration: 2710)
        var asked: [Int] = []
        let line = YouTubeGridItemView.subtitle(for: .episode(episode)) { asked.append($0); return $0 }
        XCTAssertEqual(asked, [2710])
        XCTAssertEqual(line, episode.toSongItem().subtitleLine(duration: 2710))
    }

    func testCardsAndRowsRender() {
        let album = AlbumItem(browseId: "MPREb_1", title: "Night Drive", artists: [mira], isExplicit: false)
        for item in [YTItem.song(song), .album(album)] {
            let views = VStack {
                YouTubeGridItemView(item: item, onTap: {})
                YouTubeListItemView(item: item, onTap: {})
            }
            .environment(SettingsStore(saved: nil))
            XCTAssertNotNil(ImageRenderer(content: views.frame(width: 390, height: 300)).uiImage, item.id)
        }
    }
}
