import Foundation
import Combine

struct URLHistoryEntry: Identifiable, Codable {
    var id = UUID()
    let url: URL
    let destination: String
    let target: RuleTarget
    let date: Date

    func pattern(for matchType: RuleMatchType) -> String {
        switch matchType {
        case .domain, .exactDomain: return url.host ?? ""
        case .urlPattern, .exactURL: return url.absoluteString
        case .endpoint: return RoutingRule.endpointPattern(for: url) ?? ""
        case .sourceApp: return ""
        }
    }
}

/// Local, opt-in record of successful LaunchServices handoffs, not pages visited.
@MainActor
final class URLHistory: ObservableObject {
    static let shared = URLHistory(defaults: .browsify)
    private static let enabledKey = "redirectionHistoryEnabled"
    private static let entriesKey = "redirectionHistory"
    private static let capacity = 200

    @Published private(set) var entries: [URLHistoryEntry] = []
    @Published private(set) var isEnabled: Bool

    private let defaults: UserDefaults
    private var generation = UUID()

    init(defaults: UserDefaults) {
        self.defaults = defaults
        isEnabled = defaults.bool(forKey: Self.enabledKey)
        if let data = defaults.data(forKey: Self.entriesKey),
           let decoded = try? JSONDecoder().decode([URLHistoryEntry].self, from: data) {
            entries = Array(decoded.prefix(Self.capacity))
        }
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        generation = UUID()
        isEnabled = enabled
        defaults.set(enabled, forKey: Self.enabledKey)
    }

    /// A clear or disable invalidates handoffs already in flight.
    var recordingToken: UUID? { isEnabled ? generation : nil }

    func record(_ url: URL, destination: String, target: RuleTarget, token: UUID?) {
        guard isEnabled, token == generation,
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil else { return }
        entries.insert(URLHistoryEntry(url: url, destination: destination, target: target, date: Date()), at: 0)
        if entries.count > Self.capacity {
            entries.removeLast(entries.count - Self.capacity)
        }
        save()
    }

    func remove(_ entry: URLHistoryEntry) {
        entries.removeAll { $0.id == entry.id }
        save()
    }

    func clear() {
        generation = UUID()
        entries.removeAll()
        defaults.removeObject(forKey: Self.entriesKey)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(entries) {
            defaults.set(data, forKey: Self.entriesKey)
        }
    }
}
