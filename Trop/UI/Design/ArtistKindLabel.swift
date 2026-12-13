//
//  ArtistKindLabel.swift
//  Trop
//

import SwiftUI

/// Subtitle under an artist name: shows `fallback` until the artist's kind
/// resolves, and keeps it when MusicBrainz has no confident match.
struct ArtistKindLabel: View {
    let name: String
    var fallback: String = "Artist"

    @State private var kind: String?

    var body: some View {
        Text(kind ?? fallback)
            .task(id: name) {
                kind = nil
                kind = await ArtistKindService.shared.kind(for: name)
            }
    }
}
