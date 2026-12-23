import XCTest
import AppKit

final class BrowsifyUITests: XCTestCase {
    private var app: XCUIApplication!

    override func tearDown() {
        app?.terminate()
        app = nil
        super.tearDown()
    }

    private func launch(_ screen: String) {
        app = XCUIApplication()
        // Demo data keeps attachments free of the tester's real browsers, profiles and rules.
        app.launchArguments = ["--ui-test-screen=\(screen)", "--demo-data", "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
    }

    private func attach(_ name: String, element: XCUIElement? = nil) {
        let screenshot = element?.screenshot() ?? XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func selectTab(_ name: String) {
        let tab = app.tabs[name].firstMatch
        if tab.exists {
            tab.click()
            return
        }

        let button = app.buttons[name].firstMatch
        if button.exists {
            button.click()
            return
        }

        let radioButton = app.radioButtons[name].firstMatch
        XCTAssertTrue(radioButton.waitForExistence(timeout: 2), "Missing \(name) tab")
        radioButton.click()
    }

    func testWelcomeScreen() {
        launch("welcome")

        let window = app.windows["Welcome to Browsify"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 2))
        XCTAssertTrue(done.isHittable)
        XCTAssertTrue(window.frame.contains(done.frame), "Done button is clipped outside welcome window")
        XCTAssertTrue(app.buttons["Test Browsify with a Link…"].exists)
        XCTAssertTrue(app.staticTexts["Enter any web address to see where Browsify opens it."].exists)
        attach("01-welcome", element: window)
    }

    func testStatusMenu() {
        launch("menu")

        XCTAssertTrue(app.menuItems["Open a Link…"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.menuItems["Settings…"].exists)
        XCTAssertTrue(app.menuItems["Welcome to Browsify…"].exists)
        XCTAssertTrue(app.menuItems["Brave Browser"].exists)
        attach("02-status-menu")
    }

    func testOpenLinkAndInvalidAddressAlerts() {
        launch("link-alert")

        let open = app.dialogs.buttons["Open"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        attach("03-open-link-alert")

        let field = app.textFields["ui-test-url-field"].firstMatch.exists
            ? app.textFields["ui-test-url-field"].firstMatch
            : app.textFields.firstMatch
        field.click()
        field.typeKey("a", modifierFlags: .command)
        field.typeText("not a web address")
        open.click()

        let error = app.staticTexts["That doesn’t look like a web address"]
        XCTAssertTrue(error.waitForExistence(timeout: 3))
        attach("04-invalid-address-alert")
    }

    func testBrowserPicker() {
        launch("picker")

        let picker = app.dialogs["browser-picker-window"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["browser-picker-url"].exists)
        attach("05-browser-picker")
    }

    func testOpeningMultipleHTMLDocumentsShowsEachPickerRequest() throws {
        launch("settings")
        XCTAssertTrue(app.windows["Settings"].waitForExistence(timeout: 5))

        // Use LaunchServices' document-open event, targeting only the running test bundle.
        // Demo mode intercepts browser launches, so no real browser or profile is opened.
        let installed = NSRunningApplication.runningApplications(withBundleIdentifier: "to.yumi.Browsify")
        XCTAssertEqual(installed.count, 1, "Expected only the test app")
        let testApp = try XCTUnwrap(installed.first?.bundleURL)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = folder.appendingPathComponent("report one.html")
        let second = folder.appendingPathComponent("report two.HTM")
        try "<html><body>One</body></html>".write(to: first, atomically: true, encoding: .utf8)
        try "<html><body>Two</body></html>".write(to: second, atomically: true, encoding: .utf8)

        let delivered = expectation(description: "LaunchServices delivered documents")
        NSWorkspace.shared.open([first, second], withApplicationAt: testApp,
                                configuration: NSWorkspace.OpenConfiguration()) { _, error in
            XCTAssertNil(error)
            delivered.fulfill()
        }
        wait(for: [delivered], timeout: 10)
        let picker = app.dialogs["browser-picker-window"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        // LaunchServices may choose either document order, but neither request may be lost.
        let urlLabel = picker.staticTexts["browser-picker-url"]
        XCTAssertTrue(urlLabel.waitForExistence(timeout: 5), app.debugDescription)
        func filename(_ value: String) -> String? {
            let decoded = value.removingPercentEncoding ?? value
            return ["report one.html", "report two.HTM"].first(where: { decoded.hasSuffix($0) })
        }
        func displayedFilename() -> String? {
            // On macOS static text exposes its content as AXValue, not AXTitle.
            filename(urlLabel.value as? String ?? "") ?? filename(urlLabel.label)
        }
        let firstName = try XCTUnwrap(displayedFilename(), "Unexpected URL: \(urlLabel.debugDescription)")
        let safari = picker.buttons["Open in Safari"].firstMatch
        XCTAssertTrue(safari.waitForExistence(timeout: 5))
        safari.click()
        let secondVisible = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            urlLabel.exists && displayedFilename() != nil && displayedFilename() != firstName
        }, object: nil)
        wait(for: [secondVisible], timeout: 5)
        XCTAssertNotEqual(displayedFilename(), firstName)
        XCTAssertNotNil(displayedFilename())
        safari.click()
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: picker)
        wait(for: [closed], timeout: 5)
    }

    func testHistoryOffersPrefilledBrowserRule() {
        launch("history")
        XCTAssertTrue(app.windows["Settings"].waitForExistence(timeout: 5))
        selectTab("History")
        let create = app.buttons["history-create-rule"].firstMatch
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Safari"].exists)
        create.click()
        XCTAssertTrue(app.staticTexts["Add Rule"].waitForExistence(timeout: 3))
        let match = app.descendants(matching: .any)["rule-editor-match"].firstMatch
        XCTAssertTrue(match.waitForExistence(timeout: 5))
        match.click()
        let endpoint = app.menuItems["Endpoint"].firstMatch
        XCTAssertTrue(endpoint.waitForExistence(timeout: 3))
        endpoint.click()
        let pattern = app.textFields["rule-editor-pattern"].firstMatch
        XCTAssertTrue(pattern.waitForExistence(timeout: 3))
        XCTAssertEqual(pattern.value as? String, "https://docs.example.com/q4-roadmap")
        let browser = app.descendants(matching: .any)["rule-editor-browser"].firstMatch
        XCTAssertTrue(browser.waitForExistence(timeout: 5))
        browser.click()
        // The status bar also contains a Google Chrome menu item. Choose from
        // the opened browser pop-up using its native type-select, not that duplicate.
        app.typeKey("g", modifierFlags: [])
        app.typeKey(.return, modifierFlags: [])
        let chromeSelected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (browser.value as? String)?.contains("Google Chrome") == true
        }, object: nil)
        wait(for: [chromeSelected], timeout: 5)
        let add = app.buttons["Add"].firstMatch
        XCTAssertTrue(add.isEnabled)
        add.click()
        selectTab("Rules")
        XCTAssertTrue(app.staticTexts["Endpoint"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["https://docs.example.com/q4-roadmap"].exists)
        let edit = app.buttons["Edit rule for https://docs.example.com/q4-roadmap"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 5), app.debugDescription)
        edit.click()
        // Reopen this exact saved rule instead of matching a potentially unrelated
        // browser name in the combined accessibility element of another row.
        let savedMatch = app.descendants(matching: .any)["rule-editor-match"].firstMatch
        let savedPattern = app.textFields["rule-editor-pattern"].firstMatch
        let savedBrowser = app.descendants(matching: .any)["rule-editor-browser"].firstMatch
        XCTAssertTrue(savedMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(savedMatch.value as? String, "Endpoint")
        XCTAssertEqual(savedPattern.value as? String, "https://docs.example.com/q4-roadmap")
        XCTAssertEqual(savedBrowser.value as? String, "Google Chrome")
    }

