//
//  PlayerComponents.swift
//  Trop
//
//  Created by 686udjie on 13/07/2026.
//

import SwiftUI
import AVKit
import AVFoundation
import Combine

// MARK: - ProgressBar
struct ProgressBar: View {
    @Binding var progress: Float
    let accentColor: Color
    let isPlaying: Bool
    let onEditingChanged: (Bool) -> Void
    @GestureState private var isScrubbing = false
    @State private var didStartEditing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let trackInset: CGFloat = isScrubbing ? 0 : 9
            let trackWidth = max(0, width - trackInset * 2)
            let elapsedWidth = max(0, min(trackWidth, trackWidth * CGFloat(progress)))
            let trackHeight: CGFloat = isScrubbing ? 17 : 7

            ZStack(alignment: .leading) {
                // Remaining track (unwatched)
                Capsule()
                    .fill(.white.opacity(0.15))
                    .frame(height: trackHeight)

                // Elapsed track (watched, marked)
                Capsule()
                    .fill(.white.opacity(isScrubbing ? 1 : 0.8))
                    .frame(width: elapsedWidth, height: trackHeight)
            }
            .padding(.horizontal, trackInset)
            .animation(.easeInOut(duration: resizeDuration), value: isScrubbing)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(scrub(width: width))
            .onChange(of: isScrubbing) { _, scrubbing in
                // A cancelled drag (e.g. the sheet takes over the touch) never
                // calls onEnded; finish the edit here so the bar doesn't freeze.
                if !scrubbing, didStartEditing {
                    didStartEditing = false
                    onEditingChanged(false)
                }
            }
        }
        .frame(height: 32)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(Int(progress * 100))%")
        .accessibilityAdjustableAction { direction in
            onEditingChanged(true)
            progress = Self.stepped(progress, increment: direction == .increment)
            onEditingChanged(false)
        }
    }

    private var resizeDuration: Double {
        Self.resizeSeconds(reduceMotion: reduceMotion, isScrubbing: isScrubbing)
    }

    static func resizeSeconds(reduceMotion: Bool, isScrubbing: Bool) -> Double {
        if reduceMotion { return 0.12 }
        return isScrubbing ? 0.4 : 0.3
    }

    /// One VoiceOver swipe moves the position by 5%, kept between 0 and 1.
    static func stepped(_ progress: Float, increment: Bool) -> Float {
        min(1, max(0, progress + (increment ? 0.05 : -0.05)))
    }

    /// Where a finger at `x` sits on a bar `width` wide, from 0 to 1.
    static func fraction(x: CGFloat, width: CGFloat) -> Float {
        Float(width > 0 ? max(0, min(1, x / width)) : 0)
    }

    private func scrub(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isScrubbing) { _, active, _ in active = true }
            .onChanged { value in
                // Tell the parent once per drag, then just move the bar.
                if !didStartEditing {
                    didStartEditing = true
                    Haptics.selection()
                    onEditingChanged(true)
                }
                progress = Self.fraction(x: value.location.x, width: width)
            }
            .onEnded { _ in
                didStartEditing = false
                Haptics.selection()
                onEditingChanged(false)
            }
    }
}

/// Play/pause icon that turns into a spinner when a song takes longer than
/// `spinnerDelay` to load. Shorter loads keep the icon unchanged.
struct PlayPauseGlyph: View {
    let isPlaying: Bool
    let size: CGFloat
    var color: Color?

    static let spinnerDelay: Duration = .milliseconds(500)

    @State private var showsSpinner = false
    /// `isPlaying` from when the load started, so a quick skip doesn't flicker the icon.
    @State private var playingBeforeLoad: Bool?

    private var style: AnyShapeStyle {
        color.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.tint)
    }

    /// Every caller shows the now-playing item, so a podcast episode swaps
    /// play/pause for a microphone: on while playing, crossed out while paused.
    private func symbol(playing: Bool) -> String {
        Self.symbol(playing: playing, musicVideoType: NowPlaying.shared.musicVideoType)
    }

    static func symbol(playing: Bool, musicVideoType: String?) -> String {
        if musicVideoType == "MUSIC_VIDEO_TYPE_PODCAST_EPISODE" {
            return playing ? "mic.fill" : "mic.slash.fill"
        }
        return playing ? "pause.fill" : "play.fill"
    }

    var body: some View {
        let isLoading = NowPlaying.shared.isLoadingTrack
        ZStack {
            if showsSpinner {
                ProgressView()
                    .progressViewStyle(.circular)
                    .controlSize(.regular)
                    .scaleEffect(size / 20)
                    .tint(color)
                    .transition(.opacity)
            } else {
                // A moon replaces the button while the sleep timer animation plays.
                let shownPlaying = playingBeforeLoad ?? isPlaying
                MorphingGlyph(systemName: SleepTimer.shared.isCelebrating ? "moon.fill" : symbol(playing: shownPlaying))
                    .font(.system(size: size))
                    .glyphMotion(shownPlaying ? .pauseStamp(size: size) : .playShoot(size: size), trigger: shownPlaying)
                    .foregroundStyle(style)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: showsSpinner)
        .task(id: isLoading) {
            guard isLoading else {
                showsSpinner = false
                playingBeforeLoad = nil
                return
            }
            playingBeforeLoad = isPlaying
            try? await Task.sleep(for: Self.spinnerDelay)
            if !Task.isCancelled { showsSpinner = true }
        }
    }
}

