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

        /// Shown as song rows. Music videos are songs too, but a shelf of them shows cards.
        var isSongsOnly: Bool {
            !items.isEmpty && !items.areAllVideos && items.allSatisfy {
                if case .song = $0 { true } else { false }
            }
        }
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
