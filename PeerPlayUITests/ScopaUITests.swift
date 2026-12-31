import XCTest

final class ScopaUITests: XCTestCase {
  @MainActor
  func test_S18_08_aWholeRound() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback", "-seed", "5"]
    app.launch()
    let game = app.buttons["game-scopa"]
    XCTAssertTrue(app.buttons["game-battleships"].waitForExistence(timeout: 20))
    for _ in 0..<5 where !(game.exists && game.isHittable) { app.swipeUp(velocity: .slow) }
    game.tap()

    let hand = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'hand-'"))
    let table = app.descendants(matching: .any).matching(
      NSPredicate(format: "identifier BEGINSWITH 'table-'"))
    let nextRound = app.buttons["next-round"]
    XCTAssertTrue(hand.firstMatch.waitForExistence(timeout: 20))
    XCTAssertEqual(hand.count, 3)
    XCTAssertEqual(table.count, 4)
    keepScreenshot("Scopa")

    var played = 0
    var hasChosen = false
    let deadline = Date.now.addingTimeInterval(200)
    while !nextRound.exists, Date.now < deadline {
      let card = hand.firstMatch
      guard card.exists, card.isEnabled else { continue }
      card.tap()
      played += 1
      if app.staticTexts["What do you take?"].waitForExistence(timeout: 0.5) {
        if !hasChosen { keepScreenshot("Scopa choice") }
        hasChosen = true
        app.sheets.buttons.firstMatch.tap()
      }
      if played == 8 { keepScreenshot("Scopa later") }
    }
    XCTAssertTrue(nextRound.exists)
    // 36 cards are dealt to two hands.
    XCTAssertGreaterThanOrEqual(played, 18)
    XCTAssertTrue(app.descendants(matching: .any)["round-points"].firstMatch.exists)
    keepScreenshot("Scopa result")

    nextRound.tap()
    XCTAssertTrue(hand.firstMatch.waitForExistence(timeout: 10))
    XCTAssertTrue(app.staticTexts["Round 2 · First to 11 points"].exists)
  }
}
