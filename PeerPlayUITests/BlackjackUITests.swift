import XCTest

final class BlackjackUITests: XCTestCase {
  @MainActor
  func test_S17_07_aWholeMatch() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback"]
    app.launch()
    let game = app.buttons["game-blackjack"]
    XCTAssertTrue(app.buttons["game-battleships"].waitForExistence(timeout: 20))
    for _ in 0..<5 where !(game.exists && game.isHittable) { app.swipeUp(velocity: .slow) }
    game.tap()

    let stand = app.buttons["Stand"]
    let hit = app.buttons["Hit"]
    let nextRound = app.buttons["next-round"]
    let playAgain = app.buttons["Play again"]
    let hiddenCards = app.descendants(matching: .any).matching(
      NSPredicate(format: "label == 'Face-down card'"))
    XCTAssertTrue(stand.waitForExistence(timeout: 20))
    XCTAssertEqual(hiddenCards.count, 1)
    keepScreenshot("Blackjack")

    var hasSeenResult = false
    let deadline = Date.now.addingTimeInterval(200)
    while !playAgain.exists, Date.now < deadline {
      if nextRound.exists {
        if !hasSeenResult {
          // Robin's cards turn over.
          expectation(for: NSPredicate(format: "count == 0"), evaluatedWith: hiddenCards)
          waitForExpectations(timeout: 5)
          keepScreenshot("Blackjack result")
          hasSeenResult = true
        }
        nextRound.tap()
        _ = stand.waitForExistence(timeout: 5)
      } else if stand.exists, let total = Int(app.staticTexts["my-total"].label) {
        // Plays like the bank in a casino, and doubles with 10 or 11.
        if app.buttons["Double"].isEnabled, (10...11).contains(total) {
          app.buttons["Double"].tap()
        } else if total < 17, hit.isEnabled {
          hit.tap()
        } else {
          stand.tap()
        }
      } else if stand.exists {
        stand.tap()  // A blackjack.
      }
    }
    XCTAssertTrue(playAgain.exists)
    XCTAssertTrue(hasSeenResult)
    keepScreenshot("Blackjack end")
  }
}
