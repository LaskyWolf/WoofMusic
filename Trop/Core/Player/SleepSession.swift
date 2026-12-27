//
//  SleepSession.swift
//  Trop
//

import Foundation

/// Calm music for falling asleep: a YouTube Music sleep playlist, shuffled, until the
/// sleep timer fades it out. Its plays aren't counted, so nights don't change the
/// history, the stats or the suggestions.
@MainActor
enum SleepSession {
    enum Failure: Error { case nothingFound }

    /// YouTube Music's search filter for its own playlists.
    private static let featuredPlaylists = "EgeKAQQoADgBagwQDhAKEAMQBRAJEAQ%3D"

    static func start(minutes: Int) async throws {
        let songs = try await songs()
        guard !Task.isCancelled else { throw CancellationError() }
        // A new queue ends a session, so the flag comes after it.
        PlaybackQueue.play(songs, isRadio: true, log: Log.player, context: "Sleep session")
        SettingsStore.shared.isSleeping = true
        SleepTimer.shared.start(minutes: minutes)
    }

    /// Stops the music and counts plays again.
    static func end() {
        SleepTimer.shared.cancel()
        PlayerController.shared.setPaused(true)
        SettingsStore.shared.isSleeping = false
    }

    /// One of the first sleep playlists, a different one most nights.
    private static func songs() async throws -> [SongItem] {
        let answer = try await InnerTubeClient.tropShared.search(
            query: "sleep", params: featuredPlaylists, client: .webRemix
        )
        let playlists = SearchParser.parseSearchResults(from: answer).flatMap(\.items).compactMap { item -> String? in
            if case .playlist(let playlist) = item { playlist.id } else { nil }
        }
        for id in playlists.prefix(8).shuffled().prefix(3) {
            guard let (_, rows) = try? await SyncBridge.playlistDetail.fetchPlaylistRows(playlistId: id) else { continue }
            let songs = rows.compactMap { row in
                (row["musicResponsiveListItemRenderer"] as? [String: Any]).flatMap(SongItem.from)
            }.filter(\.isAvailable)
            if !songs.isEmpty { return songs.shuffled() }
        }
        throw Failure.nothingFound
    }
}
