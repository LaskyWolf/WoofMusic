import Foundation
import XCTest
@testable import Trop

/// How a new sign-in picks its profile id, and how saved profiles are kept.
@MainActor
final class AccountStateTests: XCTestCase {
    private func profile(_ id: String, name: String = "Ada") -> SavedProfile {
        SavedProfile(
            id: id,
            name: name,
            thumbnailUrl: nil,
            session: SessionState(sapisidHash: "hash-\(id)", dataSyncId: id, locale: YouTubeLocale(gl: "US", hl: "en"))
        )
    }

    func testGuestMenuHasNoName() {
        XCTAssertNil(AccountState.shownName("Guest"))
        XCTAssertNil(AccountState.shownName(nil))
        XCTAssertEqual(AccountState.shownName("Ada"), "Ada")
    }

    func testAnIdSeenBeforeWinsOverTheSyncId() {
        let id = AccountState.newSessionProfileId(dataSyncId: "sync", email: "ada@example.com", name: "Ada") { $0 == "ada@example.com" }
        XCTAssertEqual(id, "ada@example.com")
    }

    func testTheSyncIdComesFirstWhenNothingWasSeen() {
        let id = AccountState.newSessionProfileId(dataSyncId: "sync", email: "ada@example.com", name: "Ada") { _ in false }
        XCTAssertEqual(id, "sync")
    }

    func testTheEmailThenTheNameStandInForAMissingSyncId() {
        XCTAssertEqual(AccountState.newSessionProfileId(dataSyncId: nil, email: "ada@example.com", name: "Ada") { _ in false }, "ada@example.com")
        XCTAssertEqual(AccountState.newSessionProfileId(dataSyncId: nil, email: nil, name: "Ada") { _ in false }, "Ada")
    }

    func testNothingKnownMakesARandomId() {
        let id = AccountState.newSessionProfileId(dataSyncId: nil, email: nil, name: nil) { _ in false }
        XCTAssertNotNil(UUID(uuidString: id))
    }

    func testEmptyValuesAreSkipped() {
        XCTAssertEqual(AccountState.newSessionProfileId(dataSyncId: "", email: "", name: "Ada") { _ in false }, "Ada")
        let id = AccountState.newSessionProfileId(dataSyncId: nil, email: nil, name: "") { _ in false }
        XCTAssertNotNil(UUID(uuidString: id))
    }

    func testANewProfileIsAddedAtTheEnd() {
        let profiles = AccountState.upserting(profile("b"), into: [profile("a")])
        XCTAssertEqual(profiles.map(\.id), ["a", "b"])
    }

    func testAKnownProfileIsReplacedInPlace() {
        let start = [profile("a"), profile("b", name: "Old"), profile("c")]
        let profiles = AccountState.upserting(profile("b", name: "New"), into: start)
        XCTAssertEqual(profiles.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(profiles[1].name, "New")
    }

    func testSavedProfileSurvivesEncoding() throws {
        var saved = profile("a")
        saved.thumbnailUrl = "https://example.com/a.jpg"
        let data = try JSONEncoder().encode([saved])
        let decoded = try JSONDecoder().decode([SavedProfile].self, from: data)
        XCTAssertEqual(decoded.count, 1)
        XCTAssertEqual(decoded[0].id, "a")
        XCTAssertEqual(decoded[0].name, "Ada")
        XCTAssertEqual(decoded[0].thumbnailUrl, "https://example.com/a.jpg")
        XCTAssertEqual(decoded[0].session.sapisidHash, "hash-a")
        XCTAssertEqual(decoded[0].session.locale, YouTubeLocale(gl: "US", hl: "en"))
        XCTAssertTrue(decoded[0].session.isLoggedIn)
    }
}
