//
//  ActivityView.swift
//  Trop
//

import SwiftUI
import UserNotifications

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
                    Text(section.title.localized)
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
