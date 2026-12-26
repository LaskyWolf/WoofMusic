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

    /// The first row's id, for songs that go above it. Nil when YouTube Music shows the playlist sorted, such as
    /// newest first: a move would undo that. A page without a sort menu has the manual order.
    static func firstManualRow(firstPage: [String: Any], rows: [[String: Any]]) -> String? {
        func child(_ json: [String: Any]?, _ keys: String...) -> [String: Any]? {
            keys.reduce(json) { $0?[$1] as? [String: Any] }
        }
        let list = child(firstPage, "contents", "twoColumnBrowseResultsRenderer", "secondaryContents", "sectionListRenderer")
        let shelf = (list?["contents"] as? [[String: Any]])?.first
        let bar = child(shelf, "musicPlaylistShelfRenderer", "header", "musicSideAlignedItemRenderer")
        let menu = child((bar?["startItems"] as? [[String: Any]])?.first, "sortFilterSubMenuRenderer")
        let picked = (menu?["subMenuItems"] as? [[String: Any]])?.first { $0["selected"] as? Bool == true }
        if let picked {
            // The titles are translated. The order's name is inside this key.
            let key = child(picked, "navigationEndpoint", "executeEntityCommand")?["commandEntityKey"] as? String
            guard let key, isManual(key) else { return nil }
        }
        return rows.lazy.compactMap {
            child($0, "musicResponsiveListItemRenderer", "playlistItemData")?["playlistSetVideoId"] as? String
        }.first
    }

    private static func isManual(_ key: String) -> Bool {
        var text = key.replacingOccurrences(of: "%3D", with: "").replacingOccurrences(of: "=", with: "")
            .replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        text += String(repeating: "=", count: (4 - text.count % 4) % 4)
        return Data(base64Encoded: text)?.range(of: Data("_NO_SORT".utf8)) != nil
    }

    /// The row ids of the songs an edit added.
    static func addedRows(_ answer: [String: Any]) -> [String] {
        (answer["playlistEditResults"] as? [[String: Any]] ?? []).compactMap {
            ($0["playlistEditVideoAddedResultData"] as? [String: Any])?["setVideoId"] as? String
        }
    }

    /// The edits that put rows above another one, in their order.
    static func moves(of rows: [String], above below: String) -> [[String: Any]] {
        rows.map { ["action": "ACTION_MOVE_VIDEO_BEFORE", "setVideoId": $0, "movedSetVideoIdSuccessor": below] }
    }

    /// What to send to YouTube Music. Adds keep the local order. A song both
    /// sides added, or both removed, needs nothing; nor does anything changed
    /// only online. Running it again after a partial run sends only what's left.
    /// Without a base (sync turned off before this version) the songs online
    /// stand in for it and only additions go up: a removal can't be told apart
    /// from a song added online, so local removals are lost.
    static func mergePlan(base: Set<String>?, local: [String], remote: Set<String>)
        -> (addToRemote: [String], removeFromRemote: [String]) {
        var known = remote.union(base ?? [])
        let adds = local.filter { known.insert($0).inserted }
        guard let base else { return (adds, []) }
        let removes = base.subtracting(local).intersection(remote).sorted()
        return (adds, removes)
    }
}
