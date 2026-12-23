import XCTest
@testable import Browsify

@MainActor
final class URLHistoryTests: XCTestCase {
    func testLocalHistoryIsOptInPersistentBoundedAndClearable() throws {
        let suite = "BrowsifyTests.History.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let history = URLHistory(defaults: defaults)
        let url = try XCTUnwrap(URL(string: "https://example.com/path?mode=edit#fragment"))
        let target = RuleTarget.browser(browserId: UUID(), profileId: nil)

        history.record(url, destination: "Browser", target: target, token: history.recordingToken)
        XCTAssertTrue(history.entries.isEmpty)

        history.setEnabled(true)
        let token = history.recordingToken
        for i in 0..<205 {
            history.record(url, destination: "Browser \(i)", target: target, token: token)
        }
        XCTAssertEqual(history.entries.count, 200)
        XCTAssertEqual(history.entries.first?.destination, "Browser 204")
        XCTAssertEqual(history.entries.last?.destination, "Browser 5")

        let reloaded = URLHistory(defaults: defaults)
        XCTAssertEqual(reloaded.entries.first?.url, url)
        XCTAssertEqual(reloaded.entries.first?.target, target)
        XCTAssertTrue(reloaded.isEnabled)
        reloaded.remove(try XCTUnwrap(reloaded.entries.first))
        XCTAssertEqual(URLHistory(defaults: defaults).entries.count, 199)

        let pending = reloaded.recordingToken
        reloaded.clear()
        reloaded.record(url, destination: "Late handoff", target: target, token: pending)
        XCTAssertTrue(URLHistory(defaults: defaults).entries.isEmpty)

        let paused = reloaded.recordingToken
        reloaded.setEnabled(false)
        reloaded.setEnabled(true)
        reloaded.record(url, destination: "Old handoff", target: target, token: paused)
        XCTAssertTrue(reloaded.entries.isEmpty)
    }

    func testCredentialsAndUnsupportedSchemesAreNotRecorded() throws {
        let suite = "BrowsifyTests.History.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let history = URLHistory(defaults: defaults)
        history.setEnabled(true)
        let target = RuleTarget.desktopApp(bundleId: "example.app")
        for value in ["https://name:password@example.com/", "file:///tmp/example.html", "file:///tmp/My%20Report.HTM", "mailto:a@example.com"] {
            history.record(try XCTUnwrap(URL(string: value)), destination: "App", target: target, token: history.recordingToken)
        }
        XCTAssertTrue(history.entries.isEmpty)
        let webHTML = try XCTUnwrap(URL(string: "https://example.com/report.html"))
        history.record(webHTML, destination: "Browser", target: .browser(browserId: UUID(), profileId: nil), token: history.recordingToken)
        XCTAssertEqual(history.entries.map(\.url), [webHTML])
    }

    func testHistoryPatternsMatchOnlyTheirSelectedScopeAndWinOverOldRules() throws {
        let suite = "BrowsifyTests.History.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let history = URLHistory(defaults: defaults)
        let url = try XCTUnwrap(URL(string: "https://docs.example.com:8443/items/a%2Fb?mode=edit#fragment"))
        let target = RuleTarget.browser(browserId: UUID(), profileId: nil)
        history.setEnabled(true)
        history.record(url, destination: "New Browser", target: target, token: history.recordingToken)
        let entry = try XCTUnwrap(history.entries.first)
        let engine = RuleEngine(defaults: defaults)
        engine.rules = [RoutingRule(matchType: .domain, pattern: "example.com", target: .desktopApp(bundleId: "old.app"))]

        for (kind, yes, no) in [
            (RuleMatchType.exactDomain, "http://docs.example.com/other", "https://docs.example.com.evil.test/"),
            (.exactURL, url.absoluteString, "https://docs.example.com:8443/items/a%2Fb?mode=view#fragment"),
            (.endpoint, "https://docs.example.com:8443/items/a%2Fb?mode=view", "https://docs.example.com/items/a%2Fb")
        ] {
            let rule = RoutingRule(matchType: kind, pattern: entry.pattern(for: kind), target: target)
            XCTAssertTrue(rule.matches(url: try XCTUnwrap(URL(string: yes)), sourceApp: nil))
            XCTAssertFalse(rule.matches(url: try XCTUnwrap(URL(string: no)), sourceApp: nil))
            engine.addRule(rule, first: true)
            XCTAssertEqual(engine.findMatchingRule(for: url, sourceApp: nil)?.target, target)
            XCTAssertEqual(RuleEngine(defaults: defaults).rules.first?.matchType, kind)
            engine.deleteRule(rule)
        }
        let endpoint = RoutingRule(matchType: .endpoint, pattern: entry.pattern(for: .endpoint), target: target)
        XCTAssertFalse(endpoint.matches(url: try XCTUnwrap(URL(string: "https://docs.example.com:8443/items/a/b")), sourceApp: nil))
        XCTAssertFalse(endpoint.matches(url: try XCTUnwrap(URL(string: "http://docs.example.com:8443/items/a%2Fb")), sourceApp: nil))
        XCTAssertFalse(endpoint.matches(url: try XCTUnwrap(URL(string: "https://docs.example.com:8443/items/a%2Fb/other")), sourceApp: nil))
    }
}
