// Hosts Browsify's real SwiftUI views with DemoData and writes 3x PNGs for the film.
// Usage: capture <output-dir> <Icon.app> --demo-data
import AppKit
import SwiftUI

/// Offscreen window that renders at 3x and looks active, without taking focus from the user.
private final class CaptureWindow: NSWindow {
    static let scale: CGFloat = 3
    override var backingScaleFactor: CGFloat { Self.scale }
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    // AppKit asks these private hooks whether to draw active controls.
    @objc func hasKeyAppearance() -> Bool { true }
    @objc func hasMainAppearance() -> Bool { true }
    @objc func _hasActiveAppearance() -> Bool { true }
    @objc func _hasKeyAppearance() -> Bool { true }
    @objc func _hasMainAppearance() -> Bool { true }
    @objc func _hasActiveControls() -> Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

extension NSWorkspace {
    /// Rule rows show an app icon only when that app is installed. Report the meeting apps as
    /// missing so the capture is the same on every Mac.
    @objc func demo_urlForApplication(withBundleIdentifier id: String) -> URL? {
        ["us.zoom.xos", "com.microsoft.teams2", "com.tinyspeck.slackmacgap"].contains(id)
            ? nil : demo_urlForApplication(withBundleIdentifier: id)
    }

    static func hideMeetingApps() {
        method_exchangeImplementations(
            class_getInstanceMethod(self, #selector(urlForApplication(withBundleIdentifier:)))!,
            class_getInstanceMethod(self, #selector(demo_urlForApplication(withBundleIdentifier:)))!
        )
    }
}

@main
enum Capture {
    static func main() {
        precondition(DemoData.isEnabled, "Run with --demo-data; real settings must never be captured.")
        let output = URL(fileURLWithPath: CommandLine.arguments[1])
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: .aqua)
        NSWorkspace.hideMeetingApps()
        defer { DemoData.wipe() }

        let iconApp = URL(fileURLWithPath: CommandLine.arguments[2]).path
        write(NSWorkspace.shared.icon(forFile: iconApp), "icon-browsify", output)

        let handler = URLHandler.shared
        let detector = handler.getBrowserDetector()
        let engine = handler.getRuleEngine()
        settle()

        let (safari, chrome) = (DemoData.browsers[0], DemoData.browsers[1])
        let (work, personal) = (DemoData.chromeProfiles[0].id, DemoData.chromeProfiles[1].id)
        for browser in [safari, chrome, DemoData.browsers[3]] {
            guard let image = browser.iconImage else { fatalError("Install \(browser.name) to capture its icon") }
            write(image, "icon-\(browser.name)", output)
        }
        // Firefox is often missing on build Macs and would show a globe; hide it like a user can.
        detector.hideBrowser(DemoData.browsers[2])

        func settings(_ tab: SettingsTab, _ name: String) {
            shoot(SettingsView(ruleEngine: engine, browserDetector: detector, initialTab: tab),
                  size: NSSize(width: 700, height: 640), titled: true, name, output)
        }

        // Rules, added one at a time.
        engine.rules.forEach(engine.deleteRule)
        let rules = [
            RoutingRule(matchType: .domain, pattern: "github.com", target: .browser(browserId: chrome.id, profileId: work)),
            RoutingRule(matchType: .urlPattern, pattern: "docs.example.com/*", target: .browser(browserId: safari.id, profileId: nil)),
            RoutingRule(matchType: .sourceApp, pattern: "com.apple.mail", target: .browser(browserId: chrome.id, profileId: personal)),
            RoutingRule(matchType: .domain, pattern: "*.zoom.us", target: .desktopApp(bundleId: "us.zoom.xos")),
            RoutingRule(matchType: .domain, pattern: "teams.microsoft.com", target: .desktopApp(bundleId: "com.microsoft.teams2")),
            RoutingRule(matchType: .domain, pattern: "*.slack.com", target: .desktopApp(bundleId: "com.tinyspeck.slackmacgap"))
        ]
        for (index, rule) in rules.enumerated() {
            engine.addRule(rule)
            if [0, 1, 2, 5].contains(index) { settings(.rules, "rules-\(index + 1)") }
        }

        // The film's links must really take the routes it shows.
        func route(_ link: String, from source: String? = nil) -> UUID? {
            engine.findMatchingRule(for: URL(string: link)!, sourceApp: source)?.id
        }
        precondition(route(Story.work) == rules[0].id)
        precondition(route(Story.docs) == rules[1].id)
        precondition(route(Story.unmatched, from: "com.apple.mail") == rules[2].id)
        precondition(route(Story.zoom) == rules[3].id)
        precondition(route(Story.teams) == rules[4].id)
        precondition(route(Story.slack) == rules[5].id)
        precondition(route(Story.unmatched) == nil)
        precondition(URLCleaner.shared.cleanURL(URL(string: Story.cleaned + Story.trackers)!).absoluteString == Story.cleaned)

        shoot(RuleEditorView(ruleEngine: engine, browserDetector: detector, profileManager: .shared, rule: rules[0]),
              size: NSSize(width: 500, height: 620), "editor", output)

        for enabled in [false, true] {
            UserDefaults.browsify.set(enabled, forKey: "stripTrackingParameters")
            settings(.preferences, enabled ? "preferences-on" : "preferences-off")
        }

        handler.pendingURL = URL(string: Story.unmatched)
        shoot(BrowserPickerView(urlHandler: handler, browserDetector: detector), "picker", output)
    }

    private static func settle(_ seconds: TimeInterval = 0.5) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private static func shoot<V: View>(
        _ view: V, size: NSSize? = nil, titled: Bool = false, _ name: String, _ output: URL
    ) {
        let host = NSHostingController(rootView: view.environment(\.controlActiveState, .key))
        let window = CaptureWindow(
            contentRect: .zero,
            styleMask: titled ? [.titled, .closable, .miniaturizable, .resizable] : .borderless,
            backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.isOpaque = titled
        if !titled { window.backgroundColor = .clear }
        window.contentViewController = host
        window.setContentSize(size ?? host.sizeThatFits(in: NSSize(width: 2_000, height: 2_000)))
        let origin = NSPoint(x: -9_000, y: -9_000)
        window.setFrameOrigin(origin)
        window.orderFrontRegardless()
        window.setFrameOrigin(origin)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        settle()

        let target = titled ? window.contentView!.superview! : window.contentView!
        let bounds = target.bounds

        let scale = CaptureWindow.scale
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * scale), pixelsHigh: Int(bounds.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!.retagging(with: .sRGB)!
        bitmap.size = bounds.size
        target.cacheDisplay(in: bounds, to: bitmap)
        if titled { drawTabBar(of: window, frameView: target, into: bitmap) }
        write(bitmap, name, output)
        window.close()
    }

    /// `cacheDisplay` drops Liquid Glass labels, so the settings tabs come from the window server:
    /// magnify this window's own layer tree and read it back in slices. Only this window is read.
    private static func drawTabBar(of window: NSWindow, frameView: NSView, into bitmap: NSBitmapImageRep) {
        typealias WindowImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else {
            fatalError("Window capture unavailable")
        }
        let windowImage = unsafeBitCast(symbol, to: WindowImage.self)
        let includingWindow: UInt32 = 1 << 3, ignoreFramingNominalResolution: UInt32 = 1 | 1 << 4

        let scale = CaptureWindow.scale
        let size = frameView.bounds.size
        let bar = NSRect(x: 100, y: size.height - 51, width: size.width - 200, height: 50)
        guard let layer = frameView.layer, let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
            fatalError("Cannot draw tab bar")
        }
        func sharpen(_ layer: CALayer) {
            if layer.contentsScale != scale, layer.delegate != nil { layer.setNeedsDisplay() }
            layer.contentsScale = scale
            layer.sublayers?.forEach(sharpen)
        }
        frameView.subviews.filter { $0.className == "NSTitlebarContainerView" }.compactMap(\.layer).forEach(sharpen)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let slices = 3, sliceWidth = bar.width / CGFloat(slices), inset: CGFloat = 60
        for index in 0..<slices {
            let x = bar.minX + CGFloat(index) * sliceWidth
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            // Keep each slice clear of the window's rounded corners.
            layer.sublayerTransform = CATransform3DConcat(
                CATransform3DMakeScale(scale, scale, 1),
                CATransform3DMakeTranslation(inset - x * scale, inset - bar.minY * scale, 0)
            )
            CATransaction.commit()
            CATransaction.flush()
            settle(0.2)
            guard let image = windowImage(.null, includingWindow, UInt32(window.windowNumber), ignoreFramingNominalResolution)?
                .takeRetainedValue() else { fatalError("Window capture failed") }
            let pixels = CGRect(x: inset, y: size.height - inset - bar.height * scale,
                                width: sliceWidth * scale, height: bar.height * scale)
            guard let slice = image.cropping(to: pixels) else { fatalError("Bad tab bar slice") }
            context.cgContext.draw(slice, in: CGRect(x: x, y: bar.minY, width: sliceWidth, height: bar.height))
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func write(_ image: NSImage, _ name: String, _ output: URL) {
        var rect = NSRect(x: 0, y: 0, width: 1024, height: 1024)
        guard let cgImage = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { fatalError("No icon: \(name)") }
        write(NSBitmapImageRep(cgImage: cgImage), name, output)
    }

    private static func write(_ bitmap: NSBitmapImageRep, _ name: String, _ output: URL) {
        do {
            try bitmap.representation(using: .png, properties: [:])!
                .write(to: output.appendingPathComponent("\(name).png"))
        } catch { fatalError("Cannot write \(name): \(error)") }
    }
}
