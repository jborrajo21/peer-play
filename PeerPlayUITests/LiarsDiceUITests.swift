import XCTest

final class LiarsDiceUITests: XCTestCase {
  @MainActor
  func test_S6_06_diceAreHiddenUntilHeldAndAMatchReachesElimination() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback", "-seed", "42"]
    app.launch()
    let game = app.buttons["game-liarsDice"]
    XCTAssertTrue(game.waitForExistence(timeout: 20))
    game.tap()
    let roll = app.buttons["roll"]
    XCTAssertTrue(roll.waitForExistence(timeout: 10))
    roll.tap()

    // Seed 42 gives the host 1, 1, 2, 2, 5.
    let dice = app.descendants(matching: .any)["my-dice"].firstMatch
    XCTAssertTrue(dice.waitForExistence(timeout: 10))
    XCTAssertEqual(dice.value as? String, "covered")
    var valueWhileHeld: String?
    var screenshot: XCUIScreenshot?
    let timer = Timer(timeInterval: 1.5, repeats: false) { _ in
      MainActor.assumeIsolated {
        valueWhileHeld = dice.value as? String
        screenshot = XCUIScreen.main.screenshot()
      }
    }
    RunLoop.main.add(timer, forMode: .common)
    dice.press(forDuration: 4)
    if let screenshot { keep(screenshot, named: "Holding dice") }
    XCTAssertEqual(valueWhileHeld, "1, 1, 2, 2, 5")
    XCTAssertEqual(dice.value as? String, "covered")

    let result = app.staticTexts["result"]
    let call = app.buttons["Call liar"]
    let bid = app.buttons["place-bid"]
    var hasCaptured = false
    let deadline = Date.now.addingTimeInterval(180)
    while !result.exists, Date.now < deadline {
      if roll.exists {
        if !hasCaptured { keepScreenshot("Reveal") }
        hasCaptured = true
        roll.tap()
      } else if call.exists {
        call.tap()
      } else if bid.exists {
        bid.tap()
      }
      _ = result.waitForExistence(timeout: 0.5)
    }
    XCTAssertTrue(result.exists)
    XCTAssertFalse(roll.exists)
  }
}
