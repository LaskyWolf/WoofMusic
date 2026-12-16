//
//  DownloadManager.swift
//  Trop
//
//  Created by 686udjie on 19/07/2026.
//

import AVFoundation
import Combine
import Foundation
import GRDB
import Network
import Nuke
import SwiftUI
import UIKit
import ffmpegkit

@MainActor
final class DownloadManager: ObservableObject {
    static let shared = DownloadManager()

    @Published private(set) var downloads: [String: DownloadState] = [:]
    @Published private(set) var tracks: [DownloadedTrackEntity] = []
    /// Saved songs, for the badges: each one listens for its own id.
    @Published private(set) var downloadedIds: Set<String> = []
    /// The songs of the current download run, finished ones included.
    @Published private var batchIds: Set<String> = []
    @Published private(set) var persistedDownloadCount = 0
    @Published private(set) var isLoaded = false

    nonisolated private static let minimumAudioBytes = 8_192
    private static let maxConcurrentDownloads = 3

    private let fileManager = FileManager.default
    private let pathMonitor = NWPathMonitor()
    private var currentPath: NWPath?
    private var isReloading = false
    /// The current run of each download. `delete` drops the entry, so a run
    /// whose token is gone or replaced stops at its next check.
    private var downloadTokens: [String: UUID] = [:]
    private var lastReportedProgress: [String: Double] = [:]
    private var activeFFmpegSessions: [String: FFmpegSession] = [:]
    private var runningDownloadCount = 0
    /// Downloads waiting for a free slot, in arrival order.
    private var downloadWaiters: [(videoId: String, continuation: CheckedContinuation<Bool, Never>)] = []
    /// The songs whose download failed, for Try Again.
    private var failedSongs: [String: SongItem] = [:]

    private var tracksById: [String: DownloadedTrackEntity] = [:]

    private var downloadsDir: URL { ProfileStorage.downloadsDirectory }