// MARK: - PlaybackControlsRow
struct PlayerPlayPauseButton: View {
    let isPlaying: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            PlayPauseGlyph(isPlaying: isPlaying, size: 42, color: .white)
                .frame(width: 68, height: 68)
                .contentShape(Circle())
        }
        .buttonStyle(IconPressStyle(disc: .white))
        .frame(width: 80, height: 80)
        .accessibilityLabel(isPlaying ? "Pause" : "Play")
    }
}

struct PlaybackControlsRow: View {
    let isPlaying: Bool
    let hasPrevious: Bool
    let hasNext: Bool

    let onPrevious: () -> Void
    let onPlayPause: () -> Void
    let onNext: () -> Void
    /// The karaoke mascot or the radio antenna stands in its place.
    var hidesPlayPause = false
    @State private var previousAnimation = 0
    @State private var nextAnimation = 0

    var body: some View {
        // A centered group with fixed gaps, not spread over the whole width.
        HStack(spacing: 24) {
            Button {
                previousAnimation &+= 1
                Haptics.impact()
                onPrevious()
            } label: {
                AnimatedSkipLabel(backwards: true, trigger: previousAnimation)
                    .foregroundStyle(.white)
            }
            .buttonStyle(PlayerSkipButtonStyle())
            .disabled(!hasPrevious)
            .opacity(hasPrevious ? 1 : 0.3)
            .accessibilityLabel("Previous")

            PlayerPlayPauseButton(isPlaying: isPlaying, action: { Haptics.impact(); onPlayPause() })
                // Turns edge-on, like a coin, while the stand-in turns face-up in its place.
                .rotation3DEffect(.degrees(hidesPlayPause ? -90 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                .opacity(hidesPlayPause ? 0 : 1)
                .allowsHitTesting(!hidesPlayPause)

            Button {
                nextAnimation &+= 1
                Haptics.impact()
                onNext()
            } label: {
                AnimatedSkipLabel(backwards: false, trigger: nextAnimation)
                    .foregroundStyle(.white)
            }
            .buttonStyle(PlayerSkipButtonStyle())
            .disabled(!hasNext)
            .opacity(hasNext ? 1 : 0.3)
            .accessibilityLabel("Next")
        }
    }
}

private struct PlayerSkipButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: 68, height: 68)
            .background(.white.opacity(configuration.isPressed ? 0.12 : 0), in: Circle())
            .contentShape(Circle())
            .scaleEffect(reduceMotion || !configuration.isPressed ? 1 : 0.85)
            .animation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

// MARK: - SecondaryActionsRow
struct SecondaryActionsRow: View {
    @Binding var showQueue: Bool
    @Binding var isRepeatOn: Bool
    var showLyrics: Binding<Bool>? = nil
    var showComments: Binding<Bool>? = nil

