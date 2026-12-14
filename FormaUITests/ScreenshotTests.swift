import XCTest

/// Launches FORMA on demo data and captures each tab (CI uploads the screenshots).
final class ScreenshotTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func test01_Tabs() {
        for (i, tab) in ["today", "plan", "move", "food", "more"].enumerated() {
            let app = XCUIApplication()
            app.launchArguments = ["-demo"]
            app.launchEnvironment["FORMA_TAB"] = tab
            app.launch()
            XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
            sleep(3)
            shot(app, "0\(i + 1)-\(tab)")
            app.terminate()
        }
    }

    func test02_Dark() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launchEnvironment["FORMA_DARK"] = "1"
        app.launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        sleep(3)
        shot(app, "06-today-dark")
    }
}
