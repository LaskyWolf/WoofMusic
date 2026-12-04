//
//  Connectivity.swift
//  Trop
//

import Network
import SwiftUI

/// Whether the phone can reach the internet. iOS doesn't tell apps about airplane mode itself,
/// so a dead zone and airplane mode look the same here, which is what the app needs.
@MainActor
@Observable
final class Connectivity {
    static let shared = Connectivity()

    private(set) var isOffline = false
    /// Goes up when the network comes back or changes, such as from Wi-Fi to cellular.
    private(set) var changes = 0

    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var pending: Task<Void, Never>?

    /// A dropped connection often comes back within a second, while switching from Wi-Fi to cellular.
    private static let offlineDelay = Duration.seconds(1)

    private init() {
        monitor.pathUpdateHandler = { path in
            let isOnline = path.status == .satisfied
            Task { @MainActor in Connectivity.shared.update(isOnline: isOnline) }
        }
        monitor.start(queue: DispatchQueue(label: "com.trop.connectivity"))
    }

    private func update(isOnline: Bool) {
        pending?.cancel()
        if isOnline {
            isOffline = false
            changes += 1
            return
        }
        pending = Task {
            try? await Task.sleep(for: Self.offlineDelay)
            guard !Task.isCancelled else { return }
            isOffline = true
        }
    }
}

extension SongItem {
    /// Offline, only downloaded songs play. A song from Files plays only while it's in Downloads.
    @MainActor var isPlayable: Bool {
        guard isAvailable else { return false }
        guard Connectivity.shared.isOffline || LocalSong.isLocal(videoId) else { return true }
        let downloads = DownloadManager.shared
        // Until the downloads are known, any song could be one of them.
        return !downloads.isLoaded || downloads.downloadedIds.contains(videoId)
    }
}
