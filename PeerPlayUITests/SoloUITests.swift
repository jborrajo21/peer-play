import XCTest

final class SoloUITests: XCTestCase {
  @MainActor
  private func launch(_ arguments: [String] = []) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = arguments
    app.launch()
    XCTAssertTrue(app.buttons["game-checkers"].waitForExistence(timeout: 20))
    return app
  }

  @MainActor
  func test_S15_07_playAloneAtAChosenLevel() {
    let app = launch()
    app.buttons["game-checkers"].tap()
    let hard = app.buttons["Hard"].firstMatch
    XCTAssertTrue(hard.waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Easy"].exists && app.buttons["Medium"].exists)
    XCTAssertFalse(app.buttons["Continue"].exists)
    keepScreenshot("Level")
    hard.tap()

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
    XCTAssertTrue(app.buttons["game-checkers"].waitForExistence(timeout: 20))
    app.buttons["game-checkers"].tap()
    let resume = app.buttons["Continue"].firstMatch
    XCTAssertTrue(resume.waitForExistence(timeout: 5))
    keepScreenshot("Level with an open game")
    resume.tap()
    XCTAssertTrue(square("2-2").waitForExistence(timeout: 10))
    XCTAssertEqual(square("2-2").value as? String, "empty")

    // Quitting returns to the home page.
    app.buttons["Quit"].tap()
    app.buttons["Quit match"].firstMatch.tap()
    XCTAssertTrue(app.buttons["game-checkers"].waitForExistence(timeout: 5))
    app.buttons["game-checkers"].tap()
    XCTAssertTrue(hard.waitForExistence(timeout: 5))
    XCTAssertFalse(resume.exists)
  }

  @MainActor
  func test_S15_07_everyGameStarts() {
    let app = launch()
    let games = [
      "battleships", "checkers", "chess", "connectFour", "dotsAndBoxes", "liarsDice", "dominoes",
      "pool",
      "crazyEights",
      "poker",
      "blackjack", "scopa", "airHockey", "pingPong",
    ]
    for game in chosenGames(from: games) {
      let row = app.buttons["game-\(game)"]
      XCTAssertTrue(app.textFields["player-name"].waitForExistence(timeout: 5), game)
      // The list only loads rows near the screen.
      for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow) }
      row.tap()
      XCTAssertTrue(app.buttons["Easy"].firstMatch.waitForExistence(timeout: 5), game)
      app.buttons["Easy"].firstMatch.tap()
      XCTAssertTrue(app.buttons["Quit"].waitForExistence(timeout: 10), game)
      app.buttons["Quit"].tap()
      app.buttons["Quit match"].firstMatch.tap()
    }
  }

  @MainActor
  func test_S15_06_gamesForTwoDoNotAskForALevel() {
    let app = launch()
    let row = app.descendants(matching: .any)["game-reactor"].firstMatch
    for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow) }
    for game in ["game-tiltMaze", "game-reactor"] {
      app.descendants(matching: .any)[game].firstMatch.tap()
      XCTAssertFalse(app.buttons["Easy"].waitForExistence(timeout: 1), game)
    }
  }
}
