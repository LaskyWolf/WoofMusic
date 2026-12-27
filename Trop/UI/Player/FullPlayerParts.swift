//
//  FullPlayerParts.swift
//  Trop
//
//  Smaller views of the full player, each redrawing on its own.
//

import SwiftUI

/// A gradient whose colours animate, which a `LinearGradient`'s don't. It's never see-through:
/// the player's own background is clear, so the app would show.
struct PlayerGradient: View {
    let top: Color
    let bottom: Color
    /// How far down it reaches the bottom colour.
    var end: CGFloat = 1

    var body: some View {
        bottom.overlay {
            top.mask {
                LinearGradient(
                    stops: [.init(color: .black, location: 0), .init(color: .clear, location: end)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
    }
}

extension View {
    /// The player's small speed button, filled with the accent colour when on.
    func playerChip(isOn: Bool) -> some View {
        font(.caption2.weight(.bold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(Capsule().fill(isOn ? SettingsStore.shared.accentColor.opacity(0.55) : .white.opacity(0.14)))
            .overlay { Capsule().strokeBorder(isOn ? SettingsStore.shared.accentColor : .white.opacity(0.2), lineWidth: 1) }
            .padding(.vertical, 4)
            .padding(.horizontal, 8)
            .tapArea(outset: 8)
    }
}

final class CoverFrameBox {
    var rect: CGRect = .zero
}

/// The current lyric line under the title. Its own view so only this line,
/// not the whole player, redraws as `currentTime` ticks.
struct PlayerLyricPreview: View {
    let lines: [LyricLine]
    var font: Font?

    @Environment(SettingsStore.self) private var settings
    private let np = NowPlaying.shared

    private var activeLyricText: String? {
        guard let firstLine = lines.first else { return nil }
        let lyricTime = np.currentTime + settings.lyricsOffsetSeconds
        return lines.last { line in
            guard let startTime = line.startTime else { return false }
            return startTime <= lyricTime
        }?.text ?? firstLine.text
    }

    var body: some View {
        Group {
            if let activeLyricText {
                Text(activeLyricText)
                    .font(font ?? .subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.82))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .multilineTextAlignment(settings.lyricsAlignment.multilineTextAlignment)
                    .frame(maxWidth: .infinity, alignment: settings.lyricsAlignment.textAlignment)
                    .padding(.horizontal, 32)
                    .padding(.bottom, 2)
                    .accessibilityLabel("Current lyric: \(activeLyricText)")
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 33, alignment: .bottom)
        .allowsHitTesting(false)
    }
}

/// Progress bar and time labels. Its own view so only this part, not the
/// whole player, redraws as `currentTime` ticks.
struct PlayerProgressSection: View {
    /// The open dial stands in for the chip.
    let hidesChip: Bool
    let onChipTap: () -> Void

    private let player = PlayerController.shared
    private let np = NowPlaying.shared
    private let speed = PlaybackSpeed.shared
    @State private var editingProgress: Float = 0
    @State private var isEditingSlider = false

    var body: some View {
        let elapsed = isEditingSlider ? TimeInterval(editingProgress) * np.duration : np.currentTime
        let rate = speed.rate
        VStack(spacing: 6) {
            ProgressBar(
                progress: Binding(
                    get: { isEditingSlider ? editingProgress : np.progress },
                    set: { editingProgress = $0 }
                ),
                accentColor: np.dominantColors.first ?? .white,
                isPlaying: np.isPlaying,
                onEditingChanged: { editing in
                    if !editing {
                        player.seek(to: TimeInterval(editingProgress) * np.duration)
                    }
                    isEditingSlider = editing
                }
            )

            HStack {
                Text(DurationFormat.playbackTime(elapsed))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.6))

                Spacer()

                // Away from 1×: the time left at that speed.
                Text(rate == 1
                    ? DurationFormat.playbackTime(np.duration)
                    : "−\(DurationFormat.playbackTime(max(0, np.duration - elapsed) / rate))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.6))
            }
            // The dial takes the chip's place while open; its header closes it.
            .overlay {
                speedChip(rate: rate)
                    .scaleEffect(hidesChip ? 0.6 : 1)
                    .opacity(hidesChip ? 0 : 1)
                    .allowsHitTesting(!hidesChip)
            }
        }
        .padding(.horizontal, 32)
    }

    /// Shows the speed and opens the dial; accent-filled away from 1×.
    private func speedChip(rate: Double) -> some View {
        let isChanged = rate != 1 || speed.pitch != 0
        return Button {
            onChipTap()
        } label: {
            Text(PlaybackSpeed.label(rate))
                .playerChip(isOn: isChanged)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Playback speed, \(PlaybackSpeed.label(rate))")
        .accessibilityHint("Opens the speed dial")
    }
}

/// The full player's "⋯" menu. `.equatable()` skips the player's redraws
/// here, because a menu rebuilt while open flickers.
struct PlayerSongMenu: View, Equatable {
    let song: SongItem
    let onCollapse: () -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.song.videoId == rhs.song.videoId
    }

    var body: some View {
        SongActionsMenu(song: song, showsQueueActions: false, isPlayerMenu: true, onNavigate: { AppRouter.shared.presentSheet($0) }) {
            PlayerOptionsGlyph()
        }
    }
}
