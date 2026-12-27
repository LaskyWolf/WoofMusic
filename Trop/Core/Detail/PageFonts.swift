//
//  PageFonts.swift
//  Trop
//

import Foundation
import Observation

/// The title font of each page and song, saved as soon as it's picked, so it's the same on every visit.
@MainActor
@Observable
final class PageFonts {
    static let shared = PageFonts()

    /// The most artists looked up for one page: MusicBrainz takes a request a second.
    private static let mostLookups = 3
    /// Past this, a font is forgotten for each new one.
    private static let mostSaved = 5000
    private static let file = URL.applicationSupportDirectory.appending(path: "page_fonts.json")

    private var saved: [String: TitleStyle]
    /// One write at a time, so an older one can't finish last.
    @ObservationIgnored private let writes = DispatchQueue(label: "page-fonts", qos: .utility)

    private init() {
        let read = (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode([String: TitleStyle].self, from: $0) }
        saved = read ?? [:]
    }

    /// The font picked for a page before.
    func style(of page: String) -> TitleStyle? { saved[Self.key(page)] }

    func style(ofSong videoId: String?) -> TitleStyle? {
        guard SettingsStore.shared.titleFonts, let videoId else { return nil }
        return style(of: Self.songKey(videoId))
    }

    static func songKey(_ videoId: String) -> String { "song:\(videoId)" }

    /// Picks a page's font from what is known now. It's picked once and never changes.
    func pick(for page: String, from facts: PageFacts) async {
        let page = Self.key(page)
        guard saved[page] == nil else { return }
        var facts = facts
        for index in facts.artists.indices {
            facts.artists[index].genres = await ArtistKindService.shared.knownGenres(of: facts.artists[index].name)
        }
        // Another view may have picked it meanwhile.
        guard saved[page] == nil else { return }
        // ponytail: forgets any page, not the oldest; keep dates if that ever shows.
        if saved.count >= Self.mostSaved, let other = saved.keys.first { saved[other] = nil }
        saved[page] = TitleStyle.pick(facts)
        let (now, file) = (saved, Self.file)
        writes.async {
            try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try? JSONEncoder().encode(now).write(to: file, options: .atomic)
        }
        // For the other pages these artists are on. Its own task: it goes on when the page closes.
        let unknown = facts.artists.filter { $0.genres == nil && !TitleTables.shared.knows($0.name) }.prefix(Self.mostLookups)
        Task {
            for artist in unknown {
                guard await ArtistKindService.shared.lookUp(artist.name) else { return }
            }
        }
    }

    /// YouTube has two ids for a playlist, one with "VL" before the other.
    static func key(_ page: String) -> String {
        page.hasPrefix("VL") ? String(page.dropFirst(2)) : page
    }
}
