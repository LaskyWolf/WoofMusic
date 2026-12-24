//
//  TabIconMotion.swift
//  Trop
//

import UIKit

// ponytail: relies on the tab bar drawing its icons in UIImageViews; if an iOS
// update changes that, no icon is found and taps simply don't animate.

/// Bounces a tab's icon each time the user taps that tab.
///
/// SwiftUI's `Tab` ignores `.symbolEffect`, so this finds the tab bar's own
/// image views and animates them. Symbol effects turn into a short fade
/// under Reduce Motion by themselves.
enum TabIconMotion {
    static let homeSymbol = "house.fill"
    static let librarySymbol = "music.note.square.stack"
    static let exploreSymbol = "flame"
    static let searchSymbol = "magnifyingglass"

    /// The icon of each tab value used in `ContentView`.
    static func symbol(forTab tab: Int) -> String {
        switch tab {
        case 0: homeSymbol
        case 1: librarySymbol
        case 2: exploreSymbol
        default: searchSymbol
        }
    }

    @MainActor
    static func play(tab: Int) {
        let symbol = symbol(forTab: tab)
        // Next run loop: the tab bar first swaps in the selected icon.
        DispatchQueue.main.async {
            let windows = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
            for imageView in windows.flatMap({ iconViews(named: symbol, in: $0) }) {
                imageView.addSymbolEffect(.bounce.down)
            }
        }
    }

    /// Image views inside a `UITabBar` that show the SF Symbol `symbol`, filled or not.
    static func iconViews(named symbol: String, in view: UIView, insideTabBar: Bool = false) -> [UIImageView] {
        let inside = insideTabBar || view is UITabBar
        var found: [UIImageView] = []
        if inside, let imageView = view as? UIImageView, showsSymbol(imageView.image, named: symbol) {
            found.append(imageView)
        }
        for subview in view.subviews {
            found += iconViews(named: symbol, in: subview, insideTabBar: inside)
        }
        return found
    }

    /// The tab bar draws the filled version of a symbol that has one.
    /// UIKit has no public symbol name; a symbol image's description reads `…(system: house.fill)…`.
    static func showsSymbol(_ image: UIImage?, named symbol: String) -> Bool {
        guard let image, image.isSymbolImage else { return false }
        let description = image.description
        return [symbol, symbol + ".fill"].contains { description.contains("system: \($0))") }
    }
}
