//
//  YouTubeMusicLyricsProvider.swift
//  Trop
//

import Foundation
import SwiftyTube

/// YouTube Music's own lyrics, found by the song's id, so they can't be another song's.
struct YouTubeMusicLyricsProvider: LyricsProvider {
    static let providerId = "youtubemusic"
    let id = providerId
    let name = "YouTube Music"

    func fetch(query: LyricsQuery) async throws -> [LyricLine] {
        guard let videoId = query.videoId, !LocalSong.isLocal(videoId),
              let lyrics = try await InnerTubeClient.tropShared.youTubeMusicLyrics(videoId: videoId)
        else { throw LyricsError.notFound }
        let lines = lyrics.isSynced
            ? lyrics.lines.map { LyricLine(text: $0.text.isEmpty ? LyricLine.placeholder.text : $0.text, startTime: $0.start) }
            : LyricsText.plainLines(lyrics.text)
        guard !lines.isEmpty else { throw LyricsError.notFound }
        return lines
    }
}
