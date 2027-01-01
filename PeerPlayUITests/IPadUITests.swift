import XCTest

/// Only run on iPads, by scripts/validate.sh.
final class IPadUITests: XCTestCase {
  override func setUp() async throws { continueAfterFailure = true }

  override func tearDown() async throws {
    await MainActor.run { XCUIDevice.shared.orientation = .portrait }
  }

  @MainActor
  private func turn(_ app: XCUIApplication, _ orientation: UIDeviceOrientation) {
    XCUIDevice.shared.orientation = orientation
    let isTurned = NSPredicate { _, _ in
      let size = app.windows.firstMatch.frame.size
      return (size.width > size.height) == orientation.isLandscape
    }
    expectation(for: isTurned, evaluatedWith: nil)
    waitForExpectations(timeout: 10)
  }

  @MainActor
  func test_S25_01_S25_02_everyGameFitsBothWaysRound() throws {
    for game in chosenGames(from: everyGame) {
      XCUIDevice.shared.orientation = .portrait
      let app = open(game)
      if game == "chess" {  // The arrows come with the first move.
        for row in [1, 3] { app.descendants(matching: .any)["square-\(row)-3"].firstMatch.tap() }
        XCTAssertTrue(app.buttons["step-back"].waitForExistence(timeout: 10))
      }
      for (orientation, name) in [(UIDeviceOrientation.portrait, "tall"), (.landscapeLeft, "wide")]
      {
        turn(app, orientation)
        keepScreenshot("iPad \(game) \(name)")
        try check(app, game, name)
      }
      app.terminate()
    }
  }

  @MainActor
  private func check(_ app: XCUIApplication, _ game: String, _ name: String) throws {
    let window = app.windows.firstMatch.frame
    XCTAssertGreaterThan(window.width, 700, "This is not an iPad")
    let area = playArea(app).frame
    let bar = app.navigationBars.firstMatch.frame
    XCTAssertEqual(area.midX, window.midX, accuracy: 2, "\(game) \(name)")
    XCTAssertGreaterThanOrEqual(area.minY, bar.maxY - 1, "\(game) \(name) is under the bar")
    guard game != "reactor" else { return }  // Its modules scroll.
    XCTAssertLessThanOrEqual(area.maxY, window.maxY, "\(game) \(name) does not fit")
    if game == "battleships" {
      let last = app.descendants(matching: .any)["own-9-9"].firstMatch.frame
      XCTAssertLessThanOrEqual(last.maxY, window.maxY, "The fleet does not fit \(name)")
    }
    if game == "poker" {
      let card = app.descendants(matching: .any)["Face-down card"].firstMatch.frame
      XCTAssertGreaterThan(card.width, 50, "Cards are too small \(name)")
    }
    if !["airHockey", "pingPong", "tiltMaze"].contains(game) {
      // A page that fits does not move. Beside the game, where a touch does nothing else.
      let side = app.windows.firstMatch
      side.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.7)).press(
        forDuration: 0.05,
        thenDragTo: side.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.3)))
      // The lower edge: a disc that falls into Connect Four reaches above the grid for a moment.
      XCTAssertEqual(
        playArea(app).frame.maxY, area.maxY, accuracy: 1, "\(game) \(name) has to scroll")
    }
    for button in try controls([.button, .slider], in: app) {
      XCTAssertTrue(
        window.insetBy(dx: -1, dy: -1).contains(button.frame),
        "\(game) \(name): \(button.label) is outside")
    }
    let boards = [
      "battleships", "checkers", "chess", "connectFour", "dotsAndBoxes", "airHockey", "pingPong",
      "tiltMaze",
    ]
    if boards.contains(game) {
      // Large, but in proportion to the shorter side.
      let share = boardWidth(app, game) / min(window.width, window.height)
      XCTAssertGreaterThanOrEqual(
        share, 0.45, game)
    }
  }

  @MainActor
  func test_S25_03_homePageAndLevels() {
    XCUIDevice.shared.orientation = .portrait
    let app = XCUIApplication()
    app.launch()
    let row = app.buttons["game-checkers"]
    XCTAssertTrue(row.waitForExistence(timeout: 20))
    for (orientation, name) in [(UIDeviceOrientation.portrait, "tall"), (.landscapeLeft, "wide")] {
      turn(app, orientation)
      let window = app.windows.firstMatch.frame
      XCTAssertEqual(row.frame.midX, window.midX, accuracy: 2, name)
      XCTAssertLessThanOrEqual(row.frame.width, 660, name)
      keepScreenshot("iPad home \(name)")
    }
    row.tap()
    let easy = app.buttons["Easy"].firstMatch
    XCTAssertTrue(easy.waitForExistence(timeout: 5))
    keepScreenshot("iPad level")
    easy.tap()
    let quit = app.buttons["Quit"]
    XCTAssertTrue(quit.waitForExistence(timeout: 10))
    quit.tap()
    XCTAssertTrue(app.buttons["Quit match"].firstMatch.waitForExistence(timeout: 5))
    keepScreenshot("iPad quit")
    app.buttons["Quit match"].firstMatch.tap()
    XCTAssertTrue(row.waitForExistence(timeout: 5))
  }
}
