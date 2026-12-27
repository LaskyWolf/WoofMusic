//
//  ContentSettingsView.swift
//  Trop
//
//  Created by 686udjie on 20/08/2026.
//

import SwiftUI

struct ContentSettingsView: View {
    @Environment(\.settingsStore) private var settings

    static let countries = ["US", "GB", "CA", "AU", "FR", "DE", "ES", "IT", "PT", "JP", "KR", "MX", "BR", "IN"]

    var body: some View {
        @Bindable var settings = settings

        List {
            Section {
                SettingsToggleRow("Hide Explicit Content", icon: "eye.slash", isOn: $settings.hideExplicit)
                SettingsNavigationRow("Blocked Songs and Artists", icon: "nosign") { BlockedContentView() }
            } header: {
                Text("Content Filtering")
            }

            Section {
                SettingsToggleRow("Show Quick Picks", icon: "sparkles", isOn: $settings.showQuickPicks)
                Picker(selection: $settings.quickPicksSize) {
                    ForEach(QuickPicksSize.allCases) { Text($0.rawValue).tag($0) }
                } label: {
                    Label("Size", systemImage: "square.grid.3x3")
                }
                .disabled(!settings.showQuickPicks)
            } header: {
                Text("Home Feed")
            }

            Section {
                SettingsToggleRow("Add Songs to Top", icon: "text.insert", isOn: $settings.addSongsToTop)
            } header: {
                Text("Playlists")
            } footer: {
                Text("Songs you add go above the others, not at the end. Playlists that YouTube Music sorts, such as newest first, keep their order.")
            }

            Section {
                SettingsNavigationRow("Lyrics Providers", icon: "text.quote") {
                    LyricsSettingsView()
                }
            } header: {
                Text("Lyrics")
            }

            Section {
                Picker("Country", selection: $settings.contentCountry) {
                    ForEach(Self.countries, id: \.self) { code in
                        Text(countryName(for: code)).tag(code)
                    }
                }
            } header: {
                Text("Region")
            } footer: {
                Text("Controls the region used for YouTube Music requests.")
            }

            Section {
                SettingsToggleRow("Track Search History", icon: "magnifyingglass", isOn: $settings.trackSearchHistory)
                SettingsToggleRow("Track Play History", icon: "clock.arrow.circlepath", isOn: $settings.trackPlayHistory)
            } header: {
                Text("Privacy")
            } footer: {
                Text("When off, searches and playback are not recorded locally.")
            }

            Section {
                SettingsToggleRow("Sync Artists", icon: "music.mic", isOn: $settings.syncArtists)
                SettingsToggleRow("Sync Playlists", icon: "music.note.list", isOn: $settings.syncPlaylists)
                SettingsToggleRow("Sync Albums", icon: "square.stack", isOn: $settings.syncAlbums)
                SettingsToggleRow("Sync Podcasts", icon: "antenna.radiowaves.left.and.right", isOn: $settings.syncPodcasts)
                SettingsToggleRow("Sync Liked Songs", icon: "heart.fill", isOn: $settings.syncSongs)
            } header: {
                Text("Library Sync")
            } footer: {
                Text("Choose which library sections sync from your YouTube Music account.")
            }
        }
        .navigationTitle("Content")
        .navigationBarTitleDisplayMode(.inline)
        .miniPlayerTracksScroll()
    }

    private func countryName(for code: String) -> String {
        Locale.current.localizedString(forRegionCode: code) ?? code
    }
}
