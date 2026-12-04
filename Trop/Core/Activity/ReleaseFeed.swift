//
//  ReleaseFeed.swift
//  Trop
//

import Foundation
import GRDB

/// New releases from the artists the user follows. YouTube Music's own bell
/// feed is not served to this client, so the list is read from each artist's
/// page: its albums and singles, tagged only with a year. Deezer's public API
/// supplies the exact day, matched by artist name and title; a release Deezer
/// can't date stays out, since a year can't tell January from last week.
enum ReleaseFeed {
    /// An entry's id is this and its album's id.
    nonisolated static let idPrefix = "release-"
    /// A guard against an endless list, far above what anyone follows; releases kept per artist.
    private static let artistLimit = 500
    private static let perArtist = 2
    private static let parallelism = 5
    /// Releases older than this leave the list.
    private static let windowDays = 60

    private struct Release {
        let item: ActivityItem
        let date: Date
    }

    /// Nil when nothing could be read (offline, signed out), as opposed to no new releases.
    static func items(seen: Set<String>) async -> [ActivityItem]? {
        let artistIds = await followedArtists()
        guard !artistIds.isEmpty else { return nil }

        var all: [Release] = []
        var anyRead = false
        // A few artists at a time, so the phone doesn't open dozens of connections at once
        // and Deezer's limit (about 50 requests every 5 seconds) holds.
        for start in stride(from: 0, to: artistIds.count, by: parallelism) {
            if Task.isCancelled { break }
            let chunk = Array(artistIds[start ..< min(start + parallelism, artistIds.count)])
            let results = await withTaskGroup(of: (Int, [Release]?).self) { group in
                for (index, id) in chunk.enumerated() {
                    group.addTask { (index, await releases(ofArtist: id, seen: seen)) }
                }
                var collected: [(Int, [Release]?)] = []
                for await result in group { collected.append(result) }
                return collected
            }
            anyRead = anyRead || results.contains { $0.1 != nil }
            all += results.sorted { $0.0 < $1.0 }.flatMap { $0.1 ?? [] }
        }
        guard anyRead else { return nil }
        // A collaboration shows on each artist's page: list it once.
        var ids: Set<String> = []
        return all.sorted { $0.date > $1.date }.map(\.item).filter { ids.insert($0.id).inserted }
    }

    /// Nil when the artist's page couldn't be read.
    private static func releases(ofArtist id: String, seen: Set<String>) async -> [Release]? {
        guard let data = try? await SignedInnerTube.post("browse", ["browseId": id]),
              let json = try? JSONSerialization.jsonObject(with: data) else { return nil }
        let header = ActivityJSON.nodes("musicImmersiveHeaderRenderer", in: json).first ?? ActivityJSON.nodes("musicVisualHeaderRenderer", in: json).first
        let artist = ActivityJSON.text(header?["title"])
        let thisYear = Calendar.current.component(.year, from: Date())
        // Last year too: a December release is still new in January.
        let years = [String(thisYear), String(thisYear - 1)]

        // This year's and last year's albums and singles, in page order.
        let candidates = ActivityJSON.nodes("musicCarouselShelfRenderer", in: json).flatMap { shelf in
            ActivityJSON.nodes("musicTwoRowItemRenderer", in: shelf["contents"]).compactMap { row -> (album: String, title: String, row: [String: Any])? in
                guard let album = ActivityJSON.first("browseId", in: row["navigationEndpoint"]) as? String,
                      album.hasPrefix("MPREb"),
                      let subtitle = ActivityJSON.text(row["subtitle"]),
                      years.contains(where: { subtitle.contains($0) }),
                      let title = ActivityJSON.text(row["title"]) else { return nil }
                return (album, title, row)
            }
        }
        // Most artists have nothing recent: Deezer is asked only when there is something to date.
        guard !candidates.isEmpty, let artist else { return [] }
        let dates = await DeezerDates.releaseDates(artist: artist)
        let oldest = Calendar.current.date(byAdding: .day, value: -windowDays, to: Date()) ?? .distantPast

        var found: [Release] = []
        // An album and a single often share a title: list it once.
        var titles: Set<String> = []
        for (album, title, row) in candidates {
            guard let date = dates[SongTitle.key(title)], date >= oldest,
                  titles.insert(SongTitle.key(title)).inserted else { continue }
            let itemId = idPrefix + album
            found.append(Release(
                item: ActivityItem(
                    id: itemId,
                    message: "\(artist): \(title)",
                    time: date.formatted(.relative(presentation: .named)),
                    thumbnail: ActivityJSON.lastThumbnail(ActivityJSON.first("thumbnails", in: row["thumbnailRenderer"]).map { ["thumbnails": $0] }),
                    route: .album(browseId: album),
                    release: ReleaseMatch(artist: artist, title: title, albumId: album),
                    isRead: seen.contains(itemId)
                ),
                date: date
            ))
            if found.count == perArtist { break }
        }
        return found
    }

