//
//  Localized.swift
//  Trop
//

import Foundation

extension String {
    /// This text in the user's language, from `Localizable.strings`.
    /// Shared views take titles as `String`, so SwiftUI does not look them up;
    /// they call this instead. Unknown text comes back unchanged, with no
    /// Markdown or `%` formatting applied.
    var localized: String { NSLocalizedString(self, comment: "") }
}
