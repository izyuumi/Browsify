import XCTest
@testable import Browsify

final class AppDelegateTests: XCTestCase {
    func testMenuBarIconDefaultsToVisible() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)

        XCTAssertTrue(AppDelegate.menuBarIconIsEnabled(in: defaults))

        defaults.set(false, forKey: AppDelegate.menuBarIconPreferenceKey)
        XCTAssertFalse(AppDelegate.menuBarIconIsEnabled(in: defaults))
    }

    func testHiddenManualLaunchShowsSettingsWithoutInterruptingURLLaunches() {
        XCTAssertTrue(AppDelegate.shouldShowSettingsOnLaunch(
            hasCompletedWelcome: true,
            menuBarIconIsVisible: false,
            receivedURLDuringLaunch: false
        ))
        XCTAssertFalse(AppDelegate.shouldShowSettingsOnLaunch(
            hasCompletedWelcome: true,
            menuBarIconIsVisible: false,
            receivedURLDuringLaunch: true
        ))
        XCTAssertFalse(AppDelegate.shouldShowSettingsOnLaunch(
            hasCompletedWelcome: false,
            menuBarIconIsVisible: false,
            receivedURLDuringLaunch: false
        ))
    }

    func testLocalHTMLAndWebHTMLAreSupportedOpenResources() throws {
        for extensionName in ["html", "htm", "shtml", "xhtml", "HTML"] {
            let file = URL(fileURLWithPath: "/tmp/report 1.\(extensionName)")
            XCTAssertTrue(BrowsifyOpenURL.isLocalHTML(file))
            XCTAssertTrue(BrowsifyOpenURL.isSupported(file))
        }
        for value in ["file:///tmp/report.pdf", "file:///tmp/folder.html/", "file://remote.example/report.html", "ftp://example.com/index.html", "mailto:name@example.com"] {
            let url = try XCTUnwrap(URL(string: value))
            XCTAssertFalse(BrowsifyOpenURL.isSupported(url), value)
        }
        let web = try XCTUnwrap(URL(string: "https://example.com/report.html?x=1#section"))
        XCTAssertTrue(BrowsifyOpenURL.isSupported(web))
        XCTAssertFalse(BrowsifyOpenURL.isLocalHTML(web))
    }

}
