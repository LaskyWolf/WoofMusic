//
//  DownloadFiles.swift
//  Trop
//

import Foundation

/// Where one song's download stands.
enum DownloadState: Equatable {
    case notStarted
    case downloading(Double)
    case completed
    case failed(String)

    var isDownloading: Bool {
        if case .downloading = self { true } else { false }
    }
}

/// The progress of a run of several downloads, finished songs included.
struct DownloadBatch: Equatable {
    var total = 0
    var completed = 0
    var failed = 0
    /// 0...1, counting the progress of the songs still downloading.
    var fraction = 0.0
    /// Why the first failed song failed.
    var failureReason: String?

    var isDone: Bool { completed + failed == total }

    /// Below this a song's own row shows enough.
    static let minimumSize = 2

    /// Nil when fewer than `minimumSize` songs of `ids` have started.
    init?(ids: some Sequence<String>, downloads: [String: DownloadState]) {
        var downloadingProgress = 0.0
        for id in ids {
            switch downloads[id] {
            case .downloading(let progress):
                total += 1
                downloadingProgress += progress
            case .completed:
                total += 1
                completed += 1
            case .failed(let reason):
                total += 1
                failed += 1
                failureReason = failureReason ?? reason
            case .notStarted, nil:
                break
            }
        }
        guard total >= Self.minimumSize else { return nil }
        fraction = (Double(completed + failed) + downloadingProgress) / Double(total)
    }
}

/// How downloaded songs are named on disk: `Artist - Title [<videoId>].m4a`.
enum DownloadFiles {
    /// The file name without its extension.
    static func stem(title: String, artist: String, videoId: String) -> String {
        sanitize(title.isEmpty ? videoId : (artist.isEmpty ? title : "\(artist) - \(title)"))
    }

    /// Strips characters illegal on filesystems, trims whitespace/dots and
    /// caps length for APFS's 255-byte limit.
    static func sanitize(_ name: String) -> String {
        var stem = name.replacingOccurrences(of: "/", with: "-")
        let illegal = CharacterSet(charactersIn: ":\\?%*|\"<>").union(.controlCharacters)
        stem = stem.components(separatedBy: illegal).joined(separator: "-")
        stem = stem.trimmingCharacters(in: .whitespacesAndNewlines)
        while stem.utf8.count > 150 { stem = String(stem.dropLast()) }
        stem = stem.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        return stem.isEmpty ? "Untitled" : stem
    }

    /// Extracts the video id from `Artist - Title [<id>].m4a`.
    static func videoId(from fileName: String) -> String? {
        let base = (fileName as NSString).deletingPathExtension
        guard let range = base.range(of: #"\[([A-Za-z0-9_-]{6,})\]$"#, options: .regularExpression) else {
            return nil
        }
        return String(base[range].dropFirst().dropLast())
    }

    /// The file name without its extension and its `[id]`.
    static func displayTitle(fromFileName fileName: String) -> String {
        var base = (fileName as NSString).deletingPathExtension
        if let range = base.range(of: #"\s*\[[A-Za-z0-9_-]{6,}\]$"#, options: .regularExpression) {
            base.removeSubrange(range)
        }
        return base.isEmpty ? fileName : base
    }
}
