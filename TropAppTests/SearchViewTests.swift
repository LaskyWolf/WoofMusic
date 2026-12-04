import SwiftUI
import XCTest
@testable import Trop

/// The Search tab builds and draws. Its logic is the router's requests, which need a live tab.
@MainActor
final class SearchViewTests: XCTestCase {
    func testSearchTabRenders() {
        let view = SearchView().environment(SettingsStore(saved: nil))
        XCTAssertNotNil(ImageRenderer(content: view.frame(width: 390, height: 300)).uiImage)
    }
}
