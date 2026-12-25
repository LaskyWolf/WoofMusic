import XCTest
@testable import TropLogic

final class TitleFontTests: XCTestCase {
    /// Pages with the font each must get, the same file as WoofMusic Desktop's.
    private struct Case: Decodable {
        struct Page: Decodable {
            struct Artist: Decodable {
                let name: String?
                let share: Double?
                let genres: [String]?
            }
            let id, title: String?
            let artists: [Artist]?
            let songs: [String]?
            let is_vivid: Bool? // swiftlint:disable:this identifier_name
        }
        let page: Page
        let font: TitleFont
        let weight: Int

        var facts: PageFacts {
            PageFacts(
                id: page.id ?? "", title: page.title ?? "",
                artists: (page.artists ?? []).map { .init(name: $0.name ?? "", share: $0.share ?? 0, genres: $0.genres) },
                songs: page.songs ?? [], isVivid: page.is_vivid
            )
        }
    }

    func testRealPagesGetTheSameFontsAsOnDesktop() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/title_font_cases.json")
        let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: url))
        XCTAssertGreaterThan(cases.count, 30)
        for item in cases {
            XCTAssertEqual(TitleStyle.pick(item.facts), TitleStyle(font: item.font, weight: item.weight), item.facts.title)
        }
    }

    func testAPlaylistCountsAllItsArtists() {
        let page = PageFacts(id: "a", title: "Mix", artists: ["Metallica", "Unknown", "Slayer", "Unknown", "Korn"])
        XCTAssertEqual(page.artists.map(\.name), ["Unknown", "Metallica", "Slayer", "Korn"])
        XCTAssertEqual(page.artists[0].share, 0.4)
        XCTAssertGreaterThan(TitleTables.shared.scores(page).max() ?? 0, 2)
    }

    func testMatchesWholeWordsOnly() {
        // "rap" is in "Rapture", and "house" in "Housewife".
        XCTAssertTrue(TitleTables.shared.matches("Rapture Housewife").isEmpty)
        XCTAssertFalse(TitleTables.shared.matches("R&B, Lo-Fi").isEmpty)
    }

    func testEveryTitleFontHasLyricsThatGoWithIt() {
        XCTAssertEqual(TitleFont.allCases.count, 100)
        for font in TitleFont.allCases where !font.isPlain {
            XCTAssertNotEqual(TitleStyle(font: font, weight: 400).lyrics.font, font)
        }
    }

    func testEveryWeightHasAFile() {
        for font in TitleFont.allCases where font.files[TitleFont.anyWeight] == nil {
            guard let weights = TitleTables.shared.weights[font] else {
                XCTAssertEqual(font.files.count, 1, font.rawValue)
                continue
            }
            XCTAssertEqual(font.files.keys.sorted(), weights, font.rawValue)
        }
    }

    func testPagesThatSayNothingDiffer() {
        XCTAssertGreaterThan(Set((0..<60).map { TitleStyle.pick(PageFacts(id: "id\($0)", title: "One", artists: [])).font }).count, 7)
        // FNV-1a's published value for "a".
        XCTAssertEqual(TitleTables.stableHash("a"), 0xaf63_dc4c_8601_ec8c)
    }
}