    private init() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor [weak self] in
                self?.currentPath = path
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "com.trop.network"))

        NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.reload()
            }
        }

        Task { await reload() }
    }

    private var isOnWiFi: Bool {
        // Until the first path update arrives, don't block downloads.
        guard let currentPath else { return true }
        return currentPath.usesInterfaceType(.wifi) == true
            || currentPath.usesInterfaceType(.wiredEthernet) == true
    }

    // MARK: - Paths

    func fileURL(for song: SongItem) async -> URL {
        await displayDestinationURL(
            title: song.title,
            artist: song.artists.map(\.name).joined(separator: ", "),
            videoId: song.videoId
        )
    }

    func displayDestinationURL(title: String, artist: String, videoId: String) async -> URL {
        ensureDirectories()
        let stem = DownloadFiles.stem(title: title, artist: artist, videoId: videoId)
        return downloadsDir.appendingPathComponent("\(stem) [\(videoId)].m4a")
    }

    /// AAC transcode bitrate for the download quality preference.
    nonisolated static func transcodeBitrate(for quality: DownloadQuality) -> Int {
        switch quality {
        case .auto, .high: return 192_000
        case .standard: return 96_000
        }
    }

    @discardableResult
    func ensureDirectories() -> Bool {
        try? fileManager.createDirectory(at: downloadsDir, withIntermediateDirectories: true)
        // Re-downloadable audio: keep it out of iCloud/device backups.
        var dir = downloadsDir
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        return true
    }

    private func resolvedURL(for track: DownloadedTrackEntity) -> URL? {
        Self.resolvedURL(forStoredPath: track.localPath, in: downloadsDir)
    }

    nonisolated static func resolvedURL(forStoredPath stored: String, in downloadsDir: URL) -> URL? {
        let fileManager = FileManager.default
        let url: URL
        if stored.hasPrefix("/") {
            url = URL(fileURLWithPath: stored)
        } else {
            url = downloadsDir.appendingPathComponent(stored)
        }
        if fileManager.fileExists(atPath: url.path) { return url }

        let fileName = (stored as NSString).lastPathComponent
        if !fileName.isEmpty {
            let byName = downloadsDir.appendingPathComponent(fileName)
            if fileManager.fileExists(atPath: byName.path) { return byName }
        }

        return nil
    }

    private func storedPath(for url: URL) -> String {
        url.lastPathComponent
    }

    // MARK: - Reload / reconciliation

    /// Rebuilds the library from the database and the Downloads directory.
    /// Orphaned files are adopted, rows whose files vanished are dropped and
    /// stale absolute paths are rewritten relative to the current container.
    func reload() async {
        guard !isReloading else { return }
        isReloading = true
        defer { isReloading = false }

        ensureDirectories()
        let before = tracksById
        let dir = downloadsDir
        let databaseTracks = await fetchAllFromDatabase()
        // Directory scan and per-file checks run off the main actor.
        let plan = await Task.detached(priority: .utility) {
            Self.reconcile(databaseTracks, in: dir)
        }.value

        let orphans = await adoptedEntities(for: plan.orphans)
        var rebuilt = plan.kept.merging(orphans.map { ($0.id, $0) }) { _, adopted in adopted }
        let missing = plan.missing
        await persistReconciliation(missing: missing, pathFixes: plan.pathFixes, orphans: orphans)
        keepConcurrentChanges(in: &rebuilt, since: before)

        for track in missing where rebuilt[track.id] == nil { DownloadCovers.shared.remove(track.id) }
        apply(rebuilt)
        isLoaded = true
        loadCovers()
    }

    /// Library rows for the orphaned files, adopted one at a time in scan order.
    private func adoptedEntities(for orphans: [ReconcilePlan.Orphan]) async -> [DownloadedTrackEntity] {
        var entities: [DownloadedTrackEntity] = []
        for orphan in orphans {
            entities.append(await adoptedEntity(for: orphan))
        }
        return entities
    }

    /// Keeps downloads registered or deleted while a reload was suspended:
    /// `before` is the library when the reload started.
    private func keepConcurrentChanges(
        in rebuilt: inout [String: DownloadedTrackEntity], since before: [String: DownloadedTrackEntity]
    ) {
        for (id, track) in tracksById where before[id] != track {
            rebuilt[id] = track
        }
        for id in before.keys where tracksById[id] == nil {
            rebuilt.removeValue(forKey: id)
        }
    }

    /// A library row for a file found in Downloads without one.
    private func adoptedEntity(for orphan: ReconcilePlan.Orphan) async -> DownloadedTrackEntity {
        let metadata = await songMetadata(for: orphan.videoId)
        Log.downloadManager.notice("Recovered orphaned download \(orphan.videoId) from \(orphan.url.lastPathComponent)")
        return DownloadedTrackEntity(
            id: orphan.videoId,
            title: metadata?.title ?? DownloadFiles.displayTitle(fromFileName: orphan.url.lastPathComponent),
            artist: metadata?.artistName ?? "",
            duration: metadata?.duration ?? 0,
            thumbnailUrl: metadata?.thumbnailUrl,
            localPath: storedPath(for: orphan.url),
            downloadedAt: orphan.modified ?? Date()
        )
    }

    /// Writes what a reload found: vanished rows deleted, moved paths fixed, orphans added.
    private func persistReconciliation(
        missing: [DownloadedTrackEntity],
        pathFixes: [DownloadedTrackEntity],
        orphans: [DownloadedTrackEntity]
    ) async {
        guard !missing.isEmpty || !pathFixes.isEmpty || !orphans.isEmpty else { return }
        try? await DatabaseService.shared.write { db in
            for track in missing {
                _ = try track.delete(db)
            }
            // UPDATE, not save: a row deleted meanwhile must stay deleted.
            for track in pathFixes {
                try db.execute(
                    sql: "UPDATE downloaded_track SET local_path = ? WHERE id = ?",
                    arguments: [track.localPath, track.id]
                )
            }
            for track in orphans {
                try track.insert(db, onConflict: .replace)
            }
        }
    }

    /// Matches database rows to files in `downloadsDir`. Touches only the
    /// file system, so it can run off the main actor.
    nonisolated static func reconcile(
        _ databaseTracks: [DownloadedTrackEntity],
        in downloadsDir: URL
    ) -> ReconcilePlan {
        let scanned = scanDownloadedFiles(in: downloadsDir)
        var plan = ReconcilePlan()

        for track in databaseTracks {
            guard let url = resolvedURL(forStoredPath: track.localPath, in: downloadsDir)
                ?? scanned[track.id] else {
                plan.missing.append(track)
                continue
            }
            var fixed = track
            fixed.localPath = url.lastPathComponent
            if fixed.localPath != track.localPath {
                plan.pathFixes.append(fixed)
            }
            plan.kept[fixed.id] = fixed
        }

        for (videoId, url) in scanned where plan.kept[videoId] == nil {
            let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate
            plan.orphans.append(ReconcilePlan.Orphan(videoId: videoId, url: url, modified: modified))
        }
        return plan
    }

    private func loadCovers() {
        let songs = tracks.map { DownloadCovers.Song(id: $0.id, file: $0.localPath, thumbnailUrl: $0.thumbnailUrl) }
        DownloadCovers.shared.load(for: songs, in: downloadsDir)
    }

    private func apply(_ newTracks: [String: DownloadedTrackEntity]) {
        tracksById = newTracks
        let sorted = newTracks.values.sorted { $0.downloadedAt > $1.downloadedAt }
        if tracks != sorted { tracks = sorted }
        if persistedDownloadCount != newTracks.count { persistedDownloadCount = newTracks.count }
        let ids = Set(newTracks.keys)
        if downloadedIds != ids { downloadedIds = ids }
    }

    nonisolated static func scanDownloadedFiles(in downloadsDir: URL) -> [String: URL] {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: downloadsDir,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else { return [:] }

        var found: [String: URL] = [:]
        var dates: [String: Date] = [:]

        for url in urls {
            let values = try? url.resourceValues(forKeys: Set(keys))
            guard (values?.fileSize ?? 0) >= Self.minimumAudioBytes else { continue }
            guard let videoId = DownloadFiles.videoId(from: url.lastPathComponent),
                  url.pathExtension.lowercased() == "m4a" || LocalSong.isLocal(videoId) else { continue }
            let modified = values?.contentModificationDate ?? .distantPast
            if let existingDate = dates[videoId], existingDate >= modified { continue }
            found[videoId] = url
            dates[videoId] = modified
        }
        return found
    }

    private func songMetadata(for videoId: String) async -> SongEntity? {
        try? await DatabaseService.shared.fetchOne(SongEntity.self, key: videoId)
    }
}