    /// The followed artists the library sync saved; the account's list when the
    /// database has none yet (first launch, sync not run).
    private static func followedArtists() async -> [String] {
        let saved = (try? await DatabaseService.shared.read { db in
            try String.fetchAll(db, sql: "SELECT id FROM artist WHERE bookmarked_at IS NOT NULL AND is_podcast_channel = 0")
        }) ?? []
        let ids = saved.isEmpty ? (await LibraryPages.allArtists() ?? []).map(\.browseId) : saved
        return Array(ids.prefix(artistLimit))
    }
}

/// Release days from Deezer's public API, which needs no key. Only the artist's
/// name leaves the iPhone. Any failure (no exact name match, rate limit, offline)
/// gives no dates, and those releases stay out of the list.
enum DeezerDates {
    private struct Search: Decodable {
        struct Artist: Decodable {
            let id: Int
            let name: String
            let fans: Int?
            enum CodingKeys: String, CodingKey { case id, name, fans = "nb_fan" }
        }
        let data: [Artist]?
    }

    private struct Albums: Decodable {
        struct Album: Decodable {
            let title: String
            let releaseDate: String?
            enum CodingKeys: String, CodingKey { case title, releaseDate = "release_date" }
        }
        let data: [Album]?
    }

    /// Title key → release day.
    static func releaseDates(artist: String) async -> [String: Date] {
        guard var search = URLComponents(string: "https://api.deezer.com/search/artist") else { return [:] }
        search.queryItems = [URLQueryItem(name: "q", value: artist), URLQueryItem(name: "limit", value: "5")]
        guard let searchURL = search.url,
              let found: Search = await fetch(searchURL),
              // Only the same name, compared by `SongTitle.key` because YouTube pads some names with
              // invisible characters. Several artists can share it: the most followed is
              // almost always the right one.
              let match = found.data?.filter({ SongTitle.key($0.name) == SongTitle.key(artist) }).max(by: { ($0.fans ?? 0) < ($1.fans ?? 0) }),
              let albumsURL = URL(string: "https://api.deezer.com/artist/\(match.id)/albums?limit=100"),
              let albums: Albums = await fetch(albumsURL) else { return [:] }

        let day = DateFormatter()
        day.calendar = Calendar(identifier: .gregorian)
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        var dates: [String: Date] = [:]
        for album in albums.data ?? [] {
            guard let text = album.releaseDate, let date = day.date(from: text) else { continue }
            let title = SongTitle.key(album.title)
            dates[title] = dates[title].map { min($0, date) } ?? date
        }
        return dates
    }

    private static let gate = Gate()

    /// Spaces requests to stay under Deezer's limit of about 50 every 5 seconds;
    /// past it Deezer answers with an error and that artist would get no dates.
    private actor Gate {
        private var next = Date.distantPast

        func wait() async {
            let now = Date()
            let turn = max(now, next)
            next = turn.addingTimeInterval(0.12)
            if turn > now { try? await Task.sleep(for: .seconds(turn.timeIntervalSince(now))) }
        }
    }

    private static func fetch<T: Decodable>(_ url: URL) async -> T? {
        await gate.wait()
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
