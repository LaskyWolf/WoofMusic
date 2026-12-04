import XCTest
@testable import TropLogic

/// Reading nested YouTube answers: text runs, deep keys and the next page's token.
final class ActivityJSONTests: XCTestCase {
    private func parsed(_ text: String) throws -> Any { try JSONSerialization.jsonObject(with: Data(text.utf8)) }

    func testNextPageTokenInEitherShape() throws {
        let cases: [(String, String?)] = [
            (#"{"a":{"continuations":[{"nextContinuationData":{"continuation":"A"}}]}}"#, "A"),
            (#"{"x":{"continuationEndpoint":{"continuationCommand":{"token":"B"}}}}"#, "B"),
            (#"[{"nextContinuationData":{"continuation":"A"}}]"#, "A"),
            (#"{"contents":[]}"#, nil)
        ]
        for (text, want) in cases {
            let json = try parsed(text)
            XCTAssertEqual(ActivityJSON.nextPageToken(in: json), want, text)
        }
    }

    func testTextAndNodes() throws {
        XCTAssertEqual(ActivityJSON.text(["simpleText": "Hi"]), "Hi")
        XCTAssertEqual(ActivityJSON.text(["runs": [["text": "A"], ["text": "B"]]]), "AB")
        XCTAssertNil(ActivityJSON.text("plain"))
        XCTAssertEqual(ActivityJSON.lastThumbnail(["thumbnails": [["url": "s"], ["url": "l"]]]), "l")
        let tree = try parsed(#"{"a":[{"item":{"id":1}},{"b":{"item":{"id":2}}}]}"#)
        XCTAssertEqual(ActivityJSON.nodes("item", in: tree).count, 2)
    }
}