// MARK: - Download

extension DownloadManager {

    /// A whole page's songs: all of them count in the same run, and the
    /// download slots decide how many run at once.
    func download(songs: [SongItem]) {
        let songs = songs.filter { $0.isAvailable && !LocalSong.isLocal($0.videoId) }
        joinBatch(songs.map(\.videoId))
        for song in songs {
            Task { await download(song: song) }
        }
    }

    /// A download started with nothing running begins a new run.
    var hasActiveDownloads: Bool { Self.hasActive(downloads) }

    nonisolated static func hasActive(_ downloads: [String: DownloadState]) -> Bool {
        downloads.values.contains(where: \.isDownloading)
    }

    /// Shows the downloads of the profile that just became active.
    func reloadForActiveProfile() async {
        while isReloading { try? await Task.sleep(for: .milliseconds(50)) }
        downloads.removeAll()
        lastReportedProgress.removeAll()
        batchIds = []
        apply([:])
        await reload()
    }

    /// Ends what is running: the next profile has its own downloads folder.
    func cancelAllForProfileChange() {
        cancelAllActiveDownloads()
    }

    private func joinBatch(_ ids: [String]) {
        if !hasActiveDownloads { batchIds = [] }
        batchIds.formUnion(ids)
    }

    /// Nil when no run of several songs is on, or its result was closed.
    var batchProgress: DownloadBatch? {
        DownloadBatch(ids: batchIds, downloads: downloads)
    }

    func clearFinishedBatch() {
        batchIds = []
    }

    func download(song: SongItem) async {
        guard song.isAvailable, !LocalSong.isLocal(song.videoId) else { return }
        let videoId = song.videoId
        if case .downloading = downloads[videoId] {
            Log.downloadManager.debug("Download already in progress for \(videoId)")
            return
        }
        if !batchIds.contains(videoId) { joinBatch([videoId]) }
        failedSongs.removeValue(forKey: videoId)
        // Claim the id before the first suspension so a second call stops at the guard above.
        let token = UUID()
        downloadTokens[videoId] = token
        defer { if downloadTokens[videoId] == token { downloadTokens.removeValue(forKey: videoId) } }
        lastReportedProgress.removeValue(forKey: videoId)
        downloads[videoId] = .downloading(0)

        guard await mayStart(song) else { return }

        // Queued downloads stay at progress 0 until a slot frees up.
        // False when cancelled while queued; delete already reset the state.
        guard await acquireDownloadSlot(for: videoId) else { return }
        defer { releaseDownloadSlot() }
        guard downloadTokens[videoId] == token else { return }
        await transfer(song, token: token)
    }

    /// False when the song is already saved (and marked done) or Wi-Fi Only blocks it.
    private func mayStart(_ song: SongItem) async -> Bool {
        if await completeIfSaved(song) { return false }
        if SettingsStore.shared.wifiOnlyDownloads, !isOnWiFi {
            downloads[song.videoId] = .failed("Wi-Fi Only is enabled and you are not on Wi-Fi.")
            failedSongs[song.videoId] = song
            return false
        }
        return true
    }

    /// Fetches the audio and registers the file, finishing in the background if the app is left.
    private func transfer(_ song: SongItem, token: UUID) async {
        let videoId = song.videoId
        var bgTask: UIBackgroundTaskIdentifier = .invalid
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "trop-download-\(videoId)") {
            UIApplication.shared.endBackgroundTask(bgTask)
            bgTask = .invalid
        }
        defer {
            if bgTask != .invalid { UIApplication.shared.endBackgroundTask(bgTask) }
        }

        let artist = song.artists.map(\.name).joined(separator: ", ")
        let downloadStart = CFAbsoluteTimeGetCurrent()
        Log.downloadManager.debug("Starting download: \(artist) - \(song.title) (\(videoId))")

        setProgress(0.02, for: videoId)

