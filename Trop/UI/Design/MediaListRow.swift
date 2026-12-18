//
//  MediaListRow.swift
//  Trop
//

import SwiftUI

/// A playlist, album, artist or podcast as a list row: artwork (medium by
/// default) on the left, then a title, a subtitle and an optional detail line. Used by the
/// Library list layout, Search result rows and the Add to Playlist sheet.
struct MediaListRow: View {
    let url: String?
    let title: String
    var subtitle: String?
    /// An artist name: its kind ("Band", "Singer"…) replaces `subtitle` once it resolves.
    var artistKindOf: String? = nil
    /// Third line under the subtitle, such as "12 songs • 45:30".
    var detail: String?
    var isCircular = false
    var artSize = DesignTokens.artMedium
    /// The route this row pushes; its page zooms out of the artwork. A fully
    /// downloaded album or playlist shows the sticker at the right of the row.
    var zoomRoute: DetailRoute? = nil

    var body: some View {
        HStack(spacing: DesignTokens.menuRowSpacing) {
            AsyncImageView(url: url)
                .frame(width: artSize, height: artSize)
                .clipShape(isCircular
                    ? AnyShape(Circle())
                    : AnyShape(RoundedRectangle(cornerRadius: DesignTokens.cardRadius, style: .continuous)))
                .coverZoomSource(zoomRoute)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                if let artistKindOf {
                    ArtistKindLabel(name: artistKindOf, fallback: subtitle ?? "Artist")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            if DownloadedCollections.shared.isComplete(zoomRoute) { DownloadedGlyph() }
        }
        .padding(.vertical, DesignTokens.rowVPadding)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
