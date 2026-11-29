//
//  ActivityView.swift
//  Trop
//

import SwiftUI
import UserNotifications

/// One entry of Notifications: a new release from a followed artist.
struct ActivityItem: Identifiable {
    let id: String
    let message: String
    let time: String?
    let thumbnail: String?
    /// The page it opens: an album, artist, playlist or podcast.
    let route: DetailRoute?
    let release: ReleaseMatch
    var isRead: Bool
}

struct ActivitySection: Identifiable {
    let title: String
    var items: [ActivityItem]
    var id: String { title }
}

/// Reading what YouTube answers, which nests the same few shapes at different depths.
enum ActivityJSON {
    static func text(_ node: Any?) -> String? {
        guard let dict = node as? [String: Any] else { return nil }
        if let simple = dict["simpleText"] as? String { return simple }
        let runs = dict["runs"] as? [[String: Any]]
        return runs.map { $0.compactMap { $0["text"] as? String }.joined() }
    }

    static func lastThumbnail(_ node: Any?) -> String? {
        let thumbnails = (node as? [String: Any])?["thumbnails"] as? [[String: Any]]
        return thumbnails?.last?["url"] as? String
    }

    /// The first value stored under `key`, at any depth.
    static func first(_ key: String, in node: Any?) -> Any? {
        if let dict = node as? [String: Any] {
            if let value = dict[key] { return value }
            for value in dict.values { if let found = first(key, in: value) { return found } }
        } else if let array = node as? [Any] {
            for value in array { if let found = first(key, in: value) { return found } }
        }
        return nil
    }

    /// Every object stored under `key`, at any depth.
    static func nodes(_ key: String, in node: Any?) -> [[String: Any]] {
        if let dict = node as? [String: Any] {
            if let match = dict[key] as? [String: Any] { return [match] }
            return dict.values.flatMap { nodes(key, in: $0) }
        }
        if let array = node as? [Any] { return array.flatMap { nodes(key, in: $0) } }
        return []
    }
}

/// The notifications, loaded when the app opens and kept for the page and the bell.
@MainActor
@Observable
final class ActivityStore {
    static let shared = ActivityStore()

    /// Nil until the first load ends.
    private(set) var sections: [ActivitySection]?
    /// Goes up when a load finds unread entries that weren't there before. The bell rings on it.
    private(set) var arrivals = 0
    private var loading: Task<Void, Never>?
    private var loadedAt: Date?
    /// App launches and returns to the app within this reuse the last load; pull to refresh doesn't.
    private static let freshFor: TimeInterval = 60 * 60

    var unseen: Int {
        unreadIds.count
    }

    private var unreadIds: Set<String> {
        Set((sections ?? []).flatMap(\.items).filter { !$0.isRead }.map(\.id))
    }

    private static let seenKey = "activity.seen"
    /// Releases already played, which leave the list.
    private static let heardKey = "activity.heard"
    private static let savedLimit = 500
    /// Plays checked on each load, for releases heard before they were listed.
    private static let historyLimit = 500