        let fileURL = await fileURL(for: song)
        do {
            try await fetchAudio(for: song, artist: artist, to: fileURL, token: token)
            let entity = DownloadedTrackEntity(
                id: videoId,
                title: song.title,
                artist: artist,
                duration: song.duration,
                thumbnailUrl: song.thumbnailUrl,
                localPath: storedPath(for: fileURL),
                downloadedAt: Date()
            )
            await register(entity)

            downloads[videoId] = .completed
            lastReportedProgress.removeValue(forKey: videoId)
            // One tap when the last download of a batch ends, not one per song.
            if !hasActiveDownloads { Haptics.success() }
            let totalElapsed = CFAbsoluteTimeGetCurrent() - downloadStart
            Log.downloadManager.debug("DONE \(String(format: "%.1f", totalElapsed))s total: \(artist) - \(song.title)")
        } catch {
            failed(error, videoId: videoId, fileURL: fileURL, token: token)
            if case .failed = downloads[videoId] { failedSongs[videoId] = song }
        }
    }

    /// True when the song's file is already in Downloads: it's marked done, and registered if it wasn't.
    private func completeIfSaved(_ song: SongItem) async -> Bool {
        guard let existing = await localURL(for: song.videoId),
              let size = try? existing.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size >= Self.minimumAudioBytes else { return false }
        downloads[song.videoId] = .completed
        if tracksById[song.videoId] == nil {
            await adoptExistingFile(at: existing, song: song)
        }
        return true
    }

    /// Resolves the stream, downloads it and writes the finished `.m4a` with its tags to `fileURL`.
    /// Throws `CancellationError` when the download was deleted or restarted meanwhile.
    private func fetchAudio(for song: SongItem, artist: String, to fileURL: URL, token: UUID) async throws {
        let videoId = song.videoId
        if fileManager.fileExists(atPath: fileURL.path) {
            try? fileManager.removeItem(at: fileURL)
        }

        async let artworkData = prefetchArtwork(for: song)

        setProgress(0.05, for: videoId)
        let resolveStart = CFAbsoluteTimeGetCurrent()
        let result = try await PlaybackManager.shared.resolve(
            videoId: videoId,
            forDownload: true
        )
        let resolveElapsed = CFAbsoluteTimeGetCurrent() - resolveStart
        // Deleted while resolving: stop before writing the file.
        if downloadTokens[videoId] != token { throw CancellationError() }
        let streamURL = result.streamUrl
        let isAACStream = result.mimeType.lowercased().contains("mp4a")
            || result.mimeType.lowercased().contains("aac")
        Log.downloadManager.debug("RESOLVE \(String(format: "%.1f", resolveElapsed))s codec=\(result.mimeType) isAAC=\(isAACStream)")

        guard let url = URL(string: streamURL) else {
            throw DownloadError.invalidStreamURL
        }

        let tempDownload = fileManager.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).\(isAACStream ? "m4a" : "webm")")
        defer { try? fileManager.removeItem(at: tempDownload) }
        let dlStart = CFAbsoluteTimeGetCurrent()
        try await downloadToFile(
            from: url,
            to: tempDownload,
            videoId: videoId
        )
        let dlElapsed = CFAbsoluteTimeGetCurrent() - dlStart
        let dlSize = (try? tempDownload.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        Log.downloadManager.debug("DOWNLOAD \(String(format: "%.1f", dlElapsed))s \(dlSize / 1024)KB")

        let artwork = await artworkData

        ensureDirectories()
        setProgress(0.88, for: videoId)
        let ffmpegStart = CFAbsoluteTimeGetCurrent()
        let tags = Tags(title: song.title, artist: artist, artwork: artwork, videoId: videoId, duration: song.duration)
        if isAACStream {
            try await saveAAC(tempDownload, to: fileURL, tags: tags)
        } else {
            try await transcodeOpus(tempDownload, to: fileURL, tags: tags)
        }
        Log.downloadManager.debug("FFMPEG \(Self.seconds(since: ffmpegStart))s")

        if downloadTokens[videoId] != token { throw CancellationError() }
    }

    /// What goes into the saved file's metadata, and the length to check it against.
    private struct Tags {
        var title: String
        var artist: String
        var artwork: Data?
        var videoId: String
        var duration: Int
    }

    /// AVFoundation opens AAC/MP4: validate, add the metadata, then move it into place.
    private func saveAAC(_ download: URL, to fileURL: URL, tags: Tags) async throws {
        let validateStart = CFAbsoluteTimeGetCurrent()
        try await validateDownloadedFile(at: download, expectedDuration: tags.duration)
        Log.downloadManager.debug("VALIDATE \(Self.seconds(since: validateStart))s")
        Log.downloadManager.debug("FFMPEG remux (AAC passthrough)...")
        try await attachMetadata(
            to: download, title: tags.title, artist: tags.artist, artworkData: tags.artwork, videoId: tags.videoId
        )
        // A superseded run may have left its copy here.
        try? fileManager.removeItem(at: fileURL)
        try fileManager.moveItem(at: download, to: fileURL)
    }

    /// AVFoundation can't read WebM/Opus: transcode to .m4a first, then validate the result.
    private func transcodeOpus(_ download: URL, to fileURL: URL, tags: Tags) async throws {
        Log.downloadManager.debug("FFMPEG transcode (Opus -> AAC)...")
        try await processAudio(
            TranscodeRequest(inputURL: download, outputURL: fileURL, title: tags.title, artist: tags.artist, artworkData: tags.artwork),
            videoId: tags.videoId
        )
        let validateStart = CFAbsoluteTimeGetCurrent()
        do {
            try await validateDownloadedFile(at: fileURL, expectedDuration: tags.duration)
        } catch {
            try? fileManager.removeItem(at: fileURL)
            throw error
        }
        Log.downloadManager.debug("VALIDATE \(Self.seconds(since: validateStart))s")
    }

    private static func seconds(since start: CFAbsoluteTime) -> String {
        String(format: "%.1f", CFAbsoluteTimeGetCurrent() - start)
    }

    /// Resets a cancelled download, or shows why it failed. A newer run for the id owns the state and the file.
    private func failed(_ error: Error, videoId: String, fileURL: URL, token: UUID) {
        let current = downloadTokens[videoId]
        // A newer run for this id owns the state and the file.
        if let current, current != token { return }
        if current == nil || error.isCancellation {
            lastReportedProgress.removeValue(forKey: videoId)
            try? fileManager.removeItem(at: fileURL)
            downloads[videoId] = .notStarted
            return
        }
        if downloads[videoId] != .completed {
            try? fileManager.removeItem(at: fileURL)
        }
        downloads[videoId] = .failed(Self.userFacingDownloadError(error))
        Haptics.error()
        lastReportedProgress.removeValue(forKey: videoId)
        let reason: String
        if case .invalidAudio(let detail)? = error as? DownloadError {
            reason = detail
        } else {
            reason = error.localizedDescription
        }
        Log.downloadManager.error("Failed download \(videoId): \(reason)")
    }

    /// Moves an audio file into Downloads as a song of its own.
    func add(_ file: URL, details: SongFiles.Details) async throws {
        ensureDirectories()
        let id = LocalSong.prefix + UUID().uuidString
        let stem = DownloadFiles.sanitize([details.artist, details.title].filter { !$0.isEmpty }.joined(separator: " - "))
        let destination = downloadsDir.appendingPathComponent("\(stem) [\(id)].\(file.pathExtension.lowercased())")
        // Saved first, so playlists, likes and history know its details from the start.
        let song = SongEntity(
            id: id, title: details.title, artistName: details.artist.isEmpty ? nil : details.artist,
            albumName: details.album, duration: details.duration, thumbnailUrl: nil,
            liked: false, totalPlayTime: 0, inLibrary: nil, libraryAddToken: "", libraryRemoveToken: "",
            isEpisode: false, isUploaded: false, isVideo: false, createDate: Date(), modifyDate: Date()
        )
        try fileManager.moveItem(at: file, to: destination)
        do {
            try await DatabaseService.shared.insertOrReplace(song)
        } catch {
            try? fileManager.removeItem(at: destination)
            throw error
        }
        await register(DownloadedTrackEntity(
            id: id, title: details.title, artist: details.artist, duration: details.duration,
            thumbnailUrl: nil, localPath: storedPath(for: destination), downloadedAt: Date()
        ))
    }

    /// A deleted song from Files can't be downloaded again, so playlists, likes and
    /// My Top 100 drop it. `ids` is a SQL LIKE pattern.
    private func forgetLocalSongs(_ ids: String) async {
        do {
            try await DatabaseService.shared.write { db in
                try db.execute(sql: "DELETE FROM playlist_song_map WHERE song_id LIKE ?", arguments: [ids])
                try db.execute(sql: "UPDATE song SET liked = 0, total_play_time = 0 WHERE id LIKE ?", arguments: [ids])
            }
        } catch {
            Log.downloadManager.error("Couldn't remove deleted songs from playlists: \(error)")
        }
        await LikeStore.shared.refresh()
        NotificationCenter.default.post(name: .libraryDidChange, object: nil)
    }

    private func adoptExistingFile(at url: URL, song: SongItem) async {
        let entity = DownloadedTrackEntity(
            id: song.videoId,
            title: song.title,
            artist: song.artists.map(\.name).joined(separator: ", "),
            duration: song.duration,
            thumbnailUrl: song.thumbnailUrl,
            localPath: storedPath(for: url),
            downloadedAt: (try? url.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate) ?? Date()
        )
        await register(entity)
    }

    private func register(_ entity: DownloadedTrackEntity) async {
        tracksById[entity.id] = entity
        apply(tracksById)
        loadCovers()
        do {
            try await DatabaseService.shared.insertOrReplace(entity)
        } catch {
            Log.downloadManager.error("Failed to persist download \(entity.id): \(error)")
        }
    }

    // MARK: - Validation & Errors

    private func validateDownloadedFile(at url: URL, expectedDuration: Int) async throws {
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        let size = values.fileSize ?? 0
        // Real audio streams are well above this; error/HTML bodies are not.
        guard size >= Self.minimumAudioBytes else {
            throw DownloadError.invalidAudio("Downloaded file too small (\(size) bytes) — likely a dead stream URL")
        }

        let asset = AVURLAsset(url: url)
        let audioTracks: [AVAssetTrack]
        do {
            audioTracks = try await asset.loadTracks(withMediaType: .audio)
        } catch {
            throw DownloadError.invalidAudio("Cannot open downloaded file as audio: \(error.localizedDescription)")
        }
        guard !audioTracks.isEmpty else {
            throw DownloadError.invalidAudio("Downloaded file has no audio track — rejecting as invalid stream")
        }
        // A dropped connection can leave a valid file with only the first part of the song.
        // The listed length is rounded and can differ a little, so only a clear gap counts.
        let seconds = try? await asset.load(.duration).seconds
        if expectedDuration > 0, let seconds, seconds.isFinite, seconds < Double(expectedDuration) * 0.9 {
            throw DownloadError.invalidAudio("Downloaded file is cut short (\(Int(seconds)) of \(expectedDuration) seconds)")
        }
    }

    nonisolated static func userFacingDownloadError(_ error: Error) -> String {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost:
                return "No internet connection."
            case .timedOut:
                return "The download timed out."
            default:
                break
            }
        }
        if let downloadError = error as? DownloadError {
            return downloadError.errorDescription ?? "Download failed. Try again."
        }
        let nsError = error as NSError
        if nsError.domain == AVFoundationErrorDomain {
            return "Could not process this track for offline playback. Try again."
        }
        return "Download failed. Try again."
    }

    // MARK: - State

    /// Waits until fewer than `maxConcurrentDownloads` are running.
    /// Returns false if the download was cancelled while queued.
    private func acquireDownloadSlot(for videoId: String) async -> Bool {
        if runningDownloadCount < Self.maxConcurrentDownloads {
            runningDownloadCount += 1
            return true
        }
        return await withCheckedContinuation { continuation in
            downloadWaiters.append((videoId: videoId, continuation: continuation))
        }
    }

    private func releaseDownloadSlot() {
        if downloadWaiters.isEmpty {
            runningDownloadCount -= 1
        } else {
            // Hand the slot straight to the next queued download.
            downloadWaiters.removeFirst().continuation.resume(returning: true)
        }
    }

    private func cancelQueuedDownloads(where shouldCancel: (String) -> Bool) {
        let cancelled = downloadWaiters.filter { shouldCancel($0.videoId) }
        downloadWaiters.removeAll { shouldCancel($0.videoId) }
        for waiter in cancelled {
            waiter.continuation.resume(returning: false)
        }
    }

    private func cancelAllActiveDownloads() {
        cancelQueuedDownloads { _ in true }
        downloadTokens.removeAll()
        for session in activeFFmpegSessions.values {
            session.cancel()
        }
        activeFFmpegSessions.removeAll()
    }

    private func setProgress(_ fraction: Double, for videoId: String) {
        // A late report from a cancelled run must not bring its row back.
        guard downloadTokens[videoId] != nil else { return }
        let clamped = min(0.99, max(0, fraction))
        let last = lastReportedProgress[videoId] ?? -1
        guard clamped >= 0.99 || last < 0 || clamped - last >= 0.02 else { return }
        lastReportedProgress[videoId] = clamped
        downloads[videoId] = .downloading(clamped)
    }

    private func prefetchArtwork(for song: SongItem) async -> Data? {
        // Embed the player-size cover: the row thumbnail is ~120px and looks
        // pixelated when the player shows the embedded art full screen.
        await DownloadCovers.remoteImage(for: song.videoId, thumbnailUrl: song.thumbnailUrl)?
            .jpegData(compressionQuality: 0.9)
    }

    // MARK: - File Transfer (ffmpeg)

    private func downloadToFile(
        from url: URL,
        to destination: URL,
        videoId: String
    ) async throws {
        guard let caPath = Bundle.main.path(forResource: "cacert", ofType: "pem") else {
            throw NSError(
                domain: "DownloadManager",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "CA certificate bundle not found"]
            )
        }

        let args = [
            "-y",
            "-rw_timeout", "30000000",
            "-cafile", caPath,
            "-headers", "User-Agent: Mozilla/5.0\r\n",
            "-i", url.absoluteString,
            "-c", "copy",
            destination.path
        ]

        try await runFFmpeg(arguments: args, videoId: videoId) { [weak self] size in
            Task { @MainActor in
                // Asymptotic map so unknown Content-Length still moves the bar.
                let fraction = 0.05 + 0.80 * (1 - exp(-Double(size) / 5_000_000))
                self?.setProgress(fraction, for: videoId)
            }
        }
    }

    /// Runs FFmpeg off the main actor via the async API; optionally reports size stats.
    private func runFFmpeg(
        arguments: [String],
        videoId: String? = nil,
        onSize: ((Int64) -> Void)? = nil
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let lock = NSLock()
            var finished = false
            let finish: (Result<Void, Error>) -> Void = { result in
                lock.lock()
                defer { lock.unlock() }
                guard !finished else { return }
                finished = true
                continuation.resume(with: result)
            }

            let session = FFmpegKit.execute(
                withArgumentsAsync: arguments,
                withCompleteCallback: { [weak self] session in
                    if let videoId {
                        Task { @MainActor in
                            self?.activeFFmpegSessions.removeValue(forKey: videoId)
                        }
                    }
                    let rc = session?.getReturnCode()
                    if ReturnCode.isSuccess(rc) {
                        finish(.success(()))
                    } else if ReturnCode.isCancel(rc) {
                        finish(.failure(CancellationError()))
                    } else {
                        finish(.failure(NSError(
                            domain: "DownloadManager",
                            code: -1,
                            userInfo: [NSLocalizedDescriptionKey: "FFmpeg processing failed"]
                        )))
                    }
                },
                withLogCallback: nil,
                withStatisticsCallback: { statistics in
                    guard let statistics, let onSize else { return }
                    onSize(Int64(statistics.getSize()))
                }
            )

            if let videoId, let session {
                Task { @MainActor in
                    self.activeFFmpegSessions[videoId] = session
                }
            }
        }
    }

}

