//
//  HomePage.swift
//  Trop
//
//  Created by 686udjie on 01/07/2026.
//

import Foundation

struct HomePage {
    var chips: [Chip]
    var sections: [Section]
    var continuation: String?

    struct Chip: Hashable {
        var title: String
        var params: String?
    }

    struct Section {
        var title: String
        var items: [YTItem]

        var isSongsOnly: Bool { items.areSongsOnly }
    }
}

/// One Explore (`FEmusic_explore`) shelf.
struct ExploreSection: Identifiable {
    enum Kind {
        /// Vertical song/video rows.
        case rows
        /// Horizontal two-row cards (albums, artists, playlists).
        case cards
        /// Mood & genre tiles (title + browse params, no artwork).
        case moods
    }

    let id = UUID()
    var title: String
    var kind: Kind
    var items: [YTItem]
    var moods: [MoodItem]
}

/// Mood/genre shortcut: drills into `FEmusic_moods_and_genres_category`.
struct MoodItem: Identifiable, Hashable {
    let id = UUID()
    var title: String
    var params: String?
    /// Category color YouTube Music shows next to the button, as 0xRRGGBB.
    var color: Int?
}

enum HomeSection: Identifiable {
    case quickPicks(items: [YTItem])
    case keepListening(items: [YTItem])
    case forgottenFavorites(items: [YTItem])
    case homePageSection(HomePage.Section, index: Int)
    case similarRecommendation(items: [YTItem], title: String)
    case dailyDiscover(items: [YTItem])
    case fromTheCommunity(items: [YTItem])

    var id: String {
        switch self {
        case .quickPicks: return "quick_picks"
        case .keepListening: return "keep_listening"
        case .forgottenFavorites: return "forgotten_favorites"
        case .homePageSection(_, let index): return "homepage_\(index)"
        case .similarRecommendation(_, let title): return "similar_\(title)"
        case .dailyDiscover: return "daily_discover"
        case .fromTheCommunity: return "from_the_community"
        }
    }

    var displayTitle: String {
        switch self {
        case .quickPicks: return "Quick Picks"
        case .keepListening: return "Keep Listening"
        case .forgottenFavorites: return "Forgotten Favorites"
        case .homePageSection(let section, _): return section.title
        case .similarRecommendation(_, let title): return title
        case .dailyDiscover: return "Daily Discover"
        case .fromTheCommunity: return "From the Community"
        }
    }

    var items: [YTItem] {
        switch self {
        case .quickPicks(let items): return items
        case .keepListening(let items): return items
        case .forgottenFavorites(let items): return items
        case .homePageSection(let section, _): return section.items
        case .similarRecommendation(let items, _): return items
        case .dailyDiscover(let items): return items
        case .fromTheCommunity(let items): return items
        }
    }

    var isSongsOnly: Bool {
        switch self {
        case .quickPicks, .forgottenFavorites, .dailyDiscover: return true
        case .similarRecommendation: return true
        case .keepListening: return true
        case .homePageSection(let section, _): return section.isSongsOnly
        case .fromTheCommunity: return false
        }
    }
}

extension HomeSection {
    /// The same section with other items.
    func with(items: [YTItem]) -> HomeSection {
        switch self {
        case .quickPicks: return .quickPicks(items: items)
        case .keepListening: return .keepListening(items: items)
        case .forgottenFavorites: return .forgottenFavorites(items: items)
        case .homePageSection(var section, let index):
            section.items = items
            return .homePageSection(section, index: index)
        case .similarRecommendation(_, let title): return .similarRecommendation(items: items, title: title)
        case .dailyDiscover: return .dailyDiscover(items: items)
        case .fromTheCommunity: return .fromTheCommunity(items: items)
        }
    }

    /// Sections built from library songs whose titles a background fetch may fill in later.
    var showsEnrichedSongs: Bool {
        switch self {
        case .forgottenFavorites, .keepListening: return true
        default: return false
        }
    }

    /// Higher sits higher on Home. Keep Listening is a small strip that sits directly above Quick Picks.
    var weight: Int {
        switch self {
        case .keepListening: return 110
        case .quickPicks: return 100
        case .dailyDiscover: return 70
        case .forgottenFavorites: return 60
        case .homePageSection(_, let index): return 40 - index
        case .similarRecommendation: return 35
        case .fromTheCommunity: return 25
        }
    }
}

/// How Home turns YouTube's shelves and the app's own sections into one ordered page.
enum HomeSections {
    /// YouTube's Quick Picks, Listen Again and Forgotten Favorites shelves become the app's own kinds.
    static func fromServer(_ section: HomePage.Section, index: Int, showQuickPicks: Bool) -> HomeSection {
        let title = section.title.lowercased()
        if title.contains("quick pick") {
            return .quickPicks(items: showQuickPicks ? section.items : [])
        }
        if title.contains("listen again") || title.contains("keep listening") {
            return .keepListening(items: section.items)
        }
        if title.contains("forgotten") || title.contains("favorite") {
            return .forgottenFavorites(items: section.items)
        }
        return .homePageSection(section, index: index)
    }

    /// Lowercased fragments of YouTube shelf titles Home doesn't show: videos aren't supported,
    /// and the others repeat Library, Explore or local sections. "daily discover" only matches
    /// YouTube's shelf: the app's own Daily Discover is a `.dailyDiscover` section.
    static let hiddenServerShelfFragments = [
        "from your library", "your playlist", "daily discover", "shorts", "new release"
    ]

    static func isHiddenServerShelf(_ title: String) -> Bool {
        let title = title.lowercased()
        return hiddenServerShelfFragments.contains { title.contains($0) }
    }

    /// Drops hidden and empty sections, keeps the fuller of two with the same id, and sorts
    /// by weight. Quick Picks stays while empty: pinned songs fill it; turned off, it goes.
    static func ordered(_ sections: [HomeSection], hideExplicit: Bool, showQuickPicks: Bool) -> [HomeSection] {
        var byId: [String: HomeSection] = [:]
        var firstSeenIds: [String] = []
        for section in sections {
            guard let shown = visible(section, hideExplicit: hideExplicit, showQuickPicks: showQuickPicks) else { continue }
            if let existing = byId[shown.id] {
                if shown.items.count > existing.items.count { byId[shown.id] = shown }
            } else {
                byId[shown.id] = shown
                firstSeenIds.append(shown.id)
            }
        }
        // Equal weights keep first-seen order; dictionary order changes between runs.
        return firstSeenIds.compactMap { byId[$0] }
            .enumerated()
            .sorted { a, b in a.element.weight != b.element.weight ? a.element.weight > b.element.weight : a.offset < b.offset }
            .map(\.element)
    }

    /// The section as Home shows it, or nil when it stays hidden.
    private static func visible(_ section: HomeSection, hideExplicit: Bool, showQuickPicks: Bool) -> HomeSection? {
        if case .homePageSection(let data, _) = section, isHiddenServerShelf(data.title) { return nil }
        let shown = hideExplicit ? section.with(items: section.items.filter { !$0.isExplicit }) : section
        if case .quickPicks = shown { return showQuickPicks ? shown : nil }
        return shown.items.isEmpty ? nil : shown
    }
}

extension YTItem {
    /// Explicit songs and albums; other items carry no such mark.
    var isExplicit: Bool {
        switch self {
        case .song(let song): song.isExplicit
        case .album(let album): album.isExplicit
        default: false
        }
    }
}
