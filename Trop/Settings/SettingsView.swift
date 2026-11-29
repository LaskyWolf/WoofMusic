//
//  SettingsView.swift
//  Trop
//
//  Created by 686udjie on 16/07/2026.
//

import SwiftUI

struct SettingsView: View {
    private let account = AccountState.shared
    @Environment(SettingsStore.self) private var settings
    @State private var showsDiagnostics = false

    var body: some View {
        List {
            Section {
                accountRow
            }

            Section {
                SettingsNavigationRow("Appearance", icon: "paintpalette") {
                    AppearanceSettingsView()
                }
            } header: {
                Text("Appearance")
            }

            Section {
                SettingsNavigationRow("Player", icon: "play.circle") {
                    PlayerSettingsView()
                }
                SettingsNavigationRow("Downloads", icon: "arrow.down.to.line") {
                    DownloadSettingsView()
                }
            } header: {
                Text("Playback & Offline")
            }

            Section {
                SettingsNavigationRow("Content", icon: "globe") {
                    ContentSettingsView()
                }
            } header: {
                Text("Content")
            }

            Section {
                SettingsNavigationRow("Settings Sync", icon: "arrow.triangle.2.circlepath") {
                    SyncSettingsView()
                }
            } header: {
                Text("Sync")
            }

            Section {
                SettingsNavigationRow("Integrations", icon: "puzzlepiece.extension") {
                    IntegrationsSettingsView()
                }
            } header: {
                Text("Integrations")
            }
        }
        .listSectionSpacing(.compact)
        .scrollBounceBehavior(.basedOnSize)
        .navigationDestination(isPresented: $showsDiagnostics) { DiagnosticsView() }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .miniPlayerTracksScroll()
    }

    /// Opens the profile: sign in or out, the picture, Woof Recap and badges.
    private var accountRow: some View {
        NavigationLink {
            ProfileView()
        } label: {
            HStack(spacing: 14) {
                AccountAvatar(size: 48)

                VStack(alignment: .leading, spacing: 2) {
                    Text(account.isLoggedIn ? account.accountName : "Not Signed In")
                        .font(.headline)
                        .lineLimit(1)
                    Text(account.isLoggedIn ? "YouTube Music" : "Sign in to sync your library")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if let version = AppUpdater.shared.availableVersion {
                    Spacer(minLength: 0)
                    Text("Update \(version)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(settings.accentColor)
                }
            }
            .padding(.vertical, 4)
        }
        // Hidden: a long press opens Diagnostics.
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.8).onEnded { _ in showsDiagnostics = true })
        .sensoryFeedback(.impact(weight: .medium), trigger: showsDiagnostics) { _, isShown in isShown }
        .accessibilityAction(named: "Diagnostics") { showsDiagnostics = true }
    }
}