// MARK: - Delete & queries

extension DownloadManager {
    /// Stops a download that is queued or running, or dismisses one that failed.
    /// The running transfer then removes its partial file (`failed`), and the song
    /// leaves the Downloading list. A saved song stays saved.
    func cancel(videoId: String) {
        downloadTokens.removeValue(forKey: videoId)
        cancelQueuedDownloads { $0 == videoId }
        if let session = activeFFmpegSessions.removeValue(forKey: videoId) {
            session.cancel()
        }
        lastReportedProgress.removeValue(forKey: videoId)
        failedSongs.removeValue(forKey: videoId)
        downloads[videoId] = .notStarted
    }

    /// Downloads a failed song again.
    func retry(videoId: String) {
        guard let song = failedSongs[videoId] else { return }
        Task { await download(song: song) }
    }

    func delete(videoId: String) async {
        cancel(videoId: videoId)
        tracksById.removeValue(forKey: videoId)
        DownloadCovers.shared.remove(videoId)

        if let entity = try? await DatabaseService.shared.fetchOne(DownloadedTrackEntity.self, key: videoId) {
            if let url = resolvedURL(for: entity) {
                try? fileManager.removeItem(at: url)
            }
            _ = try? await DatabaseService.shared.delete(entity)
        }
        // Also remove any orphaned file matching this id (directory scan off the main actor).
        let dir = downloadsDir
        await Task.detached(priority: .utility) {
            if let scanned = Self.scanDownloadedFiles(in: dir)[videoId] {
                try? FileManager.default.removeItem(at: scanned)
            }
        }.value

        apply(tracksById)
        if LocalSong.isLocal(videoId) { await forgetLocalSongs(videoId) }
    }

