//
//  URLHandler.swift
//  Browsify
//

import Foundation
import Combine
import AppKit
import SwiftUI

enum DefaultBrowserPreference: Equatable {
    case prompt
    case browser(UUID)
}

enum BrowsifyOpenURL {
    static func isLocalHTML(_ url: URL) -> Bool {
        guard url.isFileURL, !url.hasDirectoryPath else { return false }
        let host = url.host?.lowercased() ?? ""
        guard host.isEmpty || host == "localhost" else { return false }
        return ["html", "htm", "shtml", "xhtml"].contains(url.pathExtension.lowercased())
    }

    static func isSupported(_ url: URL) -> Bool {
        if url.isFileURL { return isLocalHTML(url) }
        return ["http", "https"].contains(url.scheme?.lowercased() ?? "") && !(url.host ?? "").isEmpty
    }
}

@MainActor
class URLHandler: NSObject, ObservableObject {
    static let shared = URLHandler()

    @Published var pendingURL: URL?
    @Published var sourceApplication: String?
    @Published var showBrowserPicker = false
    @Published private(set) var defaultBrowserPreference: DefaultBrowserPreference = .prompt

    private let browserDetector = BrowserDetector()
    private let ruleEngine = RuleEngine()
    private let urlCleaner = URLCleaner.shared
    private let defaultBrowserPreferenceKey = "defaultBrowserPreference"
    private let domainBrowserMapKey = "domainBrowserMap"
    private let maxDomainBrowserMapSize = 500
    private var domainBrowserMap: [String: String] = [:]
    private var queuedRequests: [(URL, String?)] = []

    private override init() {
        super.init()
        // URL events are handled by AppDelegate
        defaultBrowserPreference = loadDefaultBrowserPreference()
        domainBrowserMap = loadDomainBrowserMap()
    }

    func handleURL(_ url: URL, sourceApp: String?) {
        guard BrowsifyOpenURL.isSupported(url) else { return }
        if pendingURL != nil && showBrowserPicker {
            queuedRequests.append((url, sourceApp))
            return
        }
        routeURL(url, sourceApp: sourceApp)
    }

    private func routeURL(_ url: URL, sourceApp: String?) {
        // Clean URL (strip tracking parameters)
        let cleanedURL = urlCleaner.cleanURL(url, stripTracking: urlCleaner.shouldStripTracking())

        // Explicit rules (especially history overrides) must beat automatic app suggestions.
        if let matchingRule = ruleEngine.findMatchingRule(for: cleanedURL, sourceApp: sourceApp) {
            applyRule(matchingRule, to: cleanedURL, sourceApp: sourceApp)
            return
        }

        // Check for desktop app handlers when no explicit rule matches.
        for desktopApp in DesktopApp.knownApps where !cleanedURL.isFileURL && desktopApp.canHandle(url: cleanedURL) {
            let token = URLHistory.shared.recordingToken
            desktopApp.openURL(cleanedURL) {
                Task { @MainActor in
                    URLHistory.shared.record(cleanedURL, destination: desktopApp.name,
                        target: .desktopApp(bundleId: desktopApp.bundleIdentifier), token: token)
                }
            }
            return
        }

        // Only use remembered domains when the app is not configured to always prompt.
        if case let .browser(browserId) = defaultBrowserPreference {
            // Check domain-specific browser memory (more specific than global default)
            if let remembered = rememberedBrowser(for: cleanedURL) {
                NSLog("[URLHandler] Using remembered browser")
                openAndRecord(cleanedURL, in: remembered)
                return
            }

            // Apply saved default browser preference if available
            if let browser = browserDetector.browsers.first(where: { $0.id == browserId }) {
                NSLog("[URLHandler] Using saved default browser")
                openAndRecord(cleanedURL, in: browser)
                return
            }
        }

        // No rule matched - show browser picker
        pendingURL = cleanedURL
        sourceApplication = sourceApp
        showBrowserPicker = true
    }

