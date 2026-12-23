//
//  RoutingRule.swift
//  Browsify
//

import Foundation

enum RuleMatchType: String, Codable, CaseIterable {
    case domain = "Domain"
    case urlPattern = "URL Pattern"
    case sourceApp = "Source App"
    case exactDomain = "Exact Domain"
    case exactURL = "Exact URL"
    case endpoint = "Endpoint"
}

enum RuleTarget: Codable, Hashable {
    case browser(browserId: UUID, profileId: UUID?)
    case desktopApp(bundleId: String)

    var description: String {
        switch self {
        case .browser(let browserId, let profileId):
            return "Browser: \(browserId), Profile: \(profileId?.uuidString ?? "default")"
        case .desktopApp(let bundleId):
            return "Desktop App: \(bundleId)"
        }
    }
}

struct RoutingRule: Identifiable, Codable {
    let id: UUID
    var isEnabled: Bool
    var matchType: RuleMatchType
    var pattern: String
    var target: RuleTarget
    /// Profile IDs this rule belongs to. Empty = global (always active).
    var profileIds: [UUID]

    init(
        id: UUID = UUID(),
        isEnabled: Bool = true,
        matchType: RuleMatchType,
        pattern: String,
        target: RuleTarget,
        profileIds: [UUID] = []
    ) {
        self.id = id
        self.isEnabled = isEnabled
        self.matchType = matchType
        self.pattern = pattern
        self.target = target
        self.profileIds = profileIds
    }

    enum CodingKeys: String, CodingKey {
        case id, isEnabled, matchType, pattern, target, profileIds
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        isEnabled = try container.decode(Bool.self, forKey: .isEnabled)
        matchType = try container.decode(RuleMatchType.self, forKey: .matchType)
        pattern = try container.decode(String.self, forKey: .pattern)
        target = try container.decode(RuleTarget.self, forKey: .target)
        profileIds = try container.decodeIfPresent([UUID].self, forKey: .profileIds) ?? []
    }

    func matches(url: URL, sourceApp: String?) -> Bool {
        guard isEnabled else { return false }
        if url.isFileURL {
            guard BrowsifyOpenURL.isLocalHTML(url), case .browser = target else { return false }
            if matchType == .domain || matchType == .exactDomain { return false }
        }

        switch matchType {
        case .domain:
            guard let host = url.host else { return false }
            return RoutingRule.wildcardMatch(text: host, pattern: pattern, caseInsensitive: true)

        case .urlPattern:
            // Use the full absoluteString (preserves port, query, fragment).
            // URL patterns are matched with a leading anchor but no trailing anchor:
            // this lets "zoom.us/j/*" match "https://zoom.us/j/123?pwd=abc" while still
            // correctly rejecting unrelated URLs.
            let urlString = url.absoluteString
            let normalizedPattern = RoutingRule.normalizedURLPattern(pattern)
            return RoutingRule.wildcardMatch(
                text: urlString,
                pattern: normalizedPattern,
                caseInsensitive: false,
                trailingAnchor: false
            )

        case .exactDomain:
            guard let host = url.host, !pattern.isEmpty else { return false }
            return host.caseInsensitiveCompare(pattern) == .orderedSame

        case .exactURL:
            return !pattern.isEmpty && url.absoluteString == pattern

        case .endpoint:
            guard let expected = URL(string: pattern),
                  let actual = Self.endpointPattern(for: url),
                  let expectedEndpoint = Self.endpointPattern(for: expected) else { return false }
            return actual == expectedEndpoint

        case .sourceApp:
            guard let sourceApp = sourceApp else { return false }
            return RoutingRule.wildcardMatch(text: sourceApp, pattern: pattern, caseInsensitive: true)
        }
    }

    /// Match a single origin and path, regardless of query or fragment.
    /// Preserve encoded path boundaries and nondefault ports.
    static func endpointPattern(for url: URL) -> String? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = components.host?.lowercased(), !host.isEmpty,
              components.user == nil, components.password == nil else { return nil }
        components.scheme = scheme
        components.host = host
        if (scheme == "https" && components.port == 443) ||
            (scheme == "http" && components.port == 80) {
            components.port = nil
        }
        if components.percentEncodedPath.isEmpty { components.percentEncodedPath = "/" }
        components.query = nil
        components.fragment = nil
        return components.string
    }

    // MARK: - Wildcard Matching

    /// Cache of compiled NSRegularExpression objects keyed by wildcard pattern.
    /// NSCache is thread-safe and evicts entries automatically under memory pressure.
    private static let regexCache = NSCache<NSString, NSRegularExpression>()

    /// URL patterns without a scheme are treated as host/path fragments and
    /// should continue matching full URLs by allowing any leading prefix.
    private static func normalizedURLPattern(_ pattern: String) -> String {
        guard pattern.contains("*") else { return pattern }

        var normalized = pattern

        // Prepend wildcard if there's no leading wildcard and no explicit scheme,
        // so patterns like "zoom.us/j/*" still match "https://zoom.us/j/123".
        if !normalized.hasPrefix("*"),
           normalized.range(of: #"^[A-Za-z][A-Za-z0-9+\-.]*://"#, options: .regularExpression) == nil {
            normalized = "*\(normalized)"
        }

        return normalized
    }

    /// Matches `text` against `pattern`, where `*` is a wildcard that matches
    /// any sequence of characters (including none). Falls back to substring
    /// containment when the pattern contains no wildcards.
    static func wildcardMatch(text: String, pattern: String, caseInsensitive: Bool, trailingAnchor: Bool = true) -> Bool {
        guard !pattern.isEmpty else { return false }
        guard pattern.contains("*") else {
            let options: String.CompareOptions = caseInsensitive ? [.caseInsensitive] : []
            return text.range(of: pattern, options: options) != nil
        }

        // Build a regex from the wildcard pattern:
        //   1. Escape regex metacharacters (except *)
        //   2. Replace * with .*
        let regexPattern = "^"
            + NSRegularExpression.escapedPattern(for: pattern)
                .replacingOccurrences(of: "\\*", with: ".*")
            + (trailingAnchor ? "$" : "")
        let cacheKey = "\(caseInsensitive ? "i" : "s"):\(trailingAnchor ? "a" : "p"):\(regexPattern)"

        let regex: NSRegularExpression
        if let cached = regexCache.object(forKey: cacheKey as NSString) {
            regex = cached
        } else {
            guard let compiled = try? NSRegularExpression(
                pattern: regexPattern,
                options: caseInsensitive ? [.caseInsensitive] : []
            ) else {
                let options: String.CompareOptions = caseInsensitive ? [.caseInsensitive] : []
                return text.range(of: pattern, options: options) != nil
            }
            regexCache.setObject(compiled, forKey: cacheKey as NSString)
            regex = compiled
        }

        let range = NSRange(text.startIndex..., in: text)
        return regex.firstMatch(in: text, range: range) != nil
    }
}
