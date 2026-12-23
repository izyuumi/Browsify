/// Demo links shown in the film. `Capture.swift` checks each one against Browsify's real
/// RuleEngine and URLCleaner, so the film cannot claim a route the app would not take.
enum Story {
    static let work = "https://github.com/example/app/pull/42"
    static let docs = "https://docs.example.com/q4-roadmap"
    static let zoom = "https://example.zoom.us/j/5550100"
    static let teams = "https://teams.microsoft.com/meet/5550100"
    static let slack = "https://example.slack.com/huddle/demo"
    static let unmatched = "https://news.example.org/today"
    static let cleaned = "https://shop.example.com/desk-lamp"
    static let trackers = "?utm_source=newsletter&fbclid=x7Qp"
}
