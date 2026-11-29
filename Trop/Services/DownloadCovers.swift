//
//  DownloadCovers.swift
//  Trop
//

import AVFoundation
import Observation
import UIKit

/// The covers of downloaded songs, saved beside them so they show offline.
@MainActor
@Observable
final class DownloadCovers {
    static let shared = DownloadCovers()

    struct Song: Sendable {
        let id: String
        let file: String
        let thumbnailUrl: String?
    }

    /// Songs with a saved cover.
    private(set) var ids: Set<String> = []

    @ObservationIgnored private var folder = ProfileStorage.downloadsDirectory
    @ObservationIgnored private var fillTask: Task<Void, Never>?
    /// Songs with no cover anywhere. They're tried again when the app next launches.
    @ObservationIgnored private var withoutCover: Set<String> = []

    /// Sharp enough for a card. The player uses the larger picture inside the song file.
    nonisolated private static let maxSide: CGFloat = 720

    private init() {}

    func fileURL(for videoId: String?) -> URL? {
        guard let videoId, ids.contains(videoId) else { return nil }
        return Self.file(videoId, in: folder)
    }

    /// Where a song's cover comes from: its saved cover, its own address, then YouTube's.
    func address(for videoId: String?, url: String?) -> String? {
        if let saved = fileURL(for: videoId) { return saved.absoluteString }
        if let url, !url.isEmpty { return url }
        guard let videoId, !LocalSong.isLocal(videoId) else { return nil }
        return ArtworkURLs.fallback(for: videoId)
    }

    /// Shows the covers saved with these downloads, then looks for the missing ones.
    func load(for songs: [Song], in downloads: URL) {
        fillTask?.cancel()
        let covers = downloads.appending(path: ".covers", directoryHint: .isDirectory)
        if folder != covers {
            folder = covers
            ids = []
            withoutCover = []
        }
        fillTask = Task {
            let saved = await Task.detached(priority: .utility) {
                try? FileManager.default.createDirectory(at: covers, withIntermediateDirectories: true)
                let names = (try? FileManager.default.contentsOfDirectory(atPath: covers.path)) ?? []
                return Set(names.map { ($0 as NSString).deletingPathExtension })
            }.value
            guard !Task.isCancelled else { return }
            let current = saved.intersection(songs.map(\.id))
            if ids != current { ids = current }

            for song in songs where !ids.contains(song.id) && !withoutCover.contains(song.id) {
                let file = downloads.appending(path: song.file)
                var image = await Self.embeddedImage(in: file)
                if image == nil, LocalSong.isLocal(song.id) { image = await SongFiles.picture(in: file) }
                if image == nil { image = await Self.remoteImage(for: song.id, thumbnailUrl: song.thumbnailUrl) }
                guard !Task.isCancelled else { return }
                guard let image else {
                    if !Connectivity.shared.isOffline { withoutCover.insert(song.id) }
                    continue
                }
                let cover = Self.file(song.id, in: covers)
                let isSaved = await Task.detached(priority: .utility) { Self.save(image, to: cover) }.value
                guard !Task.isCancelled else { return }
                // Deleted while its cover was loading.
                guard DownloadManager.shared.downloadedIds.contains(song.id) else {
                    try? FileManager.default.removeItem(at: cover)
                    continue
                }
                if isSaved { ids.insert(song.id) }
            }
        }
    }

    func remove(_ videoId: String) {
        ids.remove(videoId)
        withoutCover.remove(videoId)
        try? FileManager.default.removeItem(at: Self.file(videoId, in: folder))
    }

    func removeAll() {
        fillTask?.cancel()
        ids = []
        withoutCover = []
        guard folder.lastPathComponent == ".covers" else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    /// The picture inside an audio file.
    nonisolated static func embeddedImage(in file: URL) async -> UIImage? {
        guard let metadata = try? await AVURLAsset(url: file).load(.metadata) else { return nil }
        for item in metadata {
            if let data = try? await item.load(.dataValue), let image = UIImage(data: data) { return image }
        }
        return nil
    }

    /// The best cover that loads. A song's own address can be dead, and
    /// YouTube doesn't make every size for every video.
    static func remoteImage(for videoId: String, thumbnailUrl: String?) async -> UIImage? {
        for url in remoteURLs(for: videoId, thumbnailUrl: thumbnailUrl) {
            if Task.isCancelled || Connectivity.shared.isOffline { return nil }
            if let image = try? await ArtworkLoader.image(for: url) { return image }
        }
        return nil
    }

    /// Where a cover can come from, best first.
    nonisolated static func remoteURLs(for videoId: String, thumbnailUrl: String?) -> [URL] {
        let upgraded = ArtworkURLs.highRes(thumbnailUrl)
        var addresses = [ArtworkURLs.maxResVariant(upgraded), ArtworkURLs.sdVariant(upgraded), upgraded, thumbnailUrl]
        if !LocalSong.isLocal(videoId) { addresses.append(ArtworkURLs.fallback(for: videoId)) }
        var seen = Set<String>()
        return addresses.compactMap { $0 }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
            .compactMap(URL.init(string:))
    }

    nonisolated private static func file(_ videoId: String, in folder: URL) -> URL {
        folder.appending(path: "\(videoId).jpg")
    }

    nonisolated private static func save(_ picture: UIImage, to file: URL) -> Bool {
        // A video's picture is wide, and can have black bars.
        let image = picture.size.width == picture.size.height ? picture : picture.centerCroppedSquare()
        let scale = min(1, maxSide / max(image.size.width, image.size.height, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        guard let data = (image.preparingThumbnail(of: size) ?? image).jpegData(compressionQuality: 0.85) else { return false }
        return (try? data.write(to: file, options: .atomic)) != nil
    }
}

/// Songs added from Files. YouTube doesn't know them, so their id must never be sent to it.
enum LocalSong {
    static let prefix = "local-"

    nonisolated static func isLocal(_ videoId: String) -> Bool { videoId.hasPrefix(prefix) }

    struct NotOnYouTube: LocalizedError {
        var errorDescription: String? { "This song was added from Files, so it isn't on YouTube Music." }
    }
}