    private func applyRule(_ rule: RoutingRule, to url: URL, sourceApp: String?) {
        switch rule.target {
        case .browser(let browserId, let profileId):
            if let browser = browserDetector.browsers.first(where: { $0.id == browserId }) {
                let profile = browser.profiles.first(where: { $0.id == profileId })
                openAndRecord(url, in: browser, profile: profile)
            } else {
                pendingURL = url
                sourceApplication = sourceApp
                showBrowserPicker = true
            }

        case .desktopApp(let bundleId):
            NSLog("[URLHandler] Applying rule with desktop app target: \(bundleId)")
            if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
                NSLog("[URLHandler] Found app at: \(appURL.path)")
                let token = URLHistory.shared.recordingToken
                NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration()) { [weak self] app, error in
                    if let error = error {
                        NSLog("[URLHandler] ERROR: Failed to open with desktop app (code %ld)", (error as NSError).code)
                        // Fallback to browser picker on error
                        Task { @MainActor [weak self] in
                            self?.pendingURL = url
                            self?.sourceApplication = sourceApp
                            self?.showBrowserPicker = true
                        }
                    } else {
                        NSLog("[URLHandler] Successfully opened URL with desktop app")
                        Task { @MainActor in
                            URLHistory.shared.record(url, destination: app?.localizedName ?? bundleId,
                                target: .desktopApp(bundleId: bundleId), token: token)
                        }
                    }
                }
            } else {
                NSLog("[URLHandler] ERROR: Desktop app with bundleId '\(bundleId)' not found - showing browser picker as fallback")
                // Show browser picker when desktop app is not installed
                pendingURL = url
                sourceApplication = sourceApp
                showBrowserPicker = true
            }
        }
    }

    func openWithBrowser(_ browser: Browser, profile: BrowserProfile? = nil) {
        guard let url = pendingURL else { return }

        // Remember this browser for the domain so future visits auto-open it
        saveRememberedBrowser(browser, for: url)

        // Open the URL first
        openAndRecord(url, in: browser, profile: profile)

        completePickerRequest()
    }

    private func openAndRecord(_ url: URL, in browser: Browser, profile: BrowserProfile? = nil) {
        let token = URLHistory.shared.recordingToken
        browser.openURL(url, profile: profile) { openedProfile in
            Task { @MainActor in
                let destination = openedProfile.map { "\(browser.name) · \($0.name)" } ?? browser.name
                URLHistory.shared.record(url, destination: destination,
                    target: .browser(browserId: browser.id, profileId: openedProfile?.id), token: token)
            }
        }
    }

    /// Returns the browser previously used for the domain of the given URL, if any.
    private func rememberedBrowser(for url: URL) -> Browser? {
        guard let domain = extractDomain(from: url) else { return nil }
        guard let bundleId = domainBrowserMap[domain] else { return nil }
        return browserDetector.browsers.first(where: { $0.identityKey == bundleId })
    }

    /// Returns the bundle identifier of the remembered browser for the current pending URL, if any.
    func rememberedBrowserBundleId(for url: URL) -> String? {
        guard let domain = extractDomain(from: url) else { return nil }
        return domainBrowserMap[domain]
    }

    /// Removes the remembered browser for the domain of the given URL.
    func clearRememberedBrowser(for url: URL) {
        guard let domain = extractDomain(from: url) else { return }
        domainBrowserMap.removeValue(forKey: domain)
        UserDefaults.browsify.set(domainBrowserMap, forKey: domainBrowserMapKey)
        NSLog("[URLHandler] Cleared remembered browser for a domain")
    }

    /// Removes all remembered browser–domain associations.
    func clearAllRememberedBrowsers() {
        domainBrowserMap.removeAll()
        UserDefaults.browsify.removeObject(forKey: domainBrowserMapKey)
        NSLog("[URLHandler] Cleared all remembered browsers")
    }

    func cancelPicker() {
        completePickerRequest()
    }

    private func completePickerRequest() {
        pendingURL = nil
        sourceApplication = nil
        while pendingURL == nil && !queuedRequests.isEmpty {
            let (url, sourceApp) = queuedRequests.removeFirst()
            routeURL(url, sourceApp: sourceApp)
        }
        showBrowserPicker = pendingURL != nil
    }

    func getBrowserDetector() -> BrowserDetector {
        return browserDetector
    }

    func getRuleEngine() -> RuleEngine {
        return ruleEngine
    }

    func setDefaultBrowserPreference(_ preference: DefaultBrowserPreference) {
        defaultBrowserPreference = preference
        saveDefaultBrowserPreference(preference)
    }

    func isDefaultBrowser(_ browser: Browser) -> Bool {
        if case let .browser(browserId) = defaultBrowserPreference {
            return browser.id == browserId
        }
        return false
    }

    func resetDefaultBrowserPreferenceIfInvalid(with browsers: [Browser]) {
        guard !browsers.isEmpty else { return }

        if case let .browser(browserId) = defaultBrowserPreference,
           browsers.first(where: { $0.id == browserId }) == nil {
            setDefaultBrowserPreference(.prompt)
        }
    }

    private func loadDefaultBrowserPreference() -> DefaultBrowserPreference {
        guard let storedValue = UserDefaults.browsify.string(forKey: defaultBrowserPreferenceKey) else {
            return .prompt
        }

        if storedValue == "prompt" {
            return .prompt
        }

        if let uuid = UUID(uuidString: storedValue) {
            return .browser(uuid)
        }

        return .prompt
    }

    private func saveDefaultBrowserPreference(_ preference: DefaultBrowserPreference) {
        switch preference {
        case .prompt:
            UserDefaults.browsify.set("prompt", forKey: defaultBrowserPreferenceKey)
        case .browser(let browserId):
            UserDefaults.browsify.set(browserId.uuidString, forKey: defaultBrowserPreferenceKey)
        }
    }

    // MARK: - Domain Browser Memory

    /// Extracts a normalised domain (without "www." prefix) from a URL.
    private func extractDomain(from url: URL) -> String? {
        guard !url.isFileURL, let host = url.host, !host.isEmpty else { return nil }
        let normalized = host.lowercased()
        return normalized.hasPrefix("www.") ? String(normalized.dropFirst(4)) : normalized
    }

    /// Persists a domain → browser mapping so the same browser is auto-selected next time.
    /// Enforces a cap of `maxDomainBrowserMapSize` entries, evicting excess entries when exceeded.
    private func saveRememberedBrowser(_ browser: Browser, for url: URL) {
        guard let domain = extractDomain(from: url) else { return }
        domainBrowserMap[domain] = browser.identityKey
        // Enforce size cap: evict excess entries when limit is exceeded
        if domainBrowserMap.count > maxDomainBrowserMapSize {
            let excess = domainBrowserMap.count - maxDomainBrowserMapSize
            let keysToRemove = Array(domainBrowserMap.keys.prefix(excess))
            keysToRemove.forEach { domainBrowserMap.removeValue(forKey: $0) }
        }
        UserDefaults.browsify.set(domainBrowserMap, forKey: domainBrowserMapKey)
        NSLog("[URLHandler] Remembered browser for a domain")
    }

    private func loadDomainBrowserMap() -> [String: String] {
        return UserDefaults.browsify.dictionary(forKey: domainBrowserMapKey) as? [String: String] ?? [:]
    }
}
