import XCTest
@testable import Trop

/// The log problems Diagnostics lists, and the report it copies.
@MainActor
final class DiagnosticsViewTests: XCTestCase {
    func testProblemsKeepOnlyWarningsErrorsAndFaults() {
        let log = """
        10:00 [INFO] App opened
        10:01 [WARNING] Slow response
        10:02 [ERROR] Download failed
        10:03 [DEBUG] Tick
        10:04 [FAULT] Database closed
        """
        XCTAssertEqual(DiagnosticsSection.problems(in: log), [
            "10:01 [WARNING] Slow response",
            "10:02 [ERROR] Download failed",
            "10:04 [FAULT] Database closed"
        ])
    }

    func testProblemsStartAfterTheLastClear() {
        let log = """
        09:00 [ERROR] Old failure
        09:30 [NOTICE] Recent Problems cleared
        10:00 [ERROR] New failure
        """
        XCTAssertEqual(DiagnosticsSection.problems(in: log), ["10:00 [ERROR] New failure"])
    }

    func testProblemsKeepTheLastThirty() {
        let log = (1...40).map { "line \($0) [ERROR] failed" }.joined(separator: "\n")
        let problems = DiagnosticsSection.problems(in: log)
        XCTAssertEqual(problems.count, 30)
        XCTAssertEqual(problems.first, "line 11 [ERROR] failed")
        XCTAssertEqual(problems.last, "line 40 [ERROR] failed")
    }

    func testEmptyLogHasNoProblems() {
        XCTAssertEqual(DiagnosticsSection.problems(in: ""), [])
    }

    func testReportListsSectionsAccountCheckAndProblems() {
        let sections = [
            DiagnosticsSection(title: "App", rows: [
                DiagnosticsSection.Row(label: "Version", value: "2.0"),
                DiagnosticsSection.Row(label: "Build", value: "42")
            ])
        ]
        let report = DiagnosticsView.report(sections: sections, accountCheck: "OK, Nova", problems: ["[ERROR] Failed"])
        XCTAssertEqual(report, """
        ## App
        Version: 2.0
        Build: 42
        Account check: OK, Nova
        ## Recent Problems
        [ERROR] Failed
        """)
    }

    func testReportWithoutAccountCheckSkipsThatLine() {
        let report = DiagnosticsView.report(sections: [], accountCheck: nil, problems: [])
        XCTAssertEqual(report, "## Recent Problems")
    }
}