    func deleteAll() async {
        cancelAllActiveDownloads()

        // Remove files directly so orphaned downloads are cleaned too.
        let dir = downloadsDir
        await Task.detached(priority: .utility) {
            for url in Self.scanDownloadedFiles(in: dir).values {
                try? FileManager.default.removeItem(at: url)
            }
        }.value
        try? await DatabaseService.shared.write { db in
            _ = try DownloadedTrackEntity.deleteAll(db)
        }

        tracksById.removeAll()
        downloads.removeAll()
        lastReportedProgress.removeAll()
        apply([:])
        DownloadCovers.shared.removeAll()
        await forgetLocalSongs(LocalSong.prefix + "%")
    }

    // MARK: - Local URL Resolution

    func localURL(for videoId: String) async -> URL? {
        if let track = tracksById[videoId], let url = resolvedURL(for: track) {
            repairStoredPathIfNeeded(track, url: url)
            return url
        }

        guard let entity = try? await DatabaseService.shared.fetchOne(
            DownloadedTrackEntity.self,
            key: videoId
        ) else {
            Log.downloadManager.debug("localURL: no DB entity for \(videoId)")
            return nil
        }

        guard let url = resolvedURL(for: entity) else {
            Log.downloadManager.debug("localURL: \(videoId) file not found (stored=\(entity.localPath))")
            return nil
        }

        var fixed = entity
        fixed.localPath = storedPath(for: url)
        tracksById[fixed.id] = fixed
        if fixed.localPath != entity.localPath {
            try? await DatabaseService.shared.save(fixed)
        }
        apply(tracksById)
        return url
    }

