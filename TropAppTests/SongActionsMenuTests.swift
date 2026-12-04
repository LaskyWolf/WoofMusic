import SwiftUI
import XCTest
@testable import Trop

/// Which artists Go To offers, which search result opens, and renders of the menu's two hosts.
@MainActor
final class SongActionsMenuTests: XCTestCase {
    private let song = SongItem(
        videoId: "v1", title: "Night Drive",
        artists: [YTArtist(name: "Mira Vale", id: "UC1"), YTArtist(name: "", id: nil), YTArtist(name: "Juno", id: nil)],
        duration: 157, isExplicit: false
    )

    private func artist(_ name: String, id: String) -> ArtistItem {
        ArtistItem(browseId: id, name: name, isSubscribed: false)
    }

    func testArtistsWithoutANameAreLeftOut() {
        XCTAssertEqual(song.namedArtists.map(\.name), ["Mira Vale", "Juno"])
    }

    func testExactNameWinsOverSearchRanking() {
        let results = [artist("Mira Vale Tribute", id: "UC9"), artist("mira vale ", id: "UC1")]
        XCTAssertEqual(results.bestMatch(forName: " Mira Vale")?.browseId, "UC1")
    }

    func testWithoutAnExactNameTheFirstResultOpens() {
        let results = [artist("Mira Vale Tribute", id: "UC9"), artist("Mira", id: "UC2")]
        XCTAssertEqual(results.bestMatch(forName: "Mira Vale")?.browseId, "UC9")
    }

    func testNoResultsOpenNothing() {
        XCTAssertNil([ArtistItem]().bestMatch(forName: "Mira Vale"))
    }

    func testMenuRendersAsButtonAndAsLongPressMenu() {
        for asContextMenu in [false, true] {
            let menu = SongActionsMenu(song: song, asContextMenu: asContextMenu) { Text("More") }
                .environment(SettingsStore(saved: nil))
            let renderer = ImageRenderer(content: menu.frame(width: 390, height: 300))
            XCTAssertNotNil(renderer.uiImage, "asContextMenu: \(asContextMenu)")
        }
    }
}
