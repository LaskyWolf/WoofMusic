import XCTest
@testable import TropLogic

/// Which storage folder an account gets when it signs in.
final class ProfileStorageTests: XCTestCase {
    func testFirstAccountTakesTheOriginalData() {
        let original = ProfileStorage.original
        XCTAssertEqual(ProfileStorage.storage(for: "a", owners: [:], active: original, newStorage: "new"), original)
        XCTAssertEqual(ProfileStorage.storage(for: "b", owners: ["a": original], active: original, newStorage: "new"), "new")
        // A signed-out account finds its own storage again.
        XCTAssertEqual(ProfileStorage.storage(for: "a", owners: ["a": original, "b": "new"], active: "new", newStorage: "other"), original)
    }
}
