//
//  Share.swift
//  Trop
//
//  Created by 686udjie on 2/07/2026.
//

import UIKit

/// The top-most screen, for presenting above whatever is showing: the root is
/// usually already presenting the full player, and UIKit silently refuses a
/// second presentation from the same controller.
@MainActor
func topViewController() -> UIViewController? {
    guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
          let window = scene.windows.first(where: { $0.isKeyWindow }),
          var top = window.rootViewController else { return nil }
    while let next = top.presentedViewController, !next.isBeingDismissed {
        top = next
    }
    return top
}

/// Shows a message above whatever is on screen.
@MainActor
func showAlert(title: String, message: String) {
    let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "OK", style: .cancel))
    topViewController()?.present(alert, animated: true)
}

/// Presents a `UIActivityViewController` above whatever is on screen.
/// Pass `afterDismiss` when the sheet must close first (presentation is then
/// deferred slightly so the dismiss animation wins the window).
@MainActor
func presentShareSheet(items: [Any], afterDismiss dismiss: (() -> Void)? = nil) {
    let present = {
        topViewController()?.present(
            UIActivityViewController(activityItems: items, applicationActivities: nil),
            animated: true
        )
    }
    if let dismiss {
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            present()
        }
    } else {
        present()
    }
}

extension URL {
    /// The link takes the bare id: with the "VL" of a browse id, YouTube Music opens Home.
    static func playlistShareURL(id: String) -> URL? {
        URL(string: "https://music.youtube.com/playlist?list=\(LibraryBrowseParser.normalizePlaylistId(id))")
    }
}

/// Song links to share a list that has no YouTube playlist: one temporary
/// YouTube playlist per 50 songs (its limit), then each song's link.
func songLinksText(_ songs: [SongItem]) -> String {
    let ids = songs.map(\.videoId).filter { !LocalSong.isLocal($0) }
    let playlists = stride(from: 0, to: ids.count, by: 50).map {
        "https://www.youtube.com/watch_videos?video_ids=" + ids[$0..<min($0 + 50, ids.count)].joined(separator: ",")
    }
    let links = songs.filter { !LocalSong.isLocal($0.videoId) }.map(\.webUrl)
    return (playlists + [""] + links).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
}
