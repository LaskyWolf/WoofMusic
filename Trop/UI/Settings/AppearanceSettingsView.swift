//
//  AppearanceSettingsView.swift
//  Trop
//
//  Created by 686udjie on 20/08/2026.
//

import SwiftUI

struct AppearanceSettingsView: View {
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        @Bindable var settings = settings

        List {
            Section {
                SettingsPickerRow("Theme Mode", icon: "sun.max", selection: $settings.themeMode)
            } header: {
                Text("Theme")
            } footer: {
                Text("Choose how the app follows your device appearance.")
            }

            Section {
                AccentFamilyPicker(selection: settings.accentName, pick: applyAppIcon)
                    .padding(.vertical, 4)
                SettingsToggleRow("Match Artwork", icon: "photo.artframe", isOn: $settings.matchArtwork)
            } header: {
                Text("Accent Color")
            } footer: {
                Text("Applies to buttons, highlights, and selected items. Match Artwork takes the colour from the playing song's cover.")
            }

            Section {
                SettingsToggleRow("Cover Colors on Pages", icon: "paintpalette", isOn: $settings.coverPages)
                SettingsToggleRow("Title Fonts", icon: "textformat", isOn: $settings.titleFonts)
                SettingsToggleRow("Animated Covers", icon: "play.square.stack", isOn: $settings.animatedCovers)
            } header: {
                Text("Covers")
            } footer: {
                // swiftlint:disable:next line_length
                Text("Albums, playlists, artists, podcasts and Downloads take their colours from the cover. Title Fonts gives each page a font that fits its title and genre. Animated covers come from Apple Music, for albums that have one, and download over Wi-Fi.")
            }

            Section {
                SettingsPickerRow("Player Style", icon: "play.rectangle", selection: $settings.playerStyle)
                SettingsPickerRow("Player Background", icon: "photo", selection: $settings.playerBackgroundStyle)
            } header: {
                Text("Player")
            } footer: {
                Text("Immersive spreads the cover behind the controls. Card shows it as a square on one colour from the cover.")
            }

            Section {
                SettingsPickerRow("Library Layout", icon: "square.grid.2x2", selection: $settings.libraryLayout)
            } header: {
                Text("Library")
            }

            Section {
                SettingsPickerRow("Lyrics Alignment", icon: settings.lyricsAlignment.iconName, selection: $settings.lyricsAlignment)
            } header: {
                Text("Lyrics")
            }

            Section {
                Picker("Default Tab", selection: $settings.defaultTab) {
                    Text("Home").tag(0)
                    Text("Library").tag(1)
                    Text("Explore").tag(2)
                    Text("Search").tag(3)
                }
                Toggle(isOn: $settings.leftHandedTabBar) {
                    Label("Left-Handed Tab Bar", systemImage: "hand.point.left")
                }
            } header: {
                Text("General")
            } footer: {
                Text("Puts Search on the left, closer to your left thumb. Home, Library and Explore keep their order.")
            }
        }
        .id(settings.accentName)
        .tint(settings.accentColor)
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
        .miniPlayerTracksScroll()
    }

    /// Applies the selected accent and selects its bundled alternate app icon.
    private func applyAppIcon(for preset: AccentPreset) {
        settings.accentName = preset.name

        guard UIApplication.shared.supportsAlternateIcons else { return }
        let target = preset.alternateIconName
        guard UIApplication.shared.alternateIconName != target else { return }

        UIApplication.shared.setAlternateIconName(target) { error in
            if let error {
                Log.settings.error("Failed to set alternate icon '\(target ?? "nil")': \(error)")
            }
        }
    }
}
