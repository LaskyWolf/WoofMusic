//
//  PodcastDetailViewModel.swift
//  Trop
//
//  Loads the podcast page for PodcastDetailView.
//

import SwiftUI

@MainActor
@Observable
final class PodcastDetailViewModel {
    let browseId: String
    var podcast: PodcastDetailInfo?
    var isLoading = true
    var error: Error?
    var isSubscribed = false

    private let innerTube = InnerTubeClient.tropShared

    init(browseId: String) {
        self.browseId = browseId
    }

    func load() async {
        isLoading = true
        error = nil

        do {
            let json = try await innerTube.browse(browseId: browseId)
            let parsed = PodcastPageParser.parsePodcastDetail(from: json, browseId: browseId)
            Log.podcastDetail.debug("title=\(parsed.title) author=\(parsed.author ?? "nil") episodes=\(parsed.episodes.count)")
            podcast = parsed
            isLoading = false
            await refreshSubscribedState()
            // Seed from the remote subscribed state when nothing is stored locally yet.
            if parsed.isSubscribed {
                let local: PodcastEntity? = try? await DatabaseService.shared.fetchOne(PodcastEntity.self, key: browseId)
                if local?.subscribedAt == nil {
                    isSubscribed = true
                }
            }

            let fresh = await EpisodePlaybackStore.shared.syncKnownEpisodes(
                parsed.episodes, podcastId: browseId, podcastName: parsed.title
            )
            if SettingsStore.shared.autoDownloadNewEpisodes, !fresh.isEmpty {
                // Not tied to the view: the episodes are already marked as known,
                // so leaving the page must not cancel the rest of the downloads.
                let songs = fresh.prefix(10).map { $0.toSongItem() }
                Task {
                    for song in songs {
                        await DownloadManager.shared.download(song: song)
                    }
                }
            }
        } catch {
            // Leaving the page cancels the load: keep isLoading so the next appear retries.
            if error.isCancellation { return }
            self.error = error
            isLoading = false
        }
    }

    func refreshSubscribedState() async {
        let entity = try? await DatabaseService.shared.fetchOne(PodcastEntity.self, key: browseId)
        isSubscribed = entity?.subscribedAt != nil
    }

    func toggleSubscribe() async {
        guard let podcast else { return }
        let currentlySubscribed = isSubscribed
        isSubscribed = !currentlySubscribed
        do {
            if currentlySubscribed {
                try await SyncBridge.mutations.unsubscribePodcast(browseId: browseId)
            } else {
                try await SyncBridge.mutations.subscribePodcast(
                    browseId: browseId,
                    name: podcast.title,
                    thumbnailUrl: podcast.thumbnailUrl
                )
            }
        } catch {
            Log.podcastDetail.error("Toggle subscribe failed: \(error)")
        }
        await refreshSubscribedState()
    }
}
