import XCTest

final class ConnectFourUITests: XCTestCase {
  @MainActor
  private func open(_ arguments: [String] = []) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback"] + arguments
    app.launch()
    if arguments.isEmpty { app.openGame("connectFour") }
    XCTAssertTrue(app.buttons["column-0"].waitForExistence(timeout: 20))
    return app
  }

  /// The scripted player always drops into the first column with room.
  @MainActor
  func test_S19_06_winningAndPlayingAgain() {
    let app = open()
    let status = app.staticTexts["status"]
    func column(_ number: Int) -> String { app.buttons["column-\(number)"].value as? String ?? "" }
    func waitForMyTurn() {
      expectation(for: NSPredicate(format: "label == 'Your turn'"), evaluatedWith: status)
      waitForExpectations(timeout: 10)
    }
    XCTAssertEqual(column(3), "empty")
    for (number, discs) in [(3, "yours"), (4, "yours"), (5, "yours")] {
      waitForMyTurn()
      app.buttons["column-\(number)"].tap()
      expectation(for: NSPredicate { _, _ in column(number) == discs }, evaluatedWith: nil)
      waitForExpectations(timeout: 5)
    }
    waitForMyTurn()
    XCTAssertEqual(column(0), "Robin, Robin, Robin")
    keepScreenshot("Connect Four")
    app.buttons["column-6"].tap()
    let result = app.staticTexts["result"]
    XCTAssertTrue(result.waitForExistence(timeout: 10))
    XCTAssertEqual(result.label, "You won")
    keepScreenshot("Connect Four won")
    // Nothing more can be played.
    app.buttons["column-2"].tap()
    XCTAssertEqual(column(2), "empty")

    app.buttons["Play again"].tap()
    XCTAssertTrue(result.waitForNonExistence(timeout: 10))
    // The other player starts this time.
    expectation(for: NSPredicate { _, _ in column(0) == "Robin" }, evaluatedWith: nil)
    waitForExpectations(timeout: 10)
  }

  @MainActor
  func test_S19_06_aFullColumnDoesNothing() {
    let app = open(["-playAsGuest", "connectFour"])
    let first = app.buttons["column-0"]
    let status = app.staticTexts["status"]
    func contents() -> String { first.value as? String ?? "" }
    // Both drop into the first column until it is full.
    while !contents().hasSuffix("Full") {
      expectation(for: NSPredicate(format: "label == 'Your turn'"), evaluatedWith: status)
      waitForExpectations(timeout: 10)
      let before = contents()
      first.tap()
      expectation(for: NSPredicate { _, _ in contents() != before }, evaluatedWith: nil)
      waitForExpectations(timeout: 10)
    }
    expectation(for: NSPredicate(format: "label == 'Your turn'"), evaluatedWith: status)
    waitForExpectations(timeout: 10)
    let before = contents()
    first.tap()
    XCTAssertEqual(contents(), before)
    XCTAssertEqual(status.label, "Your turn")
  }
}

extension XCUIApplication {
  /// Taps a game on the home page, or in a session. The lists load only the rows near the screen.
  @MainActor
  func openGame(_ game: String) {
    let row = buttons["game-\(game)"]
    XCTAssertTrue(navigationBars.firstMatch.waitForExistence(timeout: 60))
    XCTAssertTrue(buttons["game-battleships"].waitForExistence(timeout: 20))
    for _ in 0..<12 where !(row.exists && row.isHittable) { swipeUp(velocity: .slow) }
    row.tap()
  }
}
