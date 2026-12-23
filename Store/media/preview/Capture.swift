// Hosts Browsify's real SwiftUI views with DemoData and writes 3x PNGs for the film.
// Usage: capture <output-dir> <Icon.app> --demo-data
import AppKit
import ScreenCaptureKit
import SwiftUI

/// Window parked offscreen that renders at 3x. A nonactivating panel can be the key window, so its
/// controls draw as active, while the app the user is working in stays active.
private final class CaptureWindow: NSPanel {
    static let scale: CGFloat = 3
    override var backingScaleFactor: CGFloat { Self.scale }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    /// While this window is key it receives the user's typing, which must not edit the demo.
    override func sendEvent(_ event: NSEvent) {
        if event.type != .keyDown { super.sendEvent(event) }
    }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Stand-ins for the meeting apps, so Browsify's real URLHandler can route to them on any Mac.
private enum MeetingApps {
    static let ids = ["us.zoom.xos", "com.microsoft.teams2", "com.tinyspeck.slackmacgap"]
    /// Rule rows show an app icon only when that app is installed, so the stand-ins exist only
    /// while links are being routed. The rows then look the same on every Mac.
    static var installed = false
    static var opened: [(link: String, app: URL)] = []
    static func url(_ id: String) -> URL { URL(fileURLWithPath: "/Demo/\(id).app") }
}

extension NSWorkspace {
    @objc func demo_urlForApplication(withBundleIdentifier id: String) -> URL? {
        guard MeetingApps.ids.contains(id) else { return demo_urlForApplication(withBundleIdentifier: id) }
        return MeetingApps.installed ? MeetingApps.url(id) : nil
    }

    /// Records what Browsify would open. Nothing is ever launched.
    @objc func demo_open(
        _ urls: [URL], withApplicationAt app: URL, configuration: OpenConfiguration,
        completionHandler: ((NSRunningApplication?, (any Error)?) -> Void)?
    ) {
        MeetingApps.opened += urls.map { ($0.absoluteString, app) }
    }