    private func repairStoredPathIfNeeded(_ track: DownloadedTrackEntity, url: URL) {
        let current = storedPath(for: url)
        guard track.localPath != current else { return }
        var fixed = track
        fixed.localPath = current
        tracksById[fixed.id] = fixed
        apply(tracksById)
        Task { try? await DatabaseService.shared.save(fixed) }
    }

    // MARK: - Query Helpers

    private func fetchAllFromDatabase() async -> [DownloadedTrackEntity] {
        (try? await DatabaseService.shared.fetchAll(DownloadedTrackEntity.self)) ?? []
    }

    var activeDownloads: [(videoId: String, progress: Double)] {
        downloads.compactMap { videoId, state in
            if case .downloading(let progress) = state {
                return (videoId, progress)
            }
            return nil
        }
        .sorted { $0.progress > $1.progress }
    }

    /// Failed downloads that can be tried again, with why each failed.
    var failedDownloads: [(videoId: String, reason: String)] {
        failedSongs.keys.sorted().compactMap { videoId in
            if case .failed(let reason) = downloads[videoId] { return (videoId, reason) }
            return nil
        }
    }

    func totalStorageBytes() async -> Int64 {
        let paths = tracksById.values.map(\.localPath)
        let dir = downloadsDir
        // One stat per file: run off the main actor.
        return await Task.detached(priority: .utility) {
            paths.reduce(into: Int64(0)) { total, path in
                guard let url = Self.resolvedURL(forStoredPath: path, in: dir) else { return }
                total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        }.value
    }

    func state(for videoId: String) -> DownloadState {
        if let state = downloads[videoId], state != .notStarted {
            return state
        }
        return tracksById[videoId] != nil ? .completed : .notStarted
    }

    private func ffmpegMetadataArgs(title: String, artist: String) -> [String] {
        ["-metadata", "title=\(title)", "-metadata", "artist=\(artist)"]
    }

    private func writeTempArtwork(_ data: Data?) throws -> URL? {
        guard let data else { return nil }
        let url = fileManager.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).jpg")
        try data.write(to: url)
        return url
    }

