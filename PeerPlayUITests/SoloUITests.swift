import XCTest

final class SoloUITests: XCTestCase {
  @MainActor
  private func launch(_ arguments: [String] = []) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = arguments
    app.launch()
    let link = app.buttons["Play against the computer"]
    XCTAssertTrue(link.waitForExistence(timeout: 20))
    link.tap()
    XCTAssertTrue(app.buttons["solo-checkers"].waitForExistence(timeout: 5))
    return app
  }

  @MainActor
  func test_S15_07_playAloneAtAChosenLevel() {
    let app = launch()
    XCTAssertFalse(app.buttons["solo-tiltMaze"].exists)
    XCTAssertFalse(app.buttons["solo-reactor"].exists)
    app.buttons["Hard"].tap()
    XCTAssertTrue(app.buttons["Hard"].isSelected)
    keepScreenshot("Play alone")
    app.buttons["solo-checkers"].tap()

    let status = app.staticTexts["status"]
    XCTAssertTrue(status.waitForExistence(timeout: 10))
    let isMyTurn = NSPredicate(format: "label BEGINSWITH 'Your turn'")
    expectation(for: isMyTurn, evaluatedWith: status)
    waitForExpectations(timeout: 10)
    func square(_ name: String) -> XCUIElement {
      app.descendants(matching: .any)["square-\(name)"].firstMatch
    }
    func men() -> [String] {
      app.descendants(matching: .any).matching(NSPredicate(format: "value BEGINSWITH 'Computer'"))
        .allElementsBoundByIndex.map(\.identifier).sorted()
    }
    let before = men()
    square("2-2").tap()
    square("3-3").tap()
    // The computer moves, and then it is this player's turn again.
    expectation(for: NSPredicate { _, _ in men() != before }, evaluatedWith: nil)
    waitForExpectations(timeout: 15)
    expectation(for: isMyTurn, evaluatedWith: status)
    waitForExpectations(timeout: 10)
    keepScreenshot("Against the computer")

    // Leaving the app for a moment changes nothing.
    XCUIDevice.shared.press(.home)
    XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10))
    app.activate()
    XCTAssertTrue(square("3-3").waitForExistence(timeout: 10))
    expectation(for: isMyTurn, evaluatedWith: status)
    waitForExpectations(timeout: 10)

    // Closing the app keeps the game.
    app.terminate()
    app.launch()
    app.buttons["Play against the computer"].tap()
    let resume = app.buttons["Continue Checkers"]
    XCTAssertTrue(resume.waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Hard"].isSelected)
    resume.tap()
    XCTAssertTrue(square("2-2").waitForExistence(timeout: 10))
    XCTAssertEqual(square("2-2").value as? String, "empty")

    // Quitting returns to the choice of games.
    app.buttons["Quit"].tap()
    app.buttons["Quit match"].firstMatch.tap()
    XCTAssertTrue(app.buttons["solo-checkers"].waitForExistence(timeout: 5))
    XCTAssertFalse(resume.exists)
  }

  @MainActor
  func test_S15_07_everyGameStarts() {
    let app = launch()
    for game in [
      "battleships", "checkers", "chess", "liarsDice", "crazyEights", "poker", "airHockey",
      "pingPong",
    ] {
      let row = app.buttons["solo-\(game)"]
      XCTAssertTrue(row.waitForExistence(timeout: 5), game)
      for _ in 0..<5 where !row.isHittable { app.swipeUp(velocity: .slow) }
      row.tap()
      XCTAssertTrue(app.buttons["Quit"].waitForExistence(timeout: 10), game)
      app.buttons["Quit"].tap()
      app.buttons["Quit match"].firstMatch.tap()
    }
  }
}
