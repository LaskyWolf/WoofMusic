//
//  BlockedContentView.swift
//  Trop
//

import SwiftUI

/// The blocked songs and artists. Swiping one allows it again.
struct BlockedContentView: View {
    private let blockList = BlockList.shared

    var body: some View {
        let contents = blockList.contents
        List {
            if !contents.artists.isEmpty {
                Section("Artists") {
                    ForEach(contents.artists, id: \.self) { artist in
                        Text(artist.name)
                            .swipeActions { allowButton { blockList.allow(artist) } }
                    }
                }
            }
            if !contents.songs.isEmpty {
                Section("Songs") {
                    ForEach(contents.songs, id: \.self) { song in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(song.title)
                            Text(song.artist).font(.footnote).foregroundStyle(.secondary)
                        }
                        .swipeActions { allowButton { blockList.allowSong(song.id) } }
                    }
                }
            }
            if contents != .init() {
                Section {} footer: { Text("Swipe left to allow a song or artist again.") }
            }
        }
        .overlay {
            if contents == .init() {
                ContentUnavailableView(
                    "Nothing Blocked", systemImage: "nosign",
                    description: Text("To block a song or artist, open a song's menu and tap More.")
                )
            }
        }
        .navigationTitle("Blocked")
        .navigationBarTitleDisplayMode(.inline)
        .miniPlayerTracksScroll()
    }

    private func allowButton(_ allow: @escaping () -> Void) -> some View {
        Button("Allow", action: allow).tint(.green)
    }
}

/// Never Play This Song and Block Artist, for a song's menu.
struct BlockMenuItems: View {
    let song: SongItem
    private let blockList = BlockList.shared

    var body: some View {
        let contents = blockList.contents
        Section {
            if contents.songs.contains(where: { $0.id == song.videoId }) {
                Button("Allow This Song", systemImage: "checkmark.circle") { blockList.allowSong(song.videoId) }
            } else {
                Button("Never Play This Song", systemImage: "nosign") {
                    blockList.block(song)
                    skipIfPlaying()
                }
            }
            let artists = song.namedArtists
            if artists.count > 1 {
                Menu("Block Artist", systemImage: "person.crop.circle.badge.xmark") {
                    ForEach(artists, id: \.self) { artist in
                        artistButton(artist, isBlocked: contents.blocks(artist), title: Text(artist.name))
                    }
                }
            } else if let artist = artists.first {
                let isBlocked = contents.blocks(artist)
                artistButton(artist, isBlocked: isBlocked, title: isBlocked ? Text("Allow Artist") : Text("Block Artist"))
            }
        }
    }

    private func artistButton(_ artist: YTArtist, isBlocked: Bool, title: Text) -> some View {
        Button {
            if isBlocked {
                blockList.allow(artist)
            } else {
                blockList.block(artist)
                skipIfPlaying()
            }
        } label: {
            Label { title } icon: { Image(systemName: isBlocked ? "checkmark.circle" : "person.crop.circle.badge.xmark") }
        }
    }

    private func skipIfPlaying() {
        let np = NowPlaying.shared
        if np.videoId == song.videoId, np.hasNext { np.playNext() }
    }
}
