//
//  LibrarySort.swift
//  Trop
//

import Foundation

/// The order of Library's playlists, albums, artists and podcasts.
/// Saved as `settings.librarySort` with the desktop app's values.
enum LibrarySort: String, CaseIterable, Identifiable {
    case saved
    case name

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .saved: return "Recently saved"
        case .name: return "Name"
        }
    }

    /// `items`, which are in the order of their names, in this order.
    /// Saved: newest first, those saved together keep their name order, those without a date last.
    func sorted<T>(_ items: [T], savedAt: (T) -> Date?) -> [T] {
        guard self == .saved else { return items }
        return items.enumerated().sorted { a, b in
            let (dateA, dateB) = (savedAt(a.element), savedAt(b.element))
            if dateA != dateB {
                guard let dateA else { return false }
                guard let dateB else { return true }
                return dateA > dateB
            }
            return a.offset < b.offset
        }
        .map(\.element)
    }
}
