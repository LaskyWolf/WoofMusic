//
//  ListRows.swift
//  Trop
//

import SwiftUI

/// A song's place in a list. A playlist can hold a song twice, so each copy gets its own id.
struct SongListRow: Identifiable {
    let id: String
    let song: SongItem

    static func rows(_ songs: [SongItem]) -> [SongListRow] {
        var copies: [String: Int] = [:]
        return songs.map { song in
            let copy = copies[song.videoId, default: 0]
            copies[song.videoId] = copy + 1
            return SongListRow(id: "\(song.videoId)#\(copy)", song: song)
        }
    }
}

/// The handle of a row that can be dragged. Goes outside the row's long-press menu, so holding it only drags.
struct ReorderGrip: View {
    let title: String
    var onMoveUp: () -> Void
    var onMoveDown: () -> Void

    var body: some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: DesignTokens.screenHPadding + 20, height: 44, alignment: .leading)
            .contentShape(Rectangle())
            .accessibilityElement()
            .accessibilityLabel("Reorder \(title)")
            .accessibilityAction(named: "Move Up", onMoveUp)
            .accessibilityAction(named: "Move Down", onMoveDown)
    }
}

extension View {
    /// A list row as wide as its list, with no background or separators of the list's own.
    func bareListRow() -> some View {
        background(QueueDragPreviewFix())
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            // Always a real view: with none, the list's own background stays dark on a row after it's dragged.
            .listRowBackground(Color.clear)
    }
}
