//
//  PlaybackSpeedDial.swift
//  Trop
//

import SwiftUI

/// Speed dial under the progress bar: the podcast tiles' tuning scale, swiped
/// sideways under a fixed needle, with the presets as buttons below.
struct PlaybackSpeedDial: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let speed = PlaybackSpeed.shared
    @State private var hapticCount = 0
    /// The dial replaces the speed chip, so its header is the way back.
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            header

            SpeedScale(rate: speed.rate) { apply($0) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Playback speed")
                .accessibilityValue(PlaybackSpeed.label(speed.rate))
                .accessibilityAdjustableAction(stepPreset)

            presetRow

            pitchRow
        }
        .foregroundStyle(.white)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .environment(\.colorScheme, .dark)
        .sensoryFeedback(.impact(weight: .light), trigger: hapticCount)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            Button(action: onClose) {
                HStack(spacing: 4) {
                    Text(PlaybackSpeed.label(speed.rate))
                        .font(.title3.weight(.bold).monospacedDigit())
                    Image(systemName: "chevron.up")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white.opacity(0.7))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Playback speed, \(PlaybackSpeed.label(speed.rate))")
            .accessibilityHint("Closes the speed dial")
            SpeedTimeLeft(rate: speed.rate)
            Spacer()
            SpeedKnob(rate: speed.rate)
        }
        .padding(.horizontal, 14)
    }

    private var presetRow: some View {
        HStack(spacing: 6) {
            ForEach(PlaybackSpeed.presets, id: \.self) { presetButton($0) }
        }
    }

    /// The key, a semitone at a time. A tap on the number puts it back.
    private var pitchRow: some View {
        HStack(spacing: 6) {
            Text("Pitch")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.7))
            Spacer()
            pitchButton("minus", change: -1)
            Button { setPitch(0) } label: {
                Text(PlaybackSpeed.pitchLabel(speed.pitch))
                    .font(.callout.weight(.semibold).monospacedDigit())
                    .frame(minWidth: 40, minHeight: 32)
                    .contentShape(Rectangle())
            }
            pitchButton("plus", change: 1)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pitch")
        .accessibilityValue(PlaybackSpeed.pitchLabel(speed.pitch))
        .accessibilityAdjustableAction { setPitch(speed.pitch + ($0 == .increment ? 1 : -1)) }
    }

    private func pitchButton(_ icon: String, change: Int) -> some View {
        Button { setPitch(speed.pitch + change) } label: {
            Image(systemName: icon)
                .font(.caption.weight(.bold))
                .frame(width: 44, height: 32)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(Rectangle())
        }
        .disabled(!PlaybackSpeed.pitches.contains(speed.pitch + change))
    }

    private func setPitch(_ semitones: Int) {
        speed.setPitch(semitones)
        hapticCount &+= 1
    }

    private func presetButton(_ preset: Double) -> some View {
        let isSelected = abs(speed.rate - preset) < 0.001
        return Button {
            withAnimation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.8)) {
                apply(preset, haptic: true)
            }
        } label: {
            Text(PlaybackSpeed.label(preset).dropLast())
                .font(.caption.weight(.semibold))
                .frame(minWidth: 36)
                .padding(.vertical, 5)
                .padding(.horizontal, 6)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isSelected ? SettingsStore.shared.accentColor.opacity(0.55) : .white.opacity(0.1))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(PlaybackSpeed.label(preset))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// VoiceOver swipe up or down: the next or previous preset.
    private func stepPreset(_ direction: AccessibilityAdjustmentDirection) {
        let rate = speed.rate
        let target = direction == .increment
            ? PlaybackSpeed.presets.first(where: { $0 > rate + 0.001 })
            : PlaybackSpeed.presets.last(where: { $0 < rate - 0.001 })
        if let target { apply(target, haptic: true) }
    }

    /// Haptic notch on a preset tap, or when the speed reaches or passes a notch.
    private func apply(_ value: Double, haptic: Bool = false) {
        let old = speed.rate
        speed.set(value)
        let new = speed.rate
        let crossedNotch = PlaybackSpeed.notches.contains { abs($0 - old) > 0.001 && ($0 - old) * ($0 - new) <= 0 }
        if haptic || crossedNotch { hapticCount &+= 1 }
    }
}

