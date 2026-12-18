//
//  SongFiles.swift
//  Trop
//

import AVFoundation
import Observation
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import ffmpegkit

/// Adds audio files from the Files app to Downloads, as songs of their own.
@MainActor
@Observable
final class SongFiles {
    static let shared = SongFiles()

    struct Details: Sendable {
        var title: String
        var artist: String
        var album: String?
        var duration: Int
    }

    /// Files still being added.
    private var remaining = 0
    var isAdding: Bool { remaining > 0 }

    private init() {}

    /// iOS doesn't count all of these as audio.
    static let types: [UTType] = [.audio]
        + ["flac", "opus", "ogg", "oga", "mka", "weba", "webm"].compactMap { UTType(filenameExtension: $0, conformingTo: .audio) }

    /// The files must be copies: they're moved into Downloads.
    func add(_ files: [URL]) {
        guard !files.isEmpty else { return }
        remaining += files.count
        let folder = ProfileStorage.downloadsDirectory
        Task {
            var failed: [String] = []
            for file in files {
                do {
                    let details = try await Self.details(of: file)
                    // Another profile opened meanwhile has its own downloads.
                    guard ProfileStorage.downloadsDirectory == folder else { throw CancellationError() }
                    try await DownloadManager.shared.add(file, details: details)
                } catch {
                    Log.downloadManager.error("Couldn't add \(file.pathExtension) file: \(error)")
                    failed.append(file.lastPathComponent)
                    try? FileManager.default.removeItem(at: file)
                }
                remaining -= 1
            }
            if failed.isEmpty {
                Haptics.success()
            } else {
                Haptics.error()
                showAlert(
                    title: failed.count == 1 ? "Couldn't add this file" : "Couldn't add \(failed.count) files",
                    message: failed.joined(separator: "\n") + "\n\nUse audio files without copy protection, and check the free space on your iPhone."
                )
            }
        }
    }

    private struct NotPlayable: Error {}

    /// FFmpeg reads the same formats as the player. iOS alone can't read Opus and Ogg.
    nonisolated private static func details(of file: URL) async throws -> Details {
        if (try? await AVURLAsset(url: file).load(.hasProtectedContent)) == true { throw NotPlayable() }
        return try await Task.detached(priority: .userInitiated) {
            guard let info = FFprobeKit.getMediaInformation(file.path)?.getMediaInformation(),
                  let audio = (info.getStreams() as? [StreamInformation])?.first(where: { $0.getType() == "audio" }) else {
                throw NotPlayable()
            }
            // Ogg and Opus keep their tags on the audio, and some formats write the names in capitals.
            var tags: [String: String] = [:]
            for source in [audio.getTags(), info.getTags()] {
                for (key, value) in source ?? [:] {
                    guard let key = key as? String, let value = value as? String else { continue }
                    let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty { tags[key.lowercased()] = text }
                }
            }
            let seconds = Double(info.getDuration() ?? "") ?? 0
            return Details(
                title: tags["title"] ?? file.deletingPathExtension().lastPathComponent,
                artist: tags["artist"] ?? tags["album_artist"] ?? "",
                album: tags["album"],
                duration: seconds.isFinite ? Int(min(max(seconds, 0), 1_000_000)) : 0
            )
        }.value
    }

    /// The picture inside a file that iOS can't read.
    nonisolated static func picture(in file: URL) async -> UIImage? {
        let output = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: output) }
        let arguments = ["-y", "-v", "error", "-i", file.path, "-an", "-frames:v", "1", "-update", "1", output.path]
        let isDone = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            _ = FFmpegKit.execute(withArgumentsAsync: arguments) { session in
                continuation.resume(returning: ReturnCode.isSuccess(session?.getReturnCode()))
            }
        }
        guard isDone, let data = try? Data(contentsOf: output) else { return nil }
        return UIImage(data: data)
    }
}
