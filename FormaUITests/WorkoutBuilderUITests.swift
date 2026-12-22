import XCTest

/// Builds a routine on demo data the way a person does: name, add exercises, type numbers, remove and undo.
final class WorkoutBuilderUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func testBuildARoutine() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launchEnvironment["FORMA_TAB"] = "move"
        app.launch()
        let gym = app.buttons["move.gym"]
        XCTAssertTrue(gym.waitForExistence(timeout: 15))
        sleep(3) // the sections above load and move it
        gym.tap()
        let new = app.buttons["train.newRoutine"]
        XCTAssertTrue(new.waitForExistence(timeout: 10))
        shot(app, "19-gym")
        new.tap()

        // Saving without a name says why.
        let save = app.buttons["Save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        XCTAssertTrue(app.staticTexts["Give the routine a name to save it."].waitForExistence(timeout: 3))
        app.typeText("Push day")
        shot(app, "20-routine-name")

        app.buttons["Add exercises"].firstMatch.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        sleep(2)
        shot(app, "21-picker")
        XCTAssertTrue(app.buttons["Shoulders"].firstMatch.isHittable, "The muscle filter must be visible")
        search.tap()
        search.typeText("press")
        sleep(1)
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Bench Press'")).firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Overhead Press'")).firstMatch.tap()
        shot(app, "22-picker-selected")
        app.buttons["train.picker.add"].tap()

        let bench = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Bench Press'")).firstMatch
        XCTAssertTrue(bench.waitForExistence(timeout: 5))
        bench.tap()
        let weight = app.textFields["Target weight"].firstMatch
        if weight.waitForExistence(timeout: 3) {
            weight.tap()
            weight.typeText("62.5")
            XCTAssertEqual(weight.value as? String, "62.5", "A decimal weight must survive typing")
        } else {
            XCTFail("No target weight field")
        }
        shot(app, "23-routine-numbers")
        app.buttons["Done"].firstMatch.tap()

        app.buttons["Remove"].firstMatch.tap()
        let undo = app.buttons["toast.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        shot(app, "24-removed-undo")
        undo.tap()
        XCTAssertTrue(bench.waitForExistence(timeout: 3))
        shot(app, "25-undone")
    }
}
