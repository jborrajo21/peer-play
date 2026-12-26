import XCTest

final class BattleshipsUITests: XCTestCase {
  /// The scripted guest puts one ship on each of the first five rows, from the left edge.
  @MainActor
  func test_S3_07_S3_10_placeWinSeeTheTallyAndRematch() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback"]
    app.launch()
    let game = app.buttons["game-battleships"]
    XCTAssertTrue(game.waitForExistence(timeout: 20))
    game.tap()

    let ready = app.buttons["Ready"]
    XCTAssertTrue(ready.waitForExistence(timeout: 10))
    app.buttons["Shuffle"].tap()
    keepScreenshot("Placing ships")
    ready.tap()

    for (y, length) in [5, 4, 3, 3, 2].enumerated() {
      for x in 0..<length {
        let cell = app.descendants(matching: .any)["target-\(x)-\(y)"].firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 10))
        cell.tap()
      }
      if y == 1 { keepScreenshot("Firing") }
    }
    let result = app.staticTexts["result"]
    XCTAssertTrue(result.waitForExistence(timeout: 10))
    XCTAssertEqual(result.label, "You won")
    XCTAssertEqual(app.staticTexts["tally"].label, "1 won, 0 lost")
    keepScreenshot("Result")

    app.buttons["Play again"].tap()
    XCTAssertTrue(ready.waitForExistence(timeout: 10))
    XCTAssertFalse(result.exists)

    // The menu shows the same tally.
    app.buttons["Quit"].tap()
    app.buttons["Quit match"].tap()
    XCTAssertTrue(game.waitForExistence(timeout: 10))
    XCTAssertTrue(game.label.contains("1 won, 0 lost"))
  }
}
