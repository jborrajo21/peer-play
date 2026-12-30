import XCTest

final class OnlineUITests: XCTestCase {
  @MainActor
  private func open(_ arguments: [String]) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = arguments
    app.launch()
    let link = app.buttons["Play online"]
    XCTAssertTrue(link.waitForExistence(timeout: 20))
    link.tap()
    XCTAssertTrue(app.navigationBars["Play online"].waitForExistence(timeout: 5))
    return app
  }

  /// Robin waits with a match on a relay inside the app, and the connection breaks once.
  @MainActor
  func test_S16_08_joinAndPlay() {
    let app = open(["-localRelay"])
    let join = app.buttons["Join a match"]
    XCTAssertTrue(join.waitForExistence(timeout: 10))
    XCTAssertFalse(join.isEnabled)
    let field = app.textFields["online-code-field"]
    field.tap()
    field.typeText("abcd efgh jkl")
    XCTAssertFalse(join.isEnabled)
    field.typeText("m")
    keepScreenshot("Join online")
    join.tap()

    XCTAssertTrue(app.navigationBars["Playing with Robin"].waitForExistence(timeout: 20))
    XCTAssertTrue(app.descendants(matching: .any)["game-checkers"].firstMatch.exists)
    XCTAssertFalse(app.descendants(matching: .any)["game-airHockey"].firstMatch.exists)
    keepScreenshot("Online lobby")

    // Robin starts checkers. This player is the guest, whose men are in the last rows.
    let status = app.staticTexts["status"]
    XCTAssertTrue(status.waitForExistence(timeout: 20))
    let isMyTurn = NSPredicate(format: "label BEGINSWITH 'Your turn'")
    func square(_ name: String) -> XCUIElement {
      app.descendants(matching: .any)["square-\(name)"].firstMatch
    }
    expectation(for: isMyTurn, evaluatedWith: status)
    waitForExpectations(timeout: 20)
    square("5-5").tap()
    square("4-4").tap()
    // Then the connection breaks, comes back by itself, and Robin answers.
    XCTAssertTrue(app.staticTexts["waiting"].waitForExistence(timeout: 10))
    XCTAssertTrue(app.staticTexts["waiting"].waitForNonExistence(timeout: 20))
    expectation(for: isMyTurn, evaluatedWith: status)
    waitForExpectations(timeout: 20)
    XCTAssertNotEqual(square("5-5").value as? String, "your man")
  }

  @MainActor
  func test_S16_08_hostShowsACodeToSend() {
    let app = open(["-localRelay"])
    let host = app.buttons["Host a match"]
    XCTAssertTrue(host.waitForExistence(timeout: 10))
    host.tap()
    let code = app.staticTexts["online-code"]
    XCTAssertTrue(code.waitForExistence(timeout: 5))
    // Read out letter by letter.
    XCTAssertEqual(code.label.filter { !" -".contains($0) }.count, 12)
    XCTAssertTrue(app.buttons["Send the code"].exists)
    keepScreenshot("Host online")
    app.buttons["Cancel"].tap()
    XCTAssertTrue(host.waitForExistence(timeout: 5))
  }

  @MainActor
  func test_S16_06_withoutARelayThePageSaysSo() {
    let app = open(["-noRelay"])
    XCTAssertTrue(app.staticTexts["online-unavailable"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Host a match"].exists)
  }

  @MainActor
  func test_S16_06_anUnreachableRelayIsReported() {
    let app = open(["-deadRelay"])
    app.buttons["Host a match"].tap()
    let error = app.descendants(matching: .any)["online-error"].firstMatch
    XCTAssertTrue(error.waitForExistence(timeout: 15))
    XCTAssertTrue(app.buttons["Try again"].exists)
    app.buttons["Cancel"].tap()
    XCTAssertTrue(app.buttons["Host a match"].waitForExistence(timeout: 5))
  }
}