    static func useMeetingAppStandIns() {
        for (real, demo) in [
            (#selector(urlForApplication(withBundleIdentifier:)), #selector(demo_urlForApplication(withBundleIdentifier:))),
            (NSSelectorFromString("openURLs:withApplicationAtURL:configuration:completionHandler:"),
             #selector(demo_open(_:withApplicationAt:configuration:completionHandler:)))
        ] {
            method_exchangeImplementations(class_getInstanceMethod(self, real)!, class_getInstanceMethod(self, demo)!)
        }
    }
}

@main
enum Capture {
    static func main() {
        precondition(DemoData.isEnabled, "Run with --demo-data; real settings must never be captured.")
        // The bundle identifier names the preferences that DemoData wipes, so every run needs its own.
        precondition(Bundle.main.bundleIdentifier?.hasPrefix("to.yumi.Browsify.PreviewCapture.") == true,
                     "Run through the Makefile, which gives each capture its own bundle identifier.")
        let output = URL(fileURLWithPath: CommandLine.arguments[1])
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: .aqua)
        NSWorkspace.useMeetingAppStandIns()
        defer { DemoData.wipe() }

        let iconApp = URL(fileURLWithPath: CommandLine.arguments[2]).path
        write(NSWorkspace.shared.icon(forFile: iconApp), "icon-browsify", output)

        let handler = URLHandler.shared
        let detector = handler.getBrowserDetector()
        let engine = handler.getRuleEngine()
        settle()

        // Looked up by the names the film shows, so a reordered DemoData cannot swap them.
        func browser(_ name: String) -> Browser { DemoData.browsers.first { $0.name == name }! }
        func profile(_ name: String) -> UUID { DemoData.chromeProfiles.first { $0.name == name }!.id }
        let (safari, chrome) = (browser("Safari"), browser("Google Chrome"))
        let (work, personal) = (profile("Work"), profile("Personal"))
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
        func check(_ link: String, from source: String? = nil, opens target: RuleTarget?) {
            let url = URL(string: link)!
            let found = engine.findMatchingRule(for: url, sourceApp: source)?.target
            precondition(found == target, "\(link) matches \(String(describing: found)), not \(String(describing: target))")

            MeetingApps.opened = []
            handler.handleURL(url, sourceApp: source)
            // In demo mode Browser.openURL only logs, so browser links open nothing here.
            var app: URL?
            if case .desktopApp(let id) = target { app = MeetingApps.url(id) }
            precondition(MeetingApps.opened.map(\.app) == [app].compactMap { $0 }, "\(link) opened \(MeetingApps.opened)")
            precondition(MeetingApps.opened.allSatisfy { $0.link == link }, "\(link) opened as \(MeetingApps.opened)")
            precondition(handler.showBrowserPicker == (target == nil), "\(link): wrong picker state")
            handler.cancelPicker()
        }
        MeetingApps.installed = true
        check(Story.work, opens: .browser(browserId: chrome.id, profileId: work))
        check(Story.docs, opens: .browser(browserId: safari.id, profileId: nil))
        check(Story.unmatched, from: "com.apple.mail", opens: .browser(browserId: chrome.id, profileId: personal))
        check(Story.zoom, opens: .desktopApp(bundleId: "us.zoom.xos"))
        check(Story.teams, opens: .desktopApp(bundleId: "com.microsoft.teams2"))
        check(Story.slack, opens: .desktopApp(bundleId: "com.tinyspeck.slackmacgap"))
        check(Story.unmatched, opens: nil)
        MeetingApps.installed = false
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
            styleMask: titled ? [.nonactivatingPanel, .titled, .closable, .miniaturizable, .resizable] : [.nonactivatingPanel, .borderless],
            backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.isOpaque = titled
        if !titled { window.backgroundColor = .clear }
        window.contentViewController = host
        window.setContentSize(size ?? host.sizeThatFits(in: NSSize(width: 2_000, height: 2_000)))
        // ScreenCaptureKit refuses windows that are fully offscreen, so leave one corner point on the
        // rightmost display.
        guard let screen = NSScreen.screens.max(by: { $0.frame.maxX < $1.frame.maxX }) else { fatalError("No display") }
        let origin = NSPoint(x: screen.frame.maxX - 1, y: screen.frame.minY + 1 - window.frame.height)
        window.setFrameOrigin(origin)
        window.orderFrontRegardless()
        window.setFrameOrigin(origin)
        window.makeKey()
        window.makeMain()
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
        // Without focus the controls draw grey, so stop rather than ship that.
        guard window.isKeyWindow else { fatalError("\(name) lost keyboard focus. Run make again without clicking elsewhere.") }
        write(bitmap, name, output)
        window.close()
    }

    /// One of this process's own windows, at 1x and without its shadow. `currentProcess` lists no
    /// other app's windows, which is why it needs no Screen Recording permission.
    private static func windowImage(_ window: NSWindow) -> CGImage {
        var result: Result<CGImage, any Error>?
        Task {
            do {
                let content = try await SCShareableContent.currentProcess
                guard let own = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else {
                    fatalError("ScreenCaptureKit does not list the capture window")
                }
                let configuration = SCStreamConfiguration()
                configuration.width = Int(window.frame.width)
                configuration.height = Int(window.frame.height)
                configuration.captureResolution = .nominal
                configuration.ignoreShadowsSingleWindow = true
                configuration.ignoreGlobalClipSingleWindow = true
                configuration.showsCursor = false
                configuration.colorSpaceName = CGColorSpace.sRGB
                result = .success(try await SCScreenshotManager.captureImage(
                    contentFilter: SCContentFilter(desktopIndependentWindow: own), configuration: configuration))
            } catch { result = .failure(error) }
        }
        let deadline = Date().addingTimeInterval(20)
        while result == nil, Date() < deadline { settle(0.02) }
        switch result {
        case .success(let image): return image
        case .failure(let error): fatalError("Window capture failed: \(error)")
        case nil: fatalError("Window capture timed out")
        }
    }

    /// `cacheDisplay` drops Liquid Glass labels, so the settings tabs come from the window server:
    /// magnify this window's own layer tree and read it back in slices.
    private static func drawTabBar(of window: NSWindow, frameView: NSView, into bitmap: NSBitmapImageRep) {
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
        // The title bar is the part of the frame that holds the close button.
        guard let closeButton = window.standardWindowButton(.closeButton),
              let titleBar = frameView.subviews.first(where: closeButton.isDescendant)?.layer else {
            fatalError("No title bar to capture")
        }
        sharpen(titleBar)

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
            let image = windowImage(window)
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
