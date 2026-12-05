import XCTest
@testable import GuardCore

final class PolicyTests: XCTestCase {
    func testRejectsInjectionAndInvalidInput() {
        for input in ["en0", "utun0; id", "utun", "utun0\npass all"] { XCTAssertThrowsError(try Policy(tunnel: input, endpoint: "203.0.113.42")) }
        for input in ["1.2.3", "1.2.3.256", "01.2.3.4", "1.2.3.4:443", "1.2.3.4\npass all", "127.0.0.1", "0.0.0.0"] { XCTAssertThrowsError(try Policy(tunnel: "utun4", endpoint: input)) }
    }
    func testPolicyLimitsExceptions() throws {
        let rules = try Policy(tunnel: "utun4", endpoint: "203.0.113.42").rules
        XCTAssertTrue(rules.contains("block drop out quick on ! utun4 all"))
        XCTAssertTrue(rules.contains("inet to 203.0.113.42 no state"))
        XCTAssertFalse(rules.contains("flush"))
        XCTAssertFalse(rules.contains("192.168"))
    }
    func testParentAnchorMustBeActive() {
        XCTAssertTrue(Policy.hasParentAnchor("anchor \"com.apple/*\" all"))
        XCTAssertFalse(Policy.hasParentAnchor("# anchor \"com.apple/*\" all"))
        XCTAssertFalse(Policy.hasParentAnchor("anchor \"other/*\" all"))
    }
    func testParserFixtureMatchesGeneratedPolicy() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let fixture = try String(contentsOf: root.appendingPathComponent("Fixtures/expected.pf"), encoding: .utf8)
        let generated = try Policy(tunnel: "utun4", endpoint: "203.0.113.42").rules
        XCTAssertEqual(fixture.trimmingCharacters(in: .whitespacesAndNewlines), generated.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
