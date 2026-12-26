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
  func test_S12_11_theNameIsChangedOnTheHomePage() {
    let app = XCUIApplication()
    app.launch()
    let field = app.textFields["player-name"]
    let edit = app.buttons["edit-name"]
    XCTAssertTrue(field.waitForExistence(timeout: 20))
    XCTAssertTrue(app.navigationBars["PeerPlay"].exists)

    func replace(with name: String) {
      edit.tap()
      XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
      let old = (field.value as? String) ?? ""
      field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + name)
    }
    replace(with: "Bea\n")
    XCTAssertEqual(field.value as? String, "Bea")
    // The button saves as well, and an empty name brings back the last one.
    replace(with: "Ana")
    edit.tap()
    replace(with: "\n")
    XCTAssertEqual(field.value as? String, "Ana")
    XCTAssertTrue(app.navigationBars["PeerPlay"].exists)
    keepScreenshot("Home")

    app.terminate()
    app.launch()
    XCTAssertTrue(field.waitForExistence(timeout: 20))
    XCTAssertEqual(field.value as? String, "Ana")

    // Counts even if nobody confirms it.
    replace(with: "Cleo")
    app.terminate()
    app.launch()
    XCTAssertTrue(field.waitForExistence(timeout: 20))
    XCTAssertEqual(field.value as? String, "Cleo")
  }
}
