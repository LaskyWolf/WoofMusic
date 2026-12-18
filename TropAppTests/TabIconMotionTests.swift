import UIKit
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

    func testFlameDoesNotMatchFlameFill() {
        XCTAssertTrue(TabIconMotion.showsSymbol(UIImage(systemName: "flame"), named: "flame"))
        XCTAssertFalse(TabIconMotion.showsSymbol(UIImage(systemName: "flame.fill"), named: "flame"))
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
