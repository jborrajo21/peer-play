import XCTest

final class CrazyEightsUITests: XCTestCase {
  @MainActor
  func test_S7_06_finishAMatchWithAnEightAndADraw() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback", "-seed", "42"]
    app.launch()
    let game = app.buttons["game-crazyEights"]
    XCTAssertTrue(game.waitForExistence(timeout: 20))
    game.tap()

    let draw = app.buttons["draw"]
    let pass = app.buttons["pass"]
    let result = app.staticTexts["result"]
    let playable = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH 'card-' AND enabled == true"))
    let eights = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH 'card-8-' AND enabled == true"))
    XCTAssertTrue(draw.waitForExistence(timeout: 10))
    keepScreenshot("Crazy Eights")

    var (hasDrawn, hasPlayedAnEight) = (false, false)
    let deadline = Date.now.addingTimeInterval(240)
    while !result.exists, Date.now < deadline {
      if draw.isEnabled, !hasDrawn || !hasPlayedAnEight || playable.count == 0 {
        // Draws until an eight turns up, and whenever nothing fits.
        draw.tap()
        // Only a real draw lets the player pass.
        let canPass = XCTNSPredicateExpectation(
          predicate: NSPredicate(format: "enabled == true"), object: pass)
        XCTAssertEqual(XCTWaiter.wait(for: [canPass], timeout: 5), .completed)
        hasDrawn = true
      }
      if eights.firstMatch.exists {
        let eight = eights.firstMatch.identifier
        eights.firstMatch.tap()
        let suit = app.buttons["Hearts"].firstMatch
        XCTAssertTrue(suit.waitForExistence(timeout: 5))
        if !hasPlayedAnEight { keepScreenshot("Choosing a suit") }
        suit.tap()
        XCTAssertTrue(app.buttons[eight].waitForNonExistence(timeout: 5))
        hasPlayedAnEight = true
      } else if playable.firstMatch.exists {
        playable.firstMatch.tap()
      } else if pass.exists, pass.isEnabled {
        pass.tap()
      }
      _ = result.waitForExistence(timeout: 0.5)
    }
    XCTAssertTrue(result.exists)
    XCTAssertTrue(hasDrawn)
    XCTAssertTrue(hasPlayedAnEight)
  }

  @MainActor
  func test_S28_04_wholeMatchesOfThreeAndFour() {
    for (arguments, others) in [
      (["-players", "3"], ["Robin", "Sam"]),
      (["-players", "4", "-playAsGuest", "crazyEights"], ["Sam", "Alex", "Robin"]),
    ] {
      let app = XCUIApplication()
      app.launchArguments = ["-loopback", "-seed", "42"] + arguments
      app.launch()
      if arguments.count == 2 { choose("crazyEights", in: app) }
      let draw = app.buttons["draw"]
      let pass = app.buttons["pass"]
      let result = app.staticTexts["result"]
      let playable = app.buttons.matching(
        NSPredicate(format: "identifier BEGINSWITH 'card-' AND enabled == true"))
      XCTAssertTrue(draw.waitForExistence(timeout: 20))
      for name in others {
        let label = NSPredicate(format: "label BEGINSWITH %@", "\(name) has ")
        XCTAssertTrue(
          app.descendants(matching: .any).matching(label).firstMatch.exists, name)
      }
      keepScreenshot("Crazy Eights of \(others.count + 1)")
      let deadline = Date.now.addingTimeInterval(200)
      while !result.exists, Date.now < deadline {
        if playable.firstMatch.exists {
          playable.firstMatch.tap()
          let suit = app.buttons["Hearts"].firstMatch
          if suit.waitForExistence(timeout: 0.5) { suit.tap() }
        } else if draw.exists, draw.isEnabled {
          draw.tap()
        } else if pass.exists, pass.isEnabled {
          pass.tap()
        }
        _ = result.waitForExistence(timeout: 0.3)
      }
      XCTAssertTrue(result.exists)
      keepScreenshot("Crazy Eights result of \(others.count + 1)")
    }
  }
}
