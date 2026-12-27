import XCTest
@testable import TropLogic

/// Lyrics formats from every provider: line and word timing, decoding and credit lines.
final class LyricsProviderTests: XCTestCase {
    private typealias P = LyricsParsing

    private func near(_ value: TimeInterval?, _ expected: TimeInterval, line: UInt = #line) {
        XCTAssertEqual(value ?? .nan, expected, accuracy: 0.0005, line: line)
    }

    func testEnhancedLrcWordsSurviveStorage() {
        // Tags become words; the trailing tag ends the last word.
        let enhanced = P.parseLrc("[00:12.00]<00:12.00>Never <00:12.50>gonna<00:13.25>")
        XCTAssertEqual(enhanced.map(\.text), ["Never gonna"])
        XCTAssertEqual(enhanced.first?.startTime, 12)
        XCTAssertEqual(enhanced.first?.words, [
            LyricWord(text: "Never ", startTime: 12, endTime: 12.5),
            LyricWord(text: "gonna", startTime: 12.5, endTime: 13.25)
        ])
        XCTAssertEqual(P.parseStoredText(P.serializeLines(enhanced)).first?.words, enhanced.first?.words)
    }

    func testPlainLrcHasNoWords() {
        let plain = P.parseLrc("[01:02.50]Give you up")
        XCTAssertEqual(plain.map(\.text), ["Give you up"])
        XCTAssertEqual(plain.first?.startTime, 62.5)
        XCTAssertNil(plain.first?.words)
    }

    func testNeteaseKlyricAndYrc() {
        // Klyric durations add up from the line start; metadata lines are skipped.
        let klyric = P.parseKlyric("[ar:Someone]\n[1000,700](0,500)Don't(0,1) (0,199)want")
        XCTAssertEqual(klyric.map(\.text), ["Don't want"])
        XCTAssertEqual(klyric.first?.startTime, 1)
        XCTAssertEqual(klyric.first?.words?.map(\.text), ["Don't ", "want"])
        near(klyric.first?.words?[1].startTime, 1.501)
        near(klyric.first?.words?[1].endTime, 1.7)

        // Yrc word starts are song time.
        let yrc = P.parseWordTimedLines(
            #"{"t":0,"c":[{"tx":"Lyrics"}]}"# + "\n[27360,1290](27360,240,0)I've (27600,90,0)been (27690,360,0)tryna",
            offsetsFromLineStart: false
        )
        XCTAssertEqual(yrc.map(\.text), ["I've been tryna"])
        near(yrc.first?.startTime, 27.36)
        XCTAssertEqual(yrc.first?.words?.map(\.text), ["I've ", "been ", "tryna"])
        near(yrc.first?.words?[1].startTime, 27.6)
        near(yrc.first?.words?[2].endTime, 28.05)
    }

    func testMusixmatchRichsync() {
        // Offsets from `ts`; the last word ends at `te`.
        let rich = P.parseRichsync(#"[{"ts":5.0,"te":6.0,"l":[{"c":"Hi","o":0},{"c":" ","o":0.3},{"c":"there","o":0.4}]}]"#)
        XCTAssertEqual(rich.map(\.text), ["Hi there"])
        XCTAssertEqual(rich.first?.words?.count, 2)
        near(rich.first?.words?[0].endTime, 5.3)
        near(rich.first?.words?[1].startTime, 5.4)
        near(rich.first?.words?[1].endTime, 6)
        // Text without spaces: one piece per line is line timing, not karaoke.
        let ja = P.parseRichsync(
            #"[{"ts":1,"te":2,"l":[{"c":"あなたは","o":0}]},{"ts":3,"te":4,"l":[{"c":"形だけ","o":0},{"c":" ","o":0.3},{"c":"今日","o":0.4}]},{"ts":5,"te":6,"l":[{"c":"言うけど","o":0}]}]"#
        )
        XCTAssertEqual(ja.map(\.text), ["あなたは", "形だけ 今日", "言うけど"])
        XCTAssertEqual(ja[1].startTime, 3)
        XCTAssertTrue(ja.allSatisfy { $0.words == nil })
    }

    func testKugouKrc() throws {
        let file = try XCTUnwrap(Data(base64Encoded: "a3JjMTjb6lmXhgaLev/l2Ib/pOalzVdC74agdmUDAaV7475Ydne2Ru7BIPdQB71h46ZihXJVqiVLXjiKHUMdoIOnYoUKdVP85zL4oEDp"))
        let text = try XCTUnwrap(P.decodeKrc(file))
        XCTAssertTrue(text.hasPrefix("[ti:Anti-Hero]\n[5499,1500]<0,307,0>I "))
        let krc = P.parseWordTimedLines(text, offsetsFromLineStart: true)
        XCTAssertEqual(krc.map(\.text), ["I have this"])
        near(krc.first?.startTime, 5.499)
        near(krc.first?.words?[1].startTime, 5.806)
        near(krc.first?.words?[2].endTime, 6.999)
        XCTAssertNil(P.decodeKrc(Data("not krc".utf8)))
    }

    func testCreditsAndPlaceholders() {
        func lines(_ texts: [String]) -> [LyricLine] { texts.map { LyricLine(text: $0, startTime: nil) } }
        // Credits before the lyrics go, with the title line; a sung line with a colon stays.
        let credited = lines(["AIYOU - Eve", "词：Eve", "编曲：Eve/Numa", "Lyrics by: Someone", "あなたは", "Note: still sung"])
        XCTAssertEqual(P.droppingCredits(credited).map(\.text), ["あなたは", "Note: still sung"])
        XCTAssertEqual(P.droppingCredits(lines(["Night - Day", "First line"])).count, 2)
        XCTAssertTrue(P.droppingPlaceholder([LyricLine(text: "纯音乐，请欣赏", startTime: 0)]).isEmpty)
        XCTAssertEqual(P.droppingPlaceholder(lines(["纯音乐", "line 2", "line 3", "line 4"])).count, 4)
    }

    func testARepeatedLineIsSungAtEachOfItsTimes() {
        let lines = LyricsParsing.parseLrc("[00:12.00][00:45.00]Chorus\n[00:20.00]Verse\n[00:50.00] [01:10.00]Outro")
        XCTAssertEqual(lines.map(\.text), ["Chorus", "Verse", "Chorus", "Outro", "Outro"])
        XCTAssertEqual(lines.map(\.startTime), [12, 20, 45, 50, 70])
    }
}