    var body: some View {
        HStack(spacing: 0) {
            if let showLyrics {
                PanelToggle(
                    isOn: showLyrics, symbol: "quote.bubble", glyph: .bubblePop,
                    label: showLyrics.wrappedValue ? "Close lyrics" : "Open lyrics"
                )
                .frame(maxWidth: .infinity)
            }

            if let showComments {
                PanelToggle(
                    isOn: showComments, symbol: showComments.wrappedValue ? "text.bubble.fill" : "text.bubble", glyph: .bubblePop,
                    label: showComments.wrappedValue ? "Close comments" : "Open comments"
                )
                .frame(maxWidth: .infinity)
            }

            PlayerAirPlayControl()
                .frame(maxWidth: .infinity)

            // Queue + Repeat stacked like Apple Music: repeat sits at the queue's top-right.
            ZStack(alignment: .topTrailing) {
                PanelToggle(isOn: $showQueue, symbol: "list.bullet", glyph: .stackIn, label: "Queue")

                repeatButton
                .offset(x: 4, y: -4)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 16)
    }

    private var repeatButton: some View {
        Button {
            isRepeatOn.toggle()
        } label: {
            Image(systemName: isRepeatOn ? "repeat.1" : "repeat")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(isRepeatOn ? .white : .white.opacity(0.7))
                .contentTransition(.symbolEffect(.replace))
                .glyphMotion(isRepeatOn ? .repeatOneTurn : .repeatTurn, trigger: isRepeatOn)
                .frame(width: 22, height: 22)
                .background(isRepeatOn ? Circle().fill(.white.opacity(0.15)) : Circle().fill(.clear))
        }
        .buttonStyle(IconPressStyle(disc: .white))
        .sensoryFeedback(.selection, trigger: isRepeatOn)
        .accessibilityLabel("Repeat this song")
        .accessibilityValue(isRepeatOn ? "On" : "Off")
    }
}

/// A player panel button: white and on a disc while its panel is open.
private struct PanelToggle: View {
    @Binding var isOn: Bool
    let symbol: String
    let glyph: GlyphScript
    let label: String

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(isOn ? .white : .white.opacity(0.7))
                .glyphMotion(isOn ? glyph : nil, trigger: isOn)
                .frame(width: 44, height: 44)
                .background(isOn ? Circle().fill(.white.opacity(0.15)) : Circle().fill(.clear))
        }
        .buttonStyle(IconPressStyle(disc: .white))
        .accessibilityLabel(label)
    }
}

/// Output button: a menu to play through AirPlay or on a Google Cast device.
struct PlayerAirPlayControl: View {
    @State private var output = Self.currentOutput
    @State private var routePicker = AirPlayRoutePicker()
    private var cast: CastController { .shared }

    private static var currentOutput: String? {
        AVAudioSession.sharedInstance().currentRoute.outputs.first?.uid
    }

    var body: some View {
        Menu {
            Button {
                routePicker.present()
            } label: {
                Label("AirPlay", systemImage: "airplayaudio")
            }
            Button {
                cast.presentPicker()
            } label: {
                // The Cast icon shipped with the Cast SDK.
                Label {
                    Text(cast.deviceName ?? "Google Cast")
                } icon: {
                    Image(cast.isCasting ? "GoogleCastConnected" : "GoogleCast")
                }
            }
        } label: {
            Group {
                if cast.isCasting {
                    Image("GoogleCastConnected")
                } else {
                    Image(systemName: "airplayaudio")
                        .font(.title3)
                }
            }
            // Moves when the output changes: another AirPlay route or a Cast device.
            .glyphMotion(.routeShift, trigger: cast.isCasting ? cast.deviceName : output)
            .foregroundStyle(cast.isCasting ? .white : .white.opacity(0.7))
            .frame(width: 44, height: 44)
            .contentShape(Circle())
        }
        // The system picker needs a view on screen to present from.
        .background(AirPlayButton(picker: routePicker.view).allowsHitTesting(false))
        .accessibilityLabel(cast.isCasting ? "Google Cast" : "AirPlay")
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: DispatchQueue.main)) { _ in
            output = Self.currentOutput
        }
    }
}

/// Holds an AVRoutePickerView so a menu item can open the AirPlay picker.
@MainActor
final class AirPlayRoutePicker {
    let view: AVRoutePickerView = {
        let picker = AVRoutePickerView()
        picker.tintColor = .clear
        picker.activeTintColor = .clear
        picker.prioritizesVideoDevices = false
        return picker
    }()

    /// Taps the picker's own button, as AVRoutePickerView has no call to open it; waits for the menu to close first.
    func present() {
        Task { @MainActor [view] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let control = Self.firstControl(in: view) else {
                Log.player.error("AirPlay picker has no button to tap")
                return
            }
            // iOS 26 wires the picker to the primary action; older systems to touch up.
            let event: UIControl.Event = control.allControlEvents.contains(.primaryActionTriggered) ? .primaryActionTriggered : .touchUpInside
            control.sendActions(for: event)
        }
    }

    private static func firstControl(in view: UIView) -> UIControl? {
        for subview in view.subviews {
            if let control = subview as? UIControl { return control }
            if let control = firstControl(in: subview) { return control }
        }
        return nil
    }
}

// MARK: - AirPlayButton
struct AirPlayButton: UIViewRepresentable {
    let picker: AVRoutePickerView

    func makeUIView(context: UIViewRepresentableContext<Self>) -> AVRoutePickerView {
        picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: UIViewRepresentableContext<Self>) {}
}