    func testSettingsScreensAndEditors() {
        launch("settings")

        let window = app.windows["Settings"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        let menuBarToggle = app.descendants(matching: .any)["menu-bar-toggle"].firstMatch
        XCTAssertTrue(menuBarToggle.waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["If hidden, reopen Browsify from Spotlight or Applications to show Settings."].exists)
        XCTAssertTrue(app.buttons["Set as Default Browser"].waitForExistence(timeout: 2))
        attach("06-settings-preferences", element: window)

        selectTab("Browsers")
        XCTAssertTrue(app.buttons["Add Browser"].waitForExistence(timeout: 2))
        attach("07-settings-browsers", element: window)
        app.buttons["Add Browser"].click()
        XCTAssertTrue(app.staticTexts["Add Browser"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        attach("08-add-browser", element: window)
        app.buttons["Cancel"].click()

        selectTab("Rules")
        XCTAssertTrue(app.buttons["Add Rule"].waitForExistence(timeout: 2))
        attach("09-settings-rules", element: window)
        app.buttons["Add Rule"].click()
        XCTAssertTrue(app.staticTexts["Add Rule"].waitForExistence(timeout: 2))
        let addRule = app.buttons["Add"].firstMatch
        let cancelRule = app.buttons["Cancel"].firstMatch
        XCTAssertFalse(addRule.isEnabled)
        XCTAssertTrue(window.frame.contains(addRule.frame), "Add button is clipped outside Settings")
        XCTAssertTrue(window.frame.contains(cancelRule.frame), "Cancel button is clipped outside Settings")
        attach("10-add-rule", element: window)
        cancelRule.click()

        selectTab("Profiles")
        XCTAssertTrue(app.buttons["Add Profile"].waitForExistence(timeout: 2))
        attach("11-settings-profiles", element: window)
        app.buttons["Add Profile"].click()
        XCTAssertTrue(app.textFields["Profile name"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.buttons["Add"].isEnabled)
        attach("12-add-profile", element: window)

        selectTab("About")
        XCTAssertTrue(app.staticTexts["Browsify"].waitForExistence(timeout: 2))
        attach("13-settings-about", element: window)
    }
}
