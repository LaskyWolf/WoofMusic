//
//  AnimatedCovers.swift
//  Trop
//

import CryptoKit
import Foundation
import UIKit

/// Finds and keeps the official animated covers of albums that have one.
@MainActor
final class AnimatedCovers {
    static let shared = AnimatedCovers()

    struct Files: Sendable {
        let video: URL
        /// The video's first frame.
        let poster: URL
    }

    /// Where an album's covers are. All nil when it has none.
    private struct Found: Codable {
        var square: URL?
        var squarePoster: URL?
        var tall: URL?
        var tallPoster: URL?
        var date = Date()
    }

    private static let folder = URL.cachesDirectory.appending(path: "AnimatedCovers", directoryHint: .isDirectory)
    private static let listFile = folder.appending(path: "found.json")
    private static let maxBytes = 300_000_000
    /// An album without an animated cover can get one later.
    private static let missLifetime: TimeInterval = 14 * 24 * 3600
    private static let maxPages = 3

    private var found: [String: Found]
    private var downloads: [String: Task<Files?, Never>] = [:]

    /// Not on cellular or in Low Data Mode: a cover is about 8 MB.
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.allowsExpensiveNetworkAccess = false
        configuration.allowsConstrainedNetworkAccess = false
        configuration.timeoutIntervalForRequest = 20
        return URLSession(configuration: configuration)
    }()

    private init() {
        found = (try? JSONDecoder().decode([String: Found].self, from: Data(contentsOf: Self.listFile))) ?? [:]
    }

    static var isOn: Bool {
        SettingsStore.shared.animatedCovers && !UIAccessibility.isReduceMotionEnabled
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    /// The saved cover, downloaded first if needed. Nil when there is none, or no Wi-Fi to get it.
    func files(for query: AnimatedCoverQuery, _ shape: AnimatedCoverShape) async -> Files? {
        guard Self.isOn else { return nil }
        let album = Self.key(for: query)
        let id = album + shape.rawValue
        if let running = downloads[id] { return await running.value }
        let task = Task { await load(query, shape, album: album, id: id) }
        downloads[id] = task
        let files = await task.value
        downloads[id] = nil
        return files
    }

    private func load(_ query: AnimatedCoverQuery, _ shape: AnimatedCoverShape, album: String, id: String) async -> Files? {
        let files = Files(video: Self.folder.appending(path: id + ".mp4"), poster: Self.folder.appending(path: id + ".jpg"))
        if FileManager.default.fileExists(atPath: files.video.path), FileManager.default.fileExists(atPath: files.poster.path) {
            // The least recently used covers are deleted first.
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: files.video.path)
            return files
        }
        do {
            let found = try await lookUp(query, album: album)
            guard let playlist = shape == .tall ? found.tall : found.square,
                  let poster = shape == .tall ? found.tallPoster : found.squarePoster,
                  let version = AnimatedCoverMatch.version(in: try await text(at: playlist), at: playlist),
                  let video = AnimatedCoverMatch.file(in: try await text(at: version), at: version) else { return nil }
            try await save(poster, to: files.poster)
            try await save(video, to: files.video)
            Self.deleteOldest()
            return files
        } catch {
            Log.player.info("ANIMATED_COVER failed: \(error.localizedDescription)")
            return nil
        }
    }

    private func lookUp(_ query: AnimatedCoverQuery, album: String) async throws -> Found {
        if let known = found[album], known.tall != nil || known.square != nil || -known.date.timeIntervalSinceNow < Self.missLifetime {
            return known
        }
        var result = Found()
        // The album search misses some albums that the search for one of their songs finds.
        search: for (name, kind) in [(query.album, "album"), (query.title, "song")] {
            guard let name else { continue }
            let pages = AnimatedCoverMatch.albumPages(in: try await data(at: Self.searchURL(query.artist, name, kind: kind)), for: query)
            for page in pages.prefix(Self.maxPages) {
                let page = try await text(at: page)
                result.square = AnimatedCoverMatch.video(in: page, .square)
                result.squarePoster = AnimatedCoverMatch.preview(in: page, .square)
                result.tall = AnimatedCoverMatch.video(in: page, .tall)
                result.tallPoster = AnimatedCoverMatch.preview(in: page, .tall)
                if result.square != nil || result.tall != nil { break search }
            }
        }
        found[album] = result
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(found).write(to: Self.listFile, options: .atomic)
        return result
    }

    private static func searchURL(_ artist: String, _ name: String, kind: String) -> URL {
        URL(string: "https://itunes.apple.com/search")!.appending(queryItems: [
            URLQueryItem(name: "term", value: "\(artist) \(name)"),
            URLQueryItem(name: "entity", value: kind),
            URLQueryItem(name: "limit", value: "10"),
            URLQueryItem(name: "country", value: Locale.current.region?.identifier ?? "US")
        ])
    }

    private func data(at url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        try Self.check(response)
        return data
    }

    private func text(at url: URL) async throws -> String { String(decoding: try await data(at: url), as: UTF8.self) }

    private func save(_ url: URL, to file: URL) async throws {
        let (temporary, response) = try await session.download(from: url)
        try Self.check(response)
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: temporary, to: file)
    }

    private static func check(_ response: URLResponse) throws {
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
    }

    private static func key(for query: AnimatedCoverQuery) -> String {
        let name = [query.artist, query.album ?? "", query.album == nil ? query.title ?? "" : ""]
            .map(AnimatedCoverMatch.plain).joined(separator: "|")
        return SHA256.hash(data: Data(name.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    private static func deleteOldest() {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        let videos = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? [])
            .filter { $0.pathExtension == "mp4" }
            .compactMap { url in (try? url.resourceValues(forKeys: keys)).map { (url, $0.contentModificationDate ?? .distantPast, $0.fileSize ?? 0) } }
            .sorted { $0.1 > $1.1 }
        var total = 0
        for (url, _, size) in videos {
            total += size
            guard total > maxBytes else { continue }
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: url.deletingPathExtension().appendingPathExtension("jpg"))
        }
    }
}

extension SongItem {
    /// Nil for a song from Files and for a video without an album, which have no official cover.
    var animatedCover: AnimatedCoverQuery? {
        guard !LocalSong.isLocal(videoId), album != nil || isVideo != true, let artist = artists.first?.name else { return nil }
        return AnimatedCoverQuery(artist: artist, album: album, title: title)
    }
}
