//
//  ReleaseMatch.swift
//  Trop
//

import Foundation

/// Links a played song to the release it belongs to.
struct ReleaseMatch {
    let artist: String
    let title: String
    let albumId: String

    /// A single's song has the release's title. An album's song names the album.
    func includes(artists: String, title songTitle: String, album: String?, albumId songAlbumId: String?) -> Bool {
        if songAlbumId == albumId { return true }
        let artistKey = SongTitle.key(artist)
        guard !artistKey.isEmpty, SongTitle.key(artists).contains(artistKey) else { return false }
        let releaseKey = SongTitle.key(SongTitle.display(title))
        return !releaseKey.isEmpty && [songTitle, album ?? ""].contains { SongTitle.key(SongTitle.display($0)) == releaseKey }
    }
}
