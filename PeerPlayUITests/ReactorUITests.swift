import XCTest

final class ReactorUITests: XCTestCase {
  /// Seed 5 gives a pulse (6), a switchboard (down, down, up, up, up) and a level (30° left).
  @MainActor
  func test_S11_10_winOneRoundLoseOneAndSwapRoles() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback", "-seed", "5"]
    app.launch()
    let game = app.buttons["game-reactor"]
    XCTAssertTrue(game.waitForExistence(timeout: 20))
    game.tap()

    // First as the operator.
    let level = app.buttons["level-one"]
    XCTAssertTrue(level.waitForExistence(timeout: 10))
    level.tap()
    let serial = app.staticTexts["serial"]
    XCTAssertTrue(serial.waitForExistence(timeout: 10))
    XCTAssertEqual(serial.label, "Serial JK-76")
    XCTAssertFalse(app.buttons["expert-key"].exists)
    keepScreenshot("Reactor operator")

    app.buttons["show-pattern"].tap()
    XCTAssertTrue(
      app.descendants(matching: .any)["Short, short, short"].waitForExistence(timeout: 5))
    app.buttons["confirm-number"].tap()
    XCTAssertTrue(app.staticTexts["Strikes: 1 of 3"].waitForExistence(timeout: 5))
    let more = app.buttons["number-Increment"]
    for _ in 0..<5 { more.tap() }
    app.buttons["confirm-number"].tap()
    XCTAssertTrue(app.buttons["confirm-number"].waitForNonExistence(timeout: 5))

    for index in 3...5 { app.buttons["switch-\(index)"].tap() }
    app.buttons["confirm-switches"].tap()
    XCTAssertTrue(app.buttons["confirm-switches"].waitForNonExistence(timeout: 5))

    let less = app.buttons["angle-Decrement"]
    for _ in 0..<6 { less.tap() }
    app.buttons["hold-angle"].tap()
    let result = app.staticTexts["result"]
    XCTAssertTrue(result.waitForExistence(timeout: 10))
    XCTAssertEqual(result.label, "You did it together")

    // Then as the expert, while Robin gives wrong answers.
    app.buttons["Play again"].tap()
    let key = app.buttons["expert-key"]
    XCTAssertTrue(key.waitForExistence(timeout: 20))
    XCTAssertFalse(serial.exists)
    key.tap()
    keepScreenshot("Reactor manual")
    XCTAssertTrue(result.waitForExistence(timeout: 60))
    XCTAssertEqual(result.label, "You lost this one together")
  }

  @MainActor
  func test_theTutorialExplainsEveryModule() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback", "-seed", "5"]
    app.launch()
    let game = app.buttons["game-reactor"]
    XCTAssertTrue(game.waitForExistence(timeout: 20))
    game.tap()
    let tutorial = app.buttons["level-tutorial"]
    XCTAssertTrue(tutorial.waitForExistence(timeout: 10))
    tutorial.tap()
    XCTAssertTrue(app.staticTexts["Mistakes: 0"].waitForExistence(timeout: 10))
    // An iPad cannot vibrate.
    let pulse = UIDevice.current.userInterfaceIdiom == .pad ? "Tap See" : "Tap Feel"
    for start in [
      "Read the colours", "\(pulse) the pulse", "Tell Robin the last", "Tell Robin the lamp",
    ] {
      let text = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", start))
      XCTAssertTrue(text.firstMatch.exists, start)
    }
  }
}
