//
//  BlockList.swift
//  Trop
//

import Foundation
import Observation

/// Songs and artists never to play: left out of radios, suggestions and Home, and passed
/// over when the queue moves on. Tapping a blocked song still plays it. Each profile has its own.
@MainActor
@Observable
final class BlockList {
    static let shared = BlockList()

    struct Song: Codable, Hashable {
        let id: String
        let title: String
        let artist: String
    }

    struct Contents: Codable, Equatable {
        var songs: [Song] = []
        var artists: [YTArtist] = []

        func blocks(_ song: SongItem) -> Bool {
            songs.contains { $0.id == song.videoId } || song.artists.contains(where: blocks)
        }

        func blocks(_ artist: YTArtist) -> Bool {
            guard !artists.isEmpty else { return false }
            if let id = artist.id, artists.contains(where: { $0.id == id }) { return true }
            // Some rows carry every artist in one name: "A, B".
            let names = Set([Self.key(artist.name)] + artist.name.components(separatedBy: ",").map(Self.key))
            return artists.contains { names.contains(Self.key($0.name)) }
        }

        /// Not split on "&": "Simon & Garfunkel" is one artist.
        static func key(_ name: String) -> String {
            let name = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return name.hasSuffix(" - topic") ? String(name.dropLast(" - topic".count)) : name
        }
    }

    private static let storageKey = "blockList"

    private(set) var contents = Contents()

    private init() {
        reloadForActiveProfile()
    }

    func reloadForActiveProfile() {
        contents = ProfileStorage.defaults.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode(Contents.self, from: $0) } ?? Contents()
    }

    func blocks(_ song: SongItem) -> Bool { contents.blocks(song) }

    func blocks(_ item: YTItem) -> Bool {
        switch item {
        case .song(let song): contents.blocks(song)
        case .episode(let episode): contents.blocks(episode.toSongItem())
        case .artist(let artist): contents.blocks(YTArtist(name: artist.name, id: artist.browseId))
        default: false
        }
    }

    func block(_ song: SongItem) {
        contents.songs.insert(Song(id: song.videoId, title: song.title, artist: song.artistNamesDisplay), at: 0)
        save()
    }

    func block(_ artist: YTArtist) {
        contents.artists.insert(artist, at: 0)
        save()
    }

    func allowSong(_ id: String) {
        contents.songs.removeAll { $0.id == id }
        save()
    }

    /// Removes every entry that blocks `artist`.
    func allow(_ artist: YTArtist) {
        contents.artists.removeAll { Contents(artists: [$0]).blocks(artist) }
        save()
    }

    private func save() {
        ProfileStorage.defaults.set(try? JSONEncoder().encode(contents), forKey: Self.storageKey)
    }
}
