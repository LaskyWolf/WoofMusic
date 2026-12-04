import XCTest
@testable import TropLogic

/// The protobuf wire format and the Listen Together messages built on it.
final class ListenTogetherProtocolTests: XCTestCase {
    func testEnvelopeBytesMatchProtobuf() throws {
        var envelope = LTEnvelope()
        envelope.type = "ping"
        envelope.requestId = 300
        // Field 1 string "ping", field 4 varint 300; empty payload and false are left out.
        XCTAssertEqual([UInt8](envelope.encoded()), [0x0A, 4] + Array("ping".utf8) + [0x20, 0xAC, 0x02])
        let decoded = try LTEnvelope(decoding: envelope.encoded())
        XCTAssertEqual(decoded.type, "ping")
        XCTAssertEqual(decoded.requestId, 300)
        XCTAssertTrue(decoded.payload.isEmpty)
    }

    func testPlaybackRoundTrip() throws {
        var track = LTTrack()
        track.id = "v1"
        track.title = "Night Drive"
        track.duration = 185_000
        var playback = LTPlayback(.changeTrack)
        playback.position = -1
        playback.track = track
        playback.queue = [track, track]
        playback.revision = 7
        playback.replaceQueue = true
        let decoded = try LTPlayback(decoding: playback.encoded())
        XCTAssertEqual(decoded.action, "change_track")
        XCTAssertEqual(decoded.position, -1)
        XCTAssertEqual(decoded.track, track)
        XCTAssertEqual(decoded.queue.count, 2)
        XCTAssertEqual(decoded.revision, 7)
        XCTAssertTrue(decoded.replaceQueue)
        XCTAssertFalse(decoded.insertNext)
    }

    func testJoinedFieldsDependOnTheMessage() throws {
        var created = ProtoWriter()
        created.string(1, "ROOM")
        created.string(2, "u1")
        created.string(3, "token")
        let room = try LTJoined.decode(.created, created.data)
        XCTAssertEqual(room.roomCode, "ROOM")
        XCTAssertEqual(room.sessionToken, "token")
        XCTAssertTrue(room.isHost)

        var reconnected = ProtoWriter()
        reconnected.string(1, "ROOM")
        reconnected.bytes(3, LTEmpty().encoded() + Data([0x0A, 1, 0x41]))
        reconnected.bool(4, true)
        let back = try LTJoined.decode(.reconnected, reconnected.data)
        XCTAssertEqual(back.state?.roomCode, "A")
        XCTAssertEqual(back.sessionToken, "")
        XCTAssertTrue(back.isHost)
    }

    func testSuggestionKinds() throws {
        var rejected = ProtoWriter()
        rejected.string(1, "s1")
        rejected.string(2, "not now")
        let suggestion = try LTSuggestion.decode(.rejected, rejected.data)
        XCTAssertEqual(suggestion.id, "s1")
        XCTAssertEqual(suggestion.reason, "not now")
        // In an approval, field 2 is the track, so text there is not a valid message.
        XCTAssertThrowsError(try LTSuggestion.decode(.approved, rejected.data))
    }

    func testUnknownFieldsAreSkippedAndBrokenDataThrows() throws {
        var writer = ProtoWriter()
        writer.string(99, "future")
        writer.string(1, "u1")
        XCTAssertEqual(try LTUserEvent(decoding: writer.data).userId, "u1")
        XCTAssertThrowsError(try LTUserEvent(decoding: Data([0x0A, 5, 0x41])))
        XCTAssertThrowsError(try LTUserEvent(decoding: Data([0x0B])))
        XCTAssertThrowsError(try LTUserEvent(decoding: Data([0x08, 0x80])))
    }
}
