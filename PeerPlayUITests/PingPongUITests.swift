import XCTest

final class PingPongUITests: XCTestCase {
  /// Robin misses the first ball, and returns the second one.
  @MainActor
  func test_S13_07_serveThenWinAndLoseAPoint() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback"]
    app.launch()
    let game = app.buttons["game-pingPong"]
    XCTAssertTrue(game.waitForExistence(timeout: 20))
    game.tap()
    let table = app.descendants(matching: .any)["table"].firstMatch
    XCTAssertTrue(table.waitForExistence(timeout: 10))
    let score = app.staticTexts["score"]
    XCTAssertEqual(score.label, "You 0 – 0 Robin")
    let hint = app.staticTexts["serve"]
    XCTAssertTrue(hint.waitForExistence(timeout: 5))
    keepScreenshot("Ping pong")

    func point(_ x: Double, _ y: Double) -> XCUICoordinate {
      table.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }
    func wait(for text: String) {
      expectation(for: NSPredicate(format: "label == %@", text), evaluatedWith: score)
      waitForExpectations(timeout: 15)
    }
    point(0.5, 0.96).press(forDuration: 0.3, thenDragTo: point(0.5, 0.72))
    wait(for: "You 1 – 0 Robin")

    // Serve again, and then leave the ball alone.
    XCTAssertTrue(hint.waitForExistence(timeout: 5))
    point(0.5, 0.96).press(forDuration: 0.3, thenDragTo: point(0.5, 0.72))
    point(0.03, 0.97).tap()
    wait(for: "You 1 – 1 Robin")
    // Two serves each, so now it is Robin's turn.
    XCTAssertFalse(app.staticTexts["Swipe up to serve"].exists)
  }
}
