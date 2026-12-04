//
//  LocalSong.swift
//  Trop
//

import Foundation

/// Songs added from Files. YouTube doesn't know them, so their id must never be sent to it.
enum LocalSong {
    static let prefix = "local-"

    nonisolated static func isLocal(_ videoId: String) -> Bool { videoId.hasPrefix(prefix) }

    struct NotOnYouTube: LocalizedError {
        var errorDescription: String? { "This song was added from Files, so it isn't on YouTube Music." }
    }
}
