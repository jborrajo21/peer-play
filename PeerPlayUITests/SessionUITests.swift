import XCTest

final class SessionUITests: XCTestCase {
  @MainActor
  func test_S2_09_aDroppedLinkShowsWaitingUntilReconnected() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback"]
    app.launch()
    let title = app.navigationBars["Playing with Robin"]
    XCTAssertTrue(title.waitForExistence(timeout: 20))
    let waiting = app.staticTexts["waiting"]
    XCTAssertFalse(waiting.exists)

    app.buttons["Drop connection"].tap()
    XCTAssertTrue(waiting.waitForExistence(timeout: 5))
    XCTAssertEqual(waiting.label, "Waiting for other player")
    XCTAssertTrue(waiting.waitForNonExistence(timeout: 15))
    XCTAssertTrue(title.exists)
  }

  @MainActor
  func test_theNameInSettingsIsKept() {
    let app = XCUIApplication()
    app.launch()
    app.buttons["Settings"].tap()
    let field = app.textFields["player-name"]
    XCTAssertTrue(field.waitForExistence(timeout: 10))
    field.tap()
    let old = (field.value as? String) ?? ""
    field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + "Ana\n")
    app.terminate()
    app.launch()
    app.buttons["Settings"].tap()
    XCTAssertTrue(field.waitForExistence(timeout: 10))
    XCTAssertEqual(field.value as? String, "Ana")
  }
}
