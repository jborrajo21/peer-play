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

  @MainActor
  func test_S26_08_suggestionsShowWhoMadeThem() {
    let app = XCUIApplication()
    app.launchArguments = [
      "-loopback", "-players", "3", "-suggests", "liarsDice", "-openTable", "YES",
    ]
    app.launch()
    let row = app.buttons["game-liarsDice"]
    XCTAssertTrue(row.waitForExistence(timeout: 20))
    let isSuggested = NSPredicate(format: "label CONTAINS 'Suggested by Robin and Sam'")
    wait(for: [expectation(for: isSuggested, evaluatedWith: row)], timeout: 10)
    XCTAssertTrue(app.descendants(matching: .any)["table-code"].firstMatch.exists)
    keepScreenshot("Suggested by others")

    // As a guest, every game can be tapped, and tapped again to take it back.
    app.terminate()
    app.launchArguments = ["-loopback", "-playAsGuest", "none"]
    app.launch()
    let chess = app.buttons["game-chess"]
    XCTAssertTrue(chess.waitForExistence(timeout: 20))
    XCTAssertTrue(chess.isEnabled)
    chess.tap()
    let isMine = NSPredicate(format: "label CONTAINS 'Suggested by you'")
    wait(for: [expectation(for: isMine, evaluatedWith: chess)], timeout: 10)
    keepScreenshot("Suggested by you")
    app.buttons["game-checkers"].tap()
    wait(
      for: [expectation(for: isMine, evaluatedWith: app.buttons["game-checkers"])], timeout: 10)
    XCTAssertFalse(chess.label.contains("Suggested"))
    app.buttons["game-checkers"].tap()
    let isNot = NSCompoundPredicate(notPredicateWithSubpredicate: isMine)
    wait(
      for: [expectation(for: isNot, evaluatedWith: app.buttons["game-checkers"])], timeout: 10)
  }

  @MainActor
  func test_S26_06_goingOnWithoutSomeone() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback", "-players", "3"]
    app.launch()
    XCTAssertTrue(app.navigationBars["Playing with Robin and Sam"].waitForExistence(timeout: 20))
    app.buttons["game-liarsDice"].tap()
    XCTAssertTrue(app.buttons["roll"].waitForExistence(timeout: 10))
    app.buttons["Drop connection"].tap()
    let waiting = app.staticTexts["waiting"]
    XCTAssertTrue(waiting.waitForExistence(timeout: 5))
    XCTAssertEqual(waiting.label, "Waiting for Sam")
    keepScreenshot("Waiting for Sam")
    app.buttons["go-on"].tap()
    let alert = app.alerts["Sam left"]
    XCTAssertTrue(alert.waitForExistence(timeout: 5))
    alert.buttons["OK"].tap()
    XCTAssertTrue(app.buttons["game-liarsDice"].waitForExistence(timeout: 5))
  }
}
