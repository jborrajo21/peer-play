import XCTest

final class TiltMazeUITests: XCTestCase {
  @MainActor
  func test_draggingRollsTheMarbleAndTheMazeIsShown() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback", "-seed", "1"]
    app.launch()
    let game = app.buttons["game-tiltMaze"]
    XCTAssertTrue(game.waitForExistence(timeout: 20))
    game.tap()
    let maze = app.descendants(matching: .any)["maze"].firstMatch
    XCTAssertTrue(maze.waitForExistence(timeout: 10))
    XCTAssertEqual(app.staticTexts["hint"].label, "Tilt to roll. The key opens Robin’s gate")
    let before = maze.screenshot().pngRepresentation
    keepScreenshot("Tilt maze")
    let middle = maze.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    middle.press(
      forDuration: 0.1, thenDragTo: middle.withOffset(CGVector(dx: 80, dy: 80)),
      withVelocity: .slow, thenHoldForDuration: 1)
    XCTAssertNotEqual(maze.screenshot().pngRepresentation, before)
  }

  /// The scripted player hosts and starts, so the marble arrives here from the other phone.
  @MainActor
  func test_theGuestSeesTheirOwnHalf() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback", "-seed", "1", "-playAsGuest", "tiltMaze"]
    app.launch()
    let maze = app.descendants(matching: .any)["maze"].firstMatch
    XCTAssertTrue(maze.waitForExistence(timeout: 20))
    XCTAssertTrue(app.staticTexts["hint"].exists)
  }
}
