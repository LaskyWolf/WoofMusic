//
//  UploadLibrary.swift
//  Trop
//

import Foundation
import GRDB
import Observation
import UniformTypeIdentifiers

/// The account's own files on YouTube Music, saved as library songs for the Uploaded page.
@MainActor
@Observable
final class UploadLibrary {
    static let shared = UploadLibrary()

    /// The files YouTube Music takes.
    static let types = MusicUploads.supportedExtensions.sorted().compactMap { UTType(filenameExtension: $0) }

    /// Goes up when the saved uploads change.
    private(set) var revision = 0
    /// Files still to send.
    private(set) var waiting = 0
    /// Why the last upload, delete or load failed.
    var problem: String?

    @ObservationIgnored private var sending: Task<Void, Never>?
    /// Deleted here, but perhaps still listed until YouTube Music catches up.
    @ObservationIgnored private var deletedIds: Set<String> = []

    /// YouTube Music lists a file only after processing it.
    private static let processingChecks = 12
    private static let processingInterval = Duration.seconds(10)

    private init() {}

    /// Loads the account's uploads and saves them. Songs gone from the account leave the page.
    @discardableResult
    func refresh() async throws -> [UploadedSong] {
        let storage = ProfileStorage.active
        let listed = try await InnerTubeClient.tropShared.uploadedSongs()
        // Another profile has its own uploads and database.
        guard storage == ProfileStorage.active else { throw CancellationError() }
        let current = listed.filter { !deletedIds.contains($0.videoId) }
        try await DatabaseService.shared.write { db in try Self.save(current, in: db) }
        revision += 1
        return current
    }

    nonisolated static func save(_ uploads: [UploadedSong], in db: Database) throws {
        let now = Date()
        for upload in uploads {
            let existing = try SongEntity.fetchOne(db, key: upload.videoId)
            var song = SongEntity.merging(
                existing: existing, id: upload.videoId, title: upload.title,
                artistName: upload.artists.isEmpty ? nil : upload.artists.joined(separator: ", "),
                albumName: upload.album, duration: upload.duration, thumbnailUrl: upload.thumbnailUrl
            )
            song.isUploaded = true
            song.inLibrary = existing?.inLibrary ?? now
            try song.save(db)
        }
        let kept = Set(uploads.map(\.videoId))
        let saved = try String.fetchAll(db, sql: "SELECT id FROM song WHERE is_uploaded = 1 AND in_library IS NOT NULL")
        for id in saved where !kept.contains(id) {
            try db.execute(sql: "UPDATE song SET in_library = NULL WHERE id = ?", arguments: [id])
        }
    }

    /// Sends the files one after the other. `files` are the app's own copies, deleted once sent.
    func upload(_ files: [URL]) {
        waiting += files.count
        let previous = sending
        sending = Task {
            await previous?.value
            var sent = 0
            for file in files {
                do {
                    let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    try MusicUploads.validate(fileName: file.lastPathComponent, byteCount: Int64(size))
                    try await InnerTubeClient.tropShared.uploadSong(fileURL: file)
                    sent += 1
                } catch {
                    Log.uploads.error("Upload failed: \(error)")
                    problem = "\(file.lastPathComponent): \(error.localizedDescription)"
                }
                try? FileManager.default.removeItem(at: file)
                waiting -= 1
            }
            if sent > 0 { showWhenProcessed(sent) }
        }
    }

    private func showWhenProcessed(_ count: Int) {
        Task {
            var before: Set<String>?
            for _ in 0..<Self.processingChecks {
                if let ids = (try? await refresh()).map({ Set($0.map(\.videoId)) }) {
                    if let before, ids.subtracting(before).count >= count { return }
                    before = before ?? ids
                }
                try? await Task.sleep(for: Self.processingInterval)
            }
        }
    }

    /// Deletes the file from the account for good.
    func delete(_ videoId: String) {
        Task {
            do {
                let listed = try await InnerTubeClient.tropShared.uploadedSongs()
                if let upload = listed.first(where: { $0.videoId == videoId }) {
                    guard let entityId = upload.entityId else { throw MusicUploadError.missingUploadURL }
                    try await InnerTubeClient.tropShared.deleteUpload(entityId: entityId)
                }
                deletedIds.insert(videoId)
                try await DatabaseService.shared.write { db in
                    try db.execute(sql: "UPDATE song SET in_library = NULL WHERE id = ?", arguments: [videoId])
                }
                revision += 1
            } catch {
                Log.uploads.error("Deleting an upload failed: \(error)")
                problem = "Couldn't delete the upload. Try again.".localized
            }
        }
    }
}
