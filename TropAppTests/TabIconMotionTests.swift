import UIKit
import SwiftUI
import XCTest
@testable import Trop

/// Finding a tab's icon inside the tab bar.
@MainActor
final class TabIconMotionTests: XCTestCase {
    private func symbolView(_ name: String) -> UIImageView {
        UIImageView(image: UIImage(systemName: name))
    }

    func testFindsTheIconInsideTheTabBar() {
        let tabBar = UITabBar()
        let button = UIView()
        let icon = symbolView("house.fill")
        button.addSubview(icon)
        tabBar.addSubview(button)

        XCTAssertEqual(TabIconMotion.iconViews(named: "house.fill", in: tabBar), [icon])
    }

    func testIgnoresTheSameIconOutsideTheTabBar() {
        let root = UIView()
        root.addSubview(symbolView("magnifyingglass"))

        XCTAssertTrue(TabIconMotion.iconViews(named: "magnifyingglass", in: root).isEmpty)
    }

    func testMatchesTheFilledIconButNoOther() {
        XCTAssertTrue(TabIconMotion.showsSymbol(UIImage(systemName: "flame"), named: "flame"))
        XCTAssertTrue(TabIconMotion.showsSymbol(UIImage(systemName: "flame.fill"), named: "flame"))
        XCTAssertFalse(TabIconMotion.showsSymbol(UIImage(systemName: "flame.circle"), named: "flame"))
    }

    /// The icons as iOS draws them in a real tab bar.
    @MainActor
    func testFindsEveryTabInARealTabBar() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: TabView {
            Tab("Home", systemImage: TabIconMotion.homeSymbol) { Text("Home") }
            Tab("Library", systemImage: TabIconMotion.librarySymbol) { Text("Library") }
            Tab("Explore", systemImage: TabIconMotion.exploreSymbol) { Text("Explore") }
            Tab("Search", systemImage: TabIconMotion.searchSymbol, role: .search) { Text("Search") }
        })
        window.isHidden = false
        defer { window.isHidden = true }

        var missing: [String] = []
        for _ in 0..<50 {
            window.layoutIfNeeded()
            missing = (0...3).map(TabIconMotion.symbol(forTab:))
                .filter { TabIconMotion.iconViews(named: $0, in: window).isEmpty }
            if missing.isEmpty { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("Not found: \(missing). The window shows: \(symbols(in: window))")
    }

    private func symbols(in view: UIView) -> [String] {
        let own = (view as? UIImageView)?.image.map { ["\(type(of: view.superview)): \($0)"] } ?? []
        return own + view.subviews.flatMap(symbols)
    }

    func testStillMatchesAConfiguredSymbol() {
        let image = UIImage(systemName: "music.note.square.stack")?
            .applyingSymbolConfiguration(.init(pointSize: 24, weight: .semibold))
        XCTAssertTrue(TabIconMotion.showsSymbol(image, named: "music.note.square.stack"))
    }

    func testEveryTabHasItsOwnIcon() {
        XCTAssertEqual(Set((0...3).map(TabIconMotion.symbol(forTab:))).count, 4)
    }
}
