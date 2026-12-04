import SwiftUI
import XCTest
@testable import Trop

/// The new releases shelf's albums, card text, glow colour, and skeleton drawing.
@MainActor
final class NewReleasesSectionTests: XCTestCase {
    private func album(_ id: String) -> AlbumItem {
        AlbumItem(
            browseId: id,
            title: "Album \(id)",
            artists: [YTArtist(name: "Nova", id: nil)],
            year: 2026,
            thumbnailUrl: nil,
            playlistId: nil,
            isExplicit: false
        )
    }

    func testShelfKeepsOnlyAlbumsInOrder() {
        let items: [YTItem] = [
            .album(album("a")),
            .artist(ArtistItem(browseId: "UC1", name: "Nova", thumbnailUrl: nil, isSubscribed: false)),
            .album(album("b"))
        ]
        XCTAssertEqual(NewReleasesSection.albumItems(in: items).map(\.browseId), ["a", "b"])
    }

    func testShelfWithoutAlbumsIsEmpty() {
        XCTAssertTrue(NewReleasesSection.albumItems(in: []).isEmpty)
    }

    func testMetaJoinsKindAndYear() {
        XCTAssertEqual(NewReleaseCard.metaLine(kind: "Album", year: 2026), "Album · 2026")
    }

    func testMetaShowsWhatIsKnown() {
        XCTAssertEqual(NewReleaseCard.metaLine(kind: "Single", year: nil), "Single")
        XCTAssertEqual(NewReleaseCard.metaLine(kind: nil, year: 2025), "2025")
    }

    func testMetaIsNilWhenNothingIsKnown() {
        XCTAssertNil(NewReleaseCard.metaLine(kind: nil, year: nil))
    }

    func testSpokenLabelReadsTitleArtistsKindAndDownloaded() {
        let label = NewReleaseCard.accessibilityLabel(title: "Midnight Drive", artists: "Nova", kind: "EP", isDownloaded: true)
        XCTAssertEqual(label, "Midnight Drive, Nova, EP, Downloaded")
    }

    func testSpokenLabelSaysAlbumWhenTheKindIsUnknown() {
        let label = NewReleaseCard.accessibilityLabel(title: "Midnight Drive", artists: "", kind: nil, isDownloaded: false)
        XCTAssertEqual(label, "Midnight Drive, Album")
    }

    /// Colours are compared by their resolved components.
    private func resolved(_ color: Color) -> Color.Resolved {
        color.resolve(in: EnvironmentValues())
    }

    func testGlowIsGreyBeforeTheColoursLoad() {
        XCTAssertEqual(resolved(NewReleaseCard.glowColor(nil)), resolved(Color(white: 0.22)))
        XCTAssertEqual(resolved(NewReleaseCard.glowColor([])), resolved(Color(white: 0.22)))
    }

    func testGlowIsTheLastColourDarkened() {
        let glow = resolved(NewReleaseCard.glowColor([.red, .blue]))
        XCTAssertEqual(glow, resolved(Color.blue.mix(with: .black, by: 0.45)))
        XCTAssertNotEqual(glow, resolved(.blue))
    }

    func testSkeletonRenders() {
        XCTAssertNotNil(ImageRenderer(content: NewReleasesSkeleton().frame(width: 390, height: 300)).uiImage)
    }

    /// A shelf with no albums builds no cards, so no artwork or album is loaded.
    func testEmptyShelfRenders() {
        let section = ExploreSection(title: "New albums and singles", kind: .cards, items: [], moods: [])
        let view = NewReleasesSection(section: section, kinds: [:], onOpen: { _ in })
        XCTAssertNotNil(ImageRenderer(content: view.frame(width: 390, height: 300)).uiImage)
    }
}
