//
//  PlaylistReorder.swift
//  Trop
//

import Foundation

/// Where a dragged playlist row lands, and the edit that tells YouTube.
enum PlaylistReorder {
    /// Nil when the row is back where it was. `destination` counts the rows before the drag, as `onMove` gives it.
    static func landing(from source: IndexSet, to destination: Int) -> Int? {
        guard source.count == 1, let from = source.first else { return nil }
        let to = destination > from ? destination - 1 : destination
        return to == from ? nil : to
    }

    /// The edit for the row now at `index`. It names the row above, or the one below when that has no id.
    /// Nil when YouTube gave no id to save the move with.
    static func action(for index: Int, in setVideoIds: [String?]) -> [String: Any]? {
        guard let id = setVideoIds[index] else { return nil }
        if index > 0, let above = setVideoIds[index - 1] {
            return ["action": "ACTION_MOVE_VIDEO_AFTER", "setVideoId": id, "movedSetVideoIdPredecessor": above]
        }
        if index + 1 < setVideoIds.count, let below = setVideoIds[index + 1] {
            return ["action": "ACTION_MOVE_VIDEO_BEFORE", "setVideoId": id, "movedSetVideoIdSuccessor": below]
        }
        return nil
    }

    /// The edits that put YouTube's rows in the page's order: each row goes after the one above it.
    /// Empty when they already are. Rows that only one side has, or that have no id, don't count.
    static func repairs(of saved: [String?], toMatch page: [String?]) -> [[String: Any]] {
        let savedIds: [String] = saved.compactMap { $0 }
        let pageIds: [String] = page.compactMap { $0 }
        let shared = Set(savedIds).intersection(pageIds)
        let wanted: [String] = pageIds.filter { shared.contains($0) }
        guard wanted != savedIds.filter({ shared.contains($0) }) else { return [] }
        return zip(wanted, wanted.dropFirst()).map { (above: String, id: String) -> [String: Any] in
            ["action": "ACTION_MOVE_VIDEO_AFTER", "setVideoId": id, "movedSetVideoIdPredecessor": above]
        }
    }
}
