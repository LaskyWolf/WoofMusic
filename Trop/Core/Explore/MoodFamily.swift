//
//  MoodFamily.swift
//  Trop
//
//  The families that group genres (Pop, Hip-Hop...) so a family's genres
//  share a color and one chip in Explore.
//

import Foundation

/// Genres that share a family (Hip-Hop, Brazilian Hip-Hop...) share a color.
/// A family with two or more genres becomes one chip in Explore; its genres
/// show as cards under the chips.
enum MoodFamily {
    struct Entry: Identifiable {
        enum Kind {
            case group(family: String, members: [MoodItem])
            case mood(MoodItem)
        }
        let id: String
        let kind: Kind

        var title: String {
            switch kind {
            case .group(let family, _): family
            case .mood(let mood): mood.title
            }
        }
    }

    private static let families: [(name: String, words: [String])] = [
        ("Hip-Hop", ["hip-hop", "hip hop", "rap", "trap"]),
        ("Metal", ["metal"]),
        ("Rock", ["rock", "punk", "grunge"]),
        ("R&B & Soul", ["r&b", "soul"]),
        ("Dance & Electronic", ["dance", "electronic", "edm", "house", "techno"]),
        ("Latin", ["latin", "reggaeton", "salsa", "bachata"]),
        ("Reggae", ["reggae", "dancehall"]),
        ("Jazz & Blues", ["jazz", "blues"]),
        ("Classical", ["classical"]),
        ("Country & Folk", ["country", "folk", "bluegrass"]),
        ("Pop", ["pop"])
    ]

    static var names: [String] { families.map(\.name) }

    static func family(of title: String) -> String? {
        let title = title.lowercased()
        return families.first { $0.words.contains { title.contains($0) } }?.name
    }

    /// The genre that is the family itself ("Pop" in Pop), when YouTube lists one.
    static func base(of family: String, in members: [MoodItem]) -> MoodItem? {
        members.first { $0.title.lowercased() == family.lowercased() }
    }

    /// The family's genres other than the family itself.
    static func subgenres(of family: String, in moods: [MoodItem]) -> [MoodItem] {
        let members = moods.filter { Self.family(of: $0.title) == family }
        let base = base(of: family, in: members)
        return members.filter { $0.id != base?.id }
    }

    /// Families with two or more genres become one chip. Everything else keeps its place.
    static func entries(for moods: [MoodItem]) -> [Entry] {
        var members: [String: [MoodItem]] = [:]
        for mood in moods { if let f = family(of: mood.title) { members[f, default: []].append(mood) } }
        var seen = Set<String>()
        var result: [Entry] = []
        for mood in moods {
            guard let f = family(of: mood.title), let group = members[f], group.count > 1 else {
                result.append(Entry(id: "mood-\(mood.id)", kind: .mood(mood)))
                continue
            }
            if seen.insert(f).inserted {
                result.append(Entry(id: "group-\(f)", kind: .group(family: f, members: group)))
            }
        }
        return result
    }
}