    private static func savedIds(_ key: String) -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
    }

    private static func save(_ ids: Set<String>, under key: String) {
        let saved = UserDefaults.standard.stringArray(forKey: key) ?? []
        UserDefaults.standard.set(Array((saved.filter { !ids.contains($0) } + ids).suffix(savedLimit)), forKey: key)
    }

    /// Fetches the releases again. A call during a load waits for that load.
    func refresh() async {
        if let loading { return await loading.value }
        let task = Task {
            let items = await ReleaseFeed.items(seen: Self.savedIds(Self.seenKey))
            let history = (try? await DatabaseService.shared.fetchHistory(limit: Self.historyLimit)) ?? []
            // A cancelled load is partial: keep what is shown.
            guard !Task.isCancelled else { return }
            guard let items else {
                // Failed (offline, signed out): keep what is shown, and the next check tries again.
                if sections == nil { sections = [] }
                return
            }
            let heard = await Self.heard(items, in: history.compactMap(\.song))
            if !heard.isEmpty { Self.save(heard, under: Self.heardKey) }
            let heardIds = Self.savedIds(Self.heardKey)
            // Entries opened while this load ran are in the saved ids, not in `items`.
            let seenIds = Self.savedIds(Self.seenKey)
            let known = unreadIds
            let current = items.filter { !heardIds.contains($0.id) }.map { item in
                var item = item
                item.isRead = item.isRead || seenIds.contains(item.id)
                return item
            }
            withAnimation(.snappy) {
                sections = current.isEmpty ? [] : [ActivitySection(title: "New releases", items: current)]
            }
            if !unreadIds.isSubset(of: known) { arrivals += 1 }
            loadedAt = Date()
            Self.clearNotifications(heardIds.union(seenIds))
        }
        loading = task
        await task.value
        loading = nil
    }

    /// Off the main thread: it compares every entry with hundreds of plays.
    nonisolated private static func heard(_ items: [ActivityItem], in songs: [SongEntity]) async -> Set<String> {
        Set(items.filter { item in
            songs.contains { item.release.includes(artists: $0.artistName ?? "", title: $0.title, album: $0.albumName, albumId: nil) }
        }.map(\.id))
    }

    /// `refresh`, unless the last load is under an hour old.
    func refreshIfStale() async {
        if let loadedAt, Date().timeIntervalSince(loadedAt) < Self.freshFor { return }
        await refresh()
    }

    /// Stops a running load, for a background task iOS is ending.
    func cancelLoading() { loading?.cancel() }

    /// Forgets the list, for an account switch.
    func reset() {
        loading?.cancel()
        loading = nil
        sections = nil
        loadedAt = nil
    }

    /// Saves the ids as seen and updates the rows, which clears them from the badge.
    func markSeen(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        Self.save(ids, under: Self.seenKey)
        Self.clearNotifications(ids)
        guard var sections else { return }
        for section in sections.indices {
            for row in sections[section].items.indices where ids.contains(sections[section].items[row].id) {
                sections[section].items[row].isRead = true
            }
        }
        withAnimation(.snappy) { self.sections = sections }
    }

    /// Clears the badge. Returns the entries that were new.
    func markAllSeen() -> Set<String> {
        let ids = unreadIds
        markSeen(ids)
        return ids
    }

    /// Takes the releases this song belongs to off the list and the badge.
    func markHeard(_ song: SongItem) {
        guard var sections else { return }
        let artists = song.artists.map(\.name).joined(separator: ", ")
        let heard = Set(sections.flatMap(\.items).filter {
            $0.release.includes(artists: artists, title: song.title, album: song.album, albumId: song.albumId)
        }.map(\.id))
        guard !heard.isEmpty else { return }
        Self.save(heard, under: Self.heardKey)
        Self.clearNotifications(heard)
        for index in sections.indices { sections[index].items.removeAll { heard.contains($0.id) } }
        sections.removeAll(where: \.items.isEmpty)
        withAnimation(.snappy) { self.sections = sections }
    }

    /// Removes their notifications from iOS's Notification Center.
    private static func clearNotifications(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: Array(ids))
        center.removePendingNotificationRequests(withIdentifiers: Array(ids))
    }
}

struct ActivityView: View {
    private let store = ActivityStore.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var isShown = false
    /// Already seen, so they're off the badge. They keep their dot until the page closes.
    @State private var newOnPage: Set<String> = []

    /// New entries on the page the user is looking at. Entries found in the background
    /// stay unread, or they would never be announced.
    private var unseenHere: Int { isShown && scenePhase == .active ? store.unseen : 0 }

    var body: some View {
        List {
            ForEach(store.sections ?? []) { section in
                Section {
                    ForEach(section.items) { item in
                        ActivityRow(item: item, isNew: newOnPage.contains(item.id)) { open(item) }
                            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                            .listRowSeparator(.hidden)
                    }
                } header: {
                    Text(section.title)
                        .font(.title3)
                        .fontWeight(.bold)
                        .foregroundColor(.primary)
                        .textCase(nil)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .listStyle(.plain)
        .miniPlayerTracksScroll()
        .overlay {
            if store.sections == nil {
                ProgressView()
            } else if store.sections?.isEmpty == true {
                ContentUnavailableView {
                    PupLabel(title: "No Notifications", page: .notifications)
                } description: {
                    Text("New releases from artists you follow will appear here.")
                }
            }
        }
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await ActivityNotifier.askForPermissionOnce()
            // Loaded when the app opened; only a load still missing starts here.
            if store.sections == nil { await store.refresh() }
        }
        .refreshable { await store.refresh() }
        .onAppear { isShown = true }
        .onDisappear {
            isShown = false
            newOnPage = []
        }
        .onChange(of: unseenHere) { _, unseen in
            if unseen > 0 { newOnPage.formUnion(store.markAllSeen()) }
        }
    }

    private func open(_ item: ActivityItem) {
        newOnPage.remove(item.id)
        if let route = item.route { AppRouter.shared.open(route) }
    }
}

private struct ActivityRow: View {
    let item: ActivityItem
    let isNew: Bool
    let onOpen: () -> Void
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: DesignTokens.rowSpacing) {
                AsyncImageView(url: item.thumbnail)
                    .frame(width: DesignTokens.artSmall, height: DesignTokens.artSmall)
                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.cardRadius, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.message)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let time = item.time {
                        Text(time)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if isNew {
                    Circle()
                        .fill(settings.accentColor)
                        .frame(width: 10, height: 10)
                        .accessibilityLabel("New")
                }
            }
            .padding(.horizontal, DesignTokens.screenHPadding)
            .padding(.vertical, DesignTokens.rowVPadding)
            .contentShape(Rectangle())
        }
        .buttonStyle(ZoomPressStyle(scale: 0.98))
    }
}
