import XCTest
@testable import TropLogic

/// Version numbers compare by number, so 1.10 is newer than 1.9.
final class AppVersionTests: XCTestCase {
    func testNewerVersions() {
        let cases: [(String, String, Bool)] = [
            ("1.5", "1.4.3", true),
            ("1.4.3", "1.4.3", false),
            ("1.5", "1.5.0", false),
            ("1.10", "1.9", true),
            ("1.4.2", "1.4.3", false),
            ("2", "1.99.9", true)
        ]
        for (candidate, installed, want) in cases {
            XCTAssertEqual(AppVersion.isNewer(candidate, than: installed), want, "\(candidate) vs \(installed)")
        }
    }
}
