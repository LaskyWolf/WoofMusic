//
//  ForYou.swift
//  Trop
//

import Foundation

/// Explore's For You page: songs picked from what was played and liked on this iPhone.
@MainActor
enum ForYou {
    /// Stands among Explore's genres, first in the row.
    static let mood = MoodItem(title: "For You", params: "woof.forYou")

    private static let recentDays = 30.0
    private static let shelfSize = 20
    private static let seedCount = 3
    /// Songs played more than nearly all others, left out of the suggestions.
    private static let knownSongs = 500

    static func sections() async -> [ExploreSection] {
        let db = DatabaseService.shared
        let now = Date()
        let monthAgo = now.addingTimeInterval(-recentDays * 86_400)
        let recent = ((try? await db.fetchTopSongs(limit: shelfSize, from: monthAgo, to: now)) ?? []).toSongItems()
        let liked = ((try? await db.fetchLikedSongs()) ?? []).toSongItems()
        let forgotten = ((try? await db.fetchForgottenFavorites(days: 60, limit: shelfSize)) ?? []).toSongItems()
        let known = ((try? await db.fetchTopSongs(limit: knownSongs)) ?? []).map(\.id)

        var sections = [shelf("On Repeat".localized, recent)]
        sections += await suggestions(from: seeds(in: recent + liked.shuffled()), known: Set(known + liked.map(\.videoId)))
        sections.append(shelf("Forgotten Favorites".localized, forgotten))
        return sections.filter { !$0.items.isEmpty }
    }

    /// The first songs by different artists, so one artist doesn't fill the page.
    static func seeds(in songs: [SongItem], count: Int = seedCount) -> [SongItem] {
        var artists = Set<String>()
        let varied = songs.filter { song in
            !LocalSong.isLocal(song.videoId) && artists.insert(song.artists.first?.name.lowercased() ?? song.videoId).inserted
        }
        return Array(varied.prefix(count))
    }

    /// One shelf per seed with songs from its radio that are new here. Each song shows once.
    private static func suggestions(from seeds: [SongItem], known: Set<String>) async -> [ExploreSection] {
        var seen = known
        var sections: [ExploreSection] = []
        for seed in seeds {
            guard let radio = try? await PersonalizationService.shared.fetchRadio(
                videoId: seed.videoId, options: RadioOptions(limit: 50), includeAutomix: false
            ) else { continue }
            let new = radio.songs.filter { $0.isAvailable && !seen.contains($0.videoId) }.prefix(shelfSize)
            seen.formUnion(new.map(\.videoId))
            sections.append(shelf(String(format: "Because you played %@".localized, seed.title), Array(new)))
        }
        return sections
    }

    private static func shelf(_ title: String, _ songs: [SongItem]) -> ExploreSection {
        ExploreSection(title: title, kind: .rows, items: songs.map(YTItem.song), moods: [])
    }
}
