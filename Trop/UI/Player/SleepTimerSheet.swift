//
//  SleepTimerSheet.swift
//  Trop
//

import SwiftUI

/// A countdown wheel with Cancel and Start, like the Clock app's timer,
/// plus an End of Song option.
struct SleepTimerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var duration: TimeInterval
    /// Measured height of the sheet's content; the first value is replaced on the first layout.
    @State private var contentHeight: CGFloat = 520
    @State private var sessionStart: Task<Void, Never>?
    @State private var sessionFailed = false

    private static let lastMinutesKey = "sleepTimerLastMinutes"
    private static let defaultMinutes = 15

    init() {
        let saved = UserDefaults.standard.integer(forKey: Self.lastMinutesKey)
        let minutes = SleepTimer.shared.minutes ?? (saved > 0 ? saved : Self.defaultMinutes)
        _duration = State(initialValue: TimeInterval(minutes * 60))
    }

    var body: some View {
        let timer = SleepTimer.shared
        let minutes = Int(duration / 60)
        // Scrolls only when it doesn't fit, as in landscape.
        ScrollView {
        VStack(spacing: 20) {
            header

            if timer.isActive {
                SleepTimerStatus(timer: timer)
            }

            CountdownPicker(duration: $duration)
                .frame(maxWidth: .infinity)

            HStack {
                ClockRoundButton(title: "Cancel", systemImage: "xmark", isAccent: false) {
                    timer.cancel()
                }
                .disabled(!timer.isActive)
                Spacer()
                ClockRoundButton(title: "Start", systemImage: "play.fill", isAccent: true) {
                    UserDefaults.standard.set(minutes, forKey: Self.lastMinutesKey)
                    timer.start(minutes: minutes)
                    dismiss()
                }
                .disabled(minutes < 1)
            }

            Button {
                timer.stopAtSongEnd()
                dismiss()
            } label: {
                Label("End of Song", systemImage: "music.note")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityAddTraits(timer.stopsAtSongEnd ? .isSelected : [])
            // Without music there is no song to wait for.
            .disabled(!NowPlaying.shared.isBarPresented)

            sleepSession(minutes: minutes)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 20)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { height in
            contentHeight = height
        }
        }
        .scrollBounceBehavior(.basedOnSize)
        // As tall as the content, so nothing is left empty under End of Song;
        // large stays available for big Dynamic Type sizes.
        .appSheetChrome([.height(contentHeight), .large])
        .onDisappear { sessionStart?.cancel() }
    }

    /// Starts calm music for the chosen time, or ends it.
    @ViewBuilder
    private func sleepSession(minutes: Int) -> some View {
        VStack(spacing: 8) {
            if SettingsStore.shared.isSleeping {
                Button {
                    SleepSession.end()
                    dismiss()
                } label: {
                    Label("End Sleep Session", systemImage: "stop.fill").frame(maxWidth: .infinity)
                }
            } else {
                Button { startSession(minutes: minutes) } label: {
                    HStack(spacing: 8) {
                        if sessionStart != nil { ProgressView() } else { Image(systemName: "moon.zzz") }
                        Text("Sleep Session")
                    }
                    .frame(maxWidth: .infinity)
                }
                .disabled(sessionStart != nil || minutes < 1)
            }
            Text(sessionFailed
                ? "No sleep music found. Check your connection and try again."
                : "Plays calm music for the time above, then fades out. It doesn't count in your history.")
                .font(.footnote)
                .foregroundStyle(sessionFailed ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                .multilineTextAlignment(.center)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }

    private func startSession(minutes: Int) {
        UserDefaults.standard.set(minutes, forKey: Self.lastMinutesKey)
        sessionFailed = false
        sessionStart = Task {
            do {
                try await SleepSession.start(minutes: minutes)
                dismiss()
            } catch {
                if !error.isCancellation {
                    Log.player.error("Sleep session failed: \(error)")
                    sessionFailed = true
                }
            }
            sessionStart = nil
        }
    }

    /// Inline title, in place of a navigation bar, so the measured height covers
    /// the whole sheet. No Done: picking a time closes it, and so does a swipe down.
    private var header: some View {
        Text("Sleep Timer")
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
    }
}

/// One line saying the timer runs and when it pauses playback.
private struct SleepTimerStatus: View {
    let timer: SleepTimer

    var body: some View {
        Group {
            if let endsAt = timer.endsAt {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Label {
                        Text("\(DurationFormat.playbackTime(endsAt.timeIntervalSince(context.date).rounded(.up))) left · pauses at \(endsAt.formatted(date: .omitted, time: .shortened))")
                            .monospacedDigit()
                    } icon: {
                        Image(systemName: "moon.zzz.fill")
                    }
                }
            } else {
                Label("Pauses when this song ends", systemImage: "moon.zzz.fill")
            }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.tint)
    }
}

/// The Clock app's round timer button: a tinted disc.
private struct ClockRoundButton: View {
    let title: String
    let systemImage: String
    let isAccent: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title2.weight(.semibold))
                .foregroundStyle(isAccent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .frame(width: 72, height: 72)
                .background(disc)
                .contentShape(Circle())
        }
        .buttonStyle(IconPressStyle(motion: .pop))
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityLabel(title)
    }

    @ViewBuilder private var disc: some View {
        if isAccent {
            Circle().fill(.tint).opacity(0.22)
        } else {
            Circle().fill(Color(.tertiarySystemFill))
        }
    }
}

/// UIDatePicker in countdown mode: the Clock app's hours and min wheels.
/// It never goes below one minute.
private struct CountdownPicker: UIViewRepresentable {
    @Binding var duration: TimeInterval

    func makeUIView(context: Context) -> UIDatePicker {
        let picker = UIDatePicker()
        picker.datePickerMode = .countDownTimer
        picker.preferredDatePickerStyle = .wheels
        picker.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        // Set after the first layout pass: a countdown picker configured
        // before it is on screen skips its first value change.
        let initial = duration
        Task { @MainActor in picker.countDownDuration = initial }
        return picker
    }

    func updateUIView(_ picker: UIDatePicker, context: Context) {
        context.coordinator.duration = $duration
    }

    func makeCoordinator() -> Coordinator { Coordinator(duration: $duration) }

    final class Coordinator: NSObject {
        var duration: Binding<TimeInterval>

        init(duration: Binding<TimeInterval>) { self.duration = duration }

        @objc func changed(_ sender: UIDatePicker) {
            duration.wrappedValue = sender.countDownDuration
        }
    }
}