    /// Uses ffmpeg to remux an existing AAC file with metadata (title/artist/artwork).
    /// `-c copy` avoids re-encoding — just copies the audio stream and injects metadata atoms.
    private func attachMetadata(
        to fileURL: URL,
        title: String,
        artist: String,
        artworkData: Data?,
        videoId: String
    ) async throws {
        let tempOutput = fileManager.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
        let artworkURL = try writeTempArtwork(artworkData)
        defer {
            try? fileManager.removeItem(at: tempOutput)
            if let artworkURL {
                try? fileManager.removeItem(at: artworkURL)
            }
        }

        var args = ["-y", "-i", fileURL.path]
        if let artworkURL {
            args += [
                "-i", artworkURL.path,
                "-map", "0:a",
                "-map", "1",
                "-c:a", "copy",
                "-c:v", "mjpeg",
                "-disposition:v", "attached_pic"
            ]
        } else {
            args += ["-c", "copy"]
        }
        args += ffmpegMetadataArgs(title: title, artist: artist)
        args.append(tempOutput.path)

        try await runFFmpeg(arguments: args, videoId: videoId)
        try? fileManager.removeItem(at: fileURL)
        try fileManager.moveItem(at: tempOutput, to: fileURL)
    }

    /// Transcodes a non-AAC stream (Opus, etc.) to AAC with metadata using ffmpeg.
    private func processAudio(_ request: TranscodeRequest, videoId: String) async throws {
        let bitrate = Self.transcodeBitrate(for: SettingsStore.shared.downloadQuality)
        let tempOutput = fileManager.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
        let artworkURL = try writeTempArtwork(request.artworkData)
        defer {
            try? fileManager.removeItem(at: tempOutput)
            if let artworkURL {
                try? fileManager.removeItem(at: artworkURL)
            }
        }

        var args = ["-y", "-i", request.inputURL.path]
        if let artworkURL {
            args += [
                "-i", artworkURL.path,
                "-map", "0:a",
                "-map", "1",
                "-c:a", "aac",
                "-b:a", "\(bitrate)",
                "-c:v", "mjpeg",
                "-disposition:v", "attached_pic"
            ]
        } else {
            args += ["-c:a", "aac", "-b:a", "\(bitrate)"]
        }
        args += ffmpegMetadataArgs(title: request.title, artist: request.artist)
        args.append(tempOutput.path)

        try await runFFmpeg(arguments: args, videoId: videoId)
        try? fileManager.removeItem(at: request.outputURL)
        try fileManager.moveItem(at: tempOutput, to: request.outputURL)
    }

    private struct TranscodeRequest {
        let inputURL: URL
        let outputURL: URL
        let title: String
        let artist: String
        let artworkData: Data?
    }
}

/// Result of matching database rows to files on disk during `reload()`.
struct ReconcilePlan: Sendable {
    struct Orphan: Sendable {
        let videoId: String
        let url: URL
        let modified: Date?
    }

    var kept: [String: DownloadedTrackEntity] = [:]
    var pathFixes: [DownloadedTrackEntity] = []
    var missing: [DownloadedTrackEntity] = []
    var orphans: [Orphan] = []
}

enum DownloadError: Error, LocalizedError {
    case invalidStreamURL
    /// The file is not playable audio; the reason goes to the log only.
    case invalidAudio(String)

    var errorDescription: String? {
        switch self {
        case .invalidStreamURL: "The stream URL returned by the server was invalid"
        case .invalidAudio: "The downloaded file isn't playable audio. Try again."
        }
    }
}

// MARK: - Environment

private struct DownloadManagerEnvironmentKey: EnvironmentKey {
    @MainActor static var defaultValue: DownloadManager { .shared }
}

extension EnvironmentValues {
    var downloadManager: DownloadManager {
        get { self[DownloadManagerEnvironmentKey.self] }
        set { self[DownloadManagerEnvironmentKey.self] = newValue }
    }
}
