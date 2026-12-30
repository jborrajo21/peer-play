import XCTest

final class PokerUITests: XCTestCase {
  @MainActor
  func test_S8_09_aFoldAndAShowdown() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback"]
    app.launch()
    let game = app.buttons["game-poker"]
    XCTAssertTrue(game.waitForExistence(timeout: 20))
    game.tap()

    let status = app.staticTexts["status"]
    let nextHand = app.buttons["next-hand"]
    let fold = app.buttons["Fold"]
    let hiddenCards = app.descendants(matching: .any).matching(
      NSPredicate(format: "label == 'Face-down card'"))
    // The player who goes first has the button and must match the big blind.
    XCTAssertTrue(fold.waitForExistence(timeout: 20))
    XCTAssertTrue(app.buttons["Call 10"].exists)
    fold.tap()
    XCTAssertTrue(nextHand.waitForExistence(timeout: 10))
    XCTAssertEqual(status.label, "You folded. Robin wins 20.")
    XCTAssertEqual(app.staticTexts["my-chips"].label, "990 chips")
    // Robin's cards turn over, also after a fold.
    expectation(for: NSPredicate(format: "count == 0"), evaluatedWith: hiddenCards)
    waitForExpectations(timeout: 5)
    keepScreenshot("Fold")
    nextHand.tap()
    XCTAssertTrue(hiddenCards.firstMatch.waitForExistence(timeout: 10))
    XCTAssertEqual(hiddenCards.count, 2)

    // Robin only checks and calls, so checking leads to a showdown.
    let check = app.buttons["Check"]
    var hasBet = false
    let deadline = Date.now.addingTimeInterval(60)
    while !nextHand.exists, Date.now < deadline {
      if check.waitForExistence(timeout: 5) {
        if hasBet {
          check.tap()
        } else {
          app.buttons["raise"].tap()
          hasBet = true
        }
      }
      if app.staticTexts["pot"].label == "Pot 80", check.exists { keepScreenshot("Poker") }
    }
    XCTAssertTrue(nextHand.exists)
    expectation(for: NSPredicate(format: "count == 0"), evaluatedWith: hiddenCards)
    waitForExpectations(timeout: 5)
    XCTAssertEqual(app.staticTexts["pot"].label, "Pot 80")
    XCTAssertTrue(status.label.contains(" 80 with ") || status.label == "Split pot of 80")
    keepScreenshot("Showdown")
  }
}
