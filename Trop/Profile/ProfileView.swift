//
//  ProfileView.swift
//  Trop
//

import Combine
import SwiftUI

/// The account page pushed from Settings: picture, name, sign in or out,
/// Woof Recap and the badge shelf. Recap and badges come from this device's
/// history, so they work signed out too.
struct ProfileView: View {
    @Environment(SettingsStore.self) private var settings
    private let account = AccountState.shared

    @State private var isEditingPicture = false
    @State private var confirmsSignOut = false
    @State private var badges: [RecapBadge] = []
    @State private var lastMonthHasHistory = false
    @State private var recapInterval = RecapService.monthToDate()
    @State private var showsRecap = false
    @State private var selectedBadge: RecapBadge?
    /// Changing account while a song downloads would save it into the wrong profile.
    @State private var isDownloading = DownloadManager.shared.hasActiveDownloads

    var body: some View {
        List {
            Section {
                header
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }

            if account.isLoggedIn {
                accountsSection
            }

            Section {
                if account.isLoggedIn {
                    Button("Sign Out", role: .destructive) { confirmsSignOut = true }
                        .disabled(isDownloading && account.profiles.count > 1)
                } else {
                    Button {
                        account.isLoginSheetPresented = true
                    } label: {
                        Label("Sign In to YouTube Music", systemImage: "person.crop.circle.badge.plus")
                    }
                    .tint(settings.accentColor)
                }
            } footer: {
                if !account.isLoggedIn {
                    Text("Sign in to sync your library.")
                }
            }

            AppUpdateSection()

            Section {
                recapRow("This Month's Recap", icon: "calendar", interval: RecapService.monthToDate())
                if lastMonthHasHistory {
                    let last = RecapService.lastMonth()
                    recapRow("\(RecapService.monthName(last)) Recap", icon: "calendar", interval: last)
                }
            } header: {
                Text("Woof Recap")
            } footer: {
                if !settings.trackPlayHistory {
                    Text("Turn on Track Play History in Settings to build your recap.")
                }
            }
            // The recap is built from play history.
            .disabled(!settings.trackPlayHistory)

            Section {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .top), count: 3), spacing: 18) {
                    ForEach(badges) { badge in
                        Button { selectedBadge = badge } label: {
                            BadgeTile(badge: badge)
                        }
                        .buttonStyle(ZoomPressStyle())
                    }
                }
                .padding(.vertical, 8)
                .listRowInsets(EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10))
            } header: {
                Text("Badges, \(badges.filter(\.isUnlocked).count) of \(badges.count)")
            } footer: {
                Text("Badges come from what this account played on this iPhone.")
            }
        }
        .listSectionSpacing(.compact)
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .miniPlayerTracksScroll()
        .loginSheet()
        .onReceive(DownloadManager.shared.$downloads.map(DownloadManager.hasActive).removeDuplicates()) {
            isDownloading = $0
        }
        .confirmationDialog("Sign out of this account?", isPresented: $confirmsSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { account.signOut() }
        } message: {
            Text("Its library and downloads stay on this iPhone for when you sign back in.")
        }
        .sheet(isPresented: $isEditingPicture, onDismiss: { Task { await account.fetchAccountInfo() } }) {
            NavigationStack {
                ProfilePictureWebView()
                    .ignoresSafeArea(edges: .bottom)
                    .navigationTitle("YouTube Studio")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { isEditingPicture = false }
                        }
                    }
            }
        }
        .sheet(item: $selectedBadge) { badge in
            BadgeDetailView(badge: badge)
                .appSheetChrome()
        }
        .recapStory(isPresented: $showsRecap, interval: recapInterval)
        .task(id: showsRecap) {
            // Also runs when the recap closes, so badges match what it showed.
            badges = await RecapService.lifetimeBadges()
            lastMonthHasHistory = await RecapService.hasHistory(in: RecapService.lastMonth())
        }
    }

    private var accountsSection: some View {
        Section {
            ForEach(account.profiles) { profile in
                profileRow(profile)
            }
            Button("Add Account", systemImage: "person.badge.plus") {
                Task { await account.beginAddingAccount() }
            }
            .tint(settings.accentColor)
            .disabled(!account.canAddAccount)
        } header: {
            Text("Accounts")
        } footer: {
            Text(isDownloading
                 ? "Accounts can't change while songs are downloading."
                 : "Each account has its own library, downloads, history and Recap.")
        }
        .disabled(isDownloading || account.switchingProfileId != nil)
    }

    private func profileRow(_ profile: SavedProfile) -> some View {
        let isCurrent = profile.id == account.currentProfileId
        return Button {
            Task { await account.switchTo(profile) }
        } label: {
            HStack(spacing: 12) {
                AsyncImageView(url: profile.thumbnailUrl)
                    .frame(width: 32, height: 32)
                    .clipShape(Circle())
                Text(profile.name)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if account.switchingProfileId == profile.id {
                    ProgressView()
                } else if isCurrent {
                    Image(systemName: "checkmark")
                        .foregroundStyle(settings.accentColor)
                }
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private var header: some View {
        VStack(spacing: 10) {
            if account.isLoggedIn {
                Button {
                    isEditingPicture = true
                } label: {
                    AccountAvatar(size: 96).overlay(alignment: .bottomTrailing) {
                        Image(systemName: "pencil")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.primary)
                            .frame(width: 32, height: 32)
                            .glassEffect(.regular, in: Circle())
                    }
                }
                .buttonStyle(ZoomPressStyle())
                .accessibilityLabel("Change Profile Picture")
            } else {
                AccountAvatar(size: 96)
            }
            Text(account.isLoggedIn ? account.accountName : "Not Signed In")
                .font(.title2.weight(.bold))
                .lineLimit(1)
            Text(account.isLoggedIn ? "YouTube Music" : "Recap and badges use this iPhone's history")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 8)
    }

    private func recapRow(_ title: String, icon: String, interval: DateInterval) -> some View {
        Button {
            recapInterval = interval
            showsRecap = true
        } label: {
            HStack {
                Label {
                    Text(title).foregroundStyle(.primary)
                } icon: {
                    Image(systemName: icon)
                }
                Spacer()
                Image(systemName: "play.fill")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .tint(settings.accentColor)
    }
}

// MARK: - Badges

/// A badge's sticker, or its empty place in grey until it's earned.
private struct BadgeTile: View {
    let badge: RecapBadge

    var body: some View {
        VStack(spacing: 2) {
            Sticker(art: badge.kind.art, isMissing: !badge.isUnlocked)
                .frame(width: 88, height: 88)
                .accessibilityHidden(true)
            Text(badge.kind.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
            Text(badge.isUnlocked ? "Earned" : badge.progressText)
                .font(.footnote)
                .foregroundStyle(.secondary)
            if !badge.isUnlocked {
                ProgressView(value: badge.progress)
                    .frame(width: 64)
                    .padding(.top, DesignTokens.cardInnerSpacing)
                    .accessibilityHidden(true)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private struct BadgeDetailView: View {
    let badge: RecapBadge

    var body: some View {
        ScrollView {
            VStack(spacing: DesignTokens.rowSpacing) {
                Sticker(art: badge.kind.art, isMissing: !badge.isUnlocked)
                    .frame(width: 188, height: 188)
                    .accessibilityHidden(true)
                Text(badge.kind.name)
                    .font(.bricolage(28, relativeTo: .title))
                    .accessibilityAddTraits(.isHeader)
                Text(badge.kind.summary)
                    .font(.body)
                    .foregroundStyle(.secondary)
                if badge.isUnlocked {
                    Text("Earned").font(.headline)
                } else {
                    ProgressView(value: badge.progress)
                        .frame(width: 220)
                        .accessibilityHidden(true)
                    Text(badge.progressText).font(.headline)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(DesignTokens.screenHPadding)
            .padding(.top, DesignTokens.screenHPadding)
        }
        .scrollBounceBehavior(.basedOnSize)
        .tint(SettingsStore.shared.accentColor)
    }
}