/// "32 min left" at the current speed. Its own view so only this text redraws as `currentTime` ticks.
private struct SpeedTimeLeft: View {
    let rate: Double
    private let np = NowPlaying.shared

    var body: some View {
        if np.duration > 0 {
            let seconds = max(0, np.duration - np.currentTime) / rate
            Text("\(Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))) left")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.white.opacity(0.7))
        }
    }
}

/// A small dark knob whose yellow mark turns with the speed. Decoration only.
private struct SpeedKnob: View {
    let rate: Double

    var body: some View {
        let turn = (rate - PlaybackSpeed.lowest) / (PlaybackSpeed.highest - PlaybackSpeed.lowest)
        Circle()
            .fill(RadialGradient(
                colors: [Color(white: 0.36), Color(white: 0.11)],
                center: UnitPoint(x: 0.35, y: 0.3),
                startRadius: 0,
                endRadius: 22
            ))
            .overlay { Circle().strokeBorder(.white.opacity(0.2), lineWidth: 1) }
            .overlay(alignment: .top) {
                Capsule()
                    .fill(TuningScale.needleColor)
                    .frame(width: 2, height: 9)
                    .padding(.top, 3)
            }
            .frame(width: 34, height: 34)
            .rotationEffect(.degrees(turn * 270 - 135))
            .accessibilityHidden(true)
    }
}

/// `TuningScale`'s ticks, one per speed step, moving under a fixed centred
/// needle. Numbers every 0.5×, accent dots at the haptic notches.
private struct SpeedScale: View {
    let rate: Double
    let onChange: (Double) -> Void

    @State private var dragStartRate: Double?

    private static let height: CGFloat = 46
    /// 140 pt per 1×.
    private static let pointsPerUnit = TuningScale.tickSpacing / CGFloat(PlaybackSpeed.step)

    var body: some View {
        let lowest = PlaybackSpeed.lowest
        let stepCount = Int(((PlaybackSpeed.highest - lowest) / PlaybackSpeed.step).rounded())
        let spacing = TuningScale.tickSpacing
        let perUnit = Self.pointsPerUnit
        let width = CGFloat(stepCount) * spacing + 1
        let notchXs = PlaybackSpeed.notches.map { CGFloat($0 - lowest) * perUnit }
        let numbers = Array(stride(from: lowest, through: PlaybackSpeed.highest, by: 0.5))

        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    var ticks = Path()
                    for i in 0...stepCount {
                        // Every fifth tick (0.25×) is full height, like `TuningScale`.
                        let height: CGFloat = i % 5 == 0 ? 20 : 10
                        ticks.addRect(CGRect(x: CGFloat(i) * spacing, y: size.height - height, width: 1, height: height))
                    }
                    context.fill(ticks, with: .color(.white.opacity(0.4)))
                    var dots = Path()
                    for x in notchXs {
                        dots.addEllipse(in: CGRect(x: x - 2, y: 15, width: 5, height: 5))
                    }
                    context.fill(dots, with: .color(SettingsStore.shared.accentColor))
                }
                ForEach(numbers, id: \.self) { value in
                    Text(value.formatted(.number.precision(.fractionLength(0...1))))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                        .position(x: CGFloat(value - lowest) * perUnit, y: 6)
                }
            }
            .frame(width: width, height: Self.height)
            .offset(x: geo.size.width / 2 - CGFloat(rate - lowest) * perUnit)
        }
        .frame(height: Self.height)
        .clipped()
        .mask { Self.edgeFade }
        .overlay {
            Capsule()
                .fill(TuningScale.needleColor)
                .frame(width: 2)
                .shadow(color: TuningScale.needleColor.opacity(0.9), radius: 3)
        }
        .contentShape(Rectangle())
        .gesture(scrub)
    }

    /// Fades the scale out at both edges.
    private static var edgeFade: some View {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0),
                .init(color: .white, location: 0.12),
                .init(color: .white, location: 0.88),
                .init(color: .clear, location: 1)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    private var scrub: some Gesture {
        let perUnit = Self.pointsPerUnit
        return DragGesture(minimumDistance: 2)
            .onChanged { value in
                let start = dragStartRate ?? rate
                if dragStartRate == nil { dragStartRate = rate }
                // Dragging left brings higher speeds under the needle.
                onChange(start - Double(value.translation.width / perUnit))
            }
            .onEnded { _ in dragStartRate = nil }
    }
}
