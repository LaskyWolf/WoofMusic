//
//  PlayerHeaderViews.swift
//  Trop
//
//  Created by 686udjie on 2/07/2026.
//

import SwiftUI

/// Title + artist marquee block shared by the FullPlayer, Queue and Lyrics
/// header rows.
struct PlayerTitleBlock: View {
    var title: String
    var artist: String
    var spacing: CGFloat = 2
    var titleFont: Font = .body.weight(.semibold)
    /// The song's own font, drawn in the room of `titleFont` so nothing moves between songs.
    var songFont: Font?
    var onArtistTap: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            // Short title instead of a scrolling one; lists show the full title.
            Text(SongTitle.display(title))
                .font(titleFont)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .opacity(songFont == nil ? 1 : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .leading) {
                    if let songFont {
                        Text(SongTitle.display(title))
                            .font(songFont)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel(title)
                .allowsHitTesting(false)

            if !artist.isEmpty {
                if let onArtistTap {
                    Button(action: onArtistTap) {
                        artistLabel
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("View artist: \(artist)")
                } else {
                    artistLabel
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var artistLabel: some View {
        Text(artist)
            .font(.subheadline)
            .foregroundStyle(.white.opacity(0.7))
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The heart sticker that likes or unlikes the playing song. The player is always dark.
struct PlayerLikeButton: View {
    var isLiked: Bool
    let onToggle: () -> Void
    @State private var hapticCount = 0

    var body: some View {
        Button {
            hapticCount += 1
            onToggle()
        } label: {
            VoteSticker(art: .heart, isOn: isLiked, emptyColor: .white.opacity(0.6))
                .frame(width: 26, height: 26)
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(ZoomPressStyle(scale: 0.92))
        .sensoryFeedback(.impact(weight: .medium), trigger: hapticCount)
        .accessibilityLabel(isLiked ? "Unlike" : "Like")
    }
}

/// White ⋮ button for player surfaces. The options sheet stays owned by the caller.
/// Label for the full player's "⋯" song menu.
struct PlayerOptionsGlyph: View {
    var body: some View {
        Image(systemName: "ellipsis")
            .font(.system(size: 18, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .accessibilityLabel("Song options")
    }
}
