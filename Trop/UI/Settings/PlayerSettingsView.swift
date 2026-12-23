//
//  PlayerSettingsView.swift
//  Trop
//
//  Created by 686udjie on 20/08/2026.
//

import SwiftUI

struct PlayerSettingsView: View {
    @Environment(\.settingsStore) private var settings

    var body: some View {
        @Bindable var settings = settings

        List {
            Section {
                SettingsNavigationRow("Equalizer", icon: "slider.vertical.3") {
                    EqualizerView()
                }
            } header: {
                Text("Equalizer")
            } footer: {
                Text("Adjust the sound with presets or a custom curve.")
            }

            Section {
                SettingsPickerRow("Audio Quality", icon: "waveform", selection: $settings.audioQuality)
                SettingsToggleRow("Audio Normalization", icon: "speaker.wave.2", isOn: $settings.audioNormalization)
                SettingsToggleRow("Gapless Playback", icon: "arrow.right.arrow.left", isOn: $settings.gaplessPlayback)
            } header: {
                Text("Audio")
            }

            Section {
                SettingsNavigationRow("TV Sign-In", icon: "tv") { TVSignInView() }
            } footer: {
                Text("For YouTube Premium audio quality.")
            }

            transitionsSection

            Section {
                SettingsToggleRow("Autoplay Similar", icon: "infinity", isOn: $settings.autoplaySimilar)
                SettingsToggleRow("Infinite Radio", icon: "dot.radiowaves.left.and.right", isOn: $settings.infiniteRadio)
                SettingsToggleRow("Persist Queue", icon: "clock.arrow.circlepath", isOn: $settings.persistQueue)
            } header: {
                Text("Queue")
            } footer: {
                Text("""
                    Infinite Radio adds more songs when a radio has 5 left. \
                    Persist Queue restores your queue, shuffle, and repeat state when the app relaunches.
                    """)
            }

            Section {
                SettingsToggleRow("Persistent Play/Pause", icon: "pause.circle", isOn: $settings.persistentPlayPause)
            } header: {
                Text("Playback")
            } footer: {
                Text("On: if the player is paused, a new song you pick stays paused. Off: the new song starts playing.")
            }

            Section {
                SettingsToggleRow("Never Show Videos", icon: "photo", isOn: $settings.hideVideos)
            } header: {
                Text("Music Videos")
            } footer: {
                Text("Music videos play as songs and show their picture as a cover. Off: Show Video in the full player's ⋯ menu shows the video.")
            }

            Section {
                SettingsToggleRow("Swipe Artwork to Skip", icon: "hand.draw", isOn: $settings.artworkSwipeNavigation)
            } header: {
                Text("Gestures")
            } footer: {
                Text("Swipe left or right on the artwork in the full player to play the next or previous song.")
            }
        }
        .navigationTitle("Player")
        .navigationBarTitleDisplayMode(.inline)
        .miniPlayerTracksScroll()
    }

    private var transitionsSection: some View {
        @Bindable var settings = settings
        return Section {
            SettingsToggleRow("AutoMix", icon: "dial.medium", isOn: $settings.autoMixEnabled)
            if settings.autoMixEnabled {
                LabeledContent {
                    Slider(value: $settings.transitionEffects, in: 0...1, step: 0.05)
                        .frame(maxWidth: 180)
                } label: {
                    Text("Transition Effects \(Int((settings.transitionEffects * 100).rounded())) %")
                        .monospacedDigit()
                }
            }
            SettingsToggleRow("Smart Crossfade", icon: "waveform.path", isOn: $settings.crossfadeEnabled)
            if settings.crossfadeEnabled {
                LabeledContent {
                    Slider(value: $settings.crossfadeSeconds, in: 1...12, step: 1)
                        .frame(maxWidth: 180)
                } label: {
                    Text("Fade \(Int(settings.crossfadeSeconds)) s")
                        .monospacedDigit()
                }
            }
            SettingsToggleRow("Fade When Switching Songs", icon: "arrow.triangle.swap", isOn: $settings.fadeOnSwitch)
        } header: {
            Text("Transitions")
        } footer: {
            // swiftlint:disable:next line_length
            Text("""
                AutoMix blends songs like a DJ: it matches their tempo, keeps the beats together and swaps the bass on the bar. \
                Songs without a steady beat get a Smart Crossfade instead. \
                Smart Crossfade fades into the next song where the current one winds down. \
                Fade When Switching Songs blends into a song you pick while another one plays.
                """)
        }
    }
}
