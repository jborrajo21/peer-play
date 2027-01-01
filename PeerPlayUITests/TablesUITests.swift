import XCTest

/// Every game for four with four players, on whatever device this runs.
final class TablesUITests: XCTestCase {
  private static let games = chosenGames(from: [
    "dotsAndBoxes", "liarsDice", "dominoes", "pool", "crazyEights", "poker", "blackjack", "scopa",
    "wavelength",
  ])

  override func tearDown() async throws {
    await MainActor.run { XCUIDevice.shared.orientation = .portrait }
  }

  @MainActor
  func test_S34_06_everyTableFits() throws {
    for game in Self.games {
      let app = open(game, ["-players", "4"])
      // The tallest page: the others have played, and the buttons and the slider are there.
      if game == "poker" { XCTAssertTrue(app.buttons["raise"].waitForExistence(timeout: 20)) }
      try check(app, "\(game) tall")
      if app.windows.firstMatch.frame.width > 700 {
        XCUIDevice.shared.orientation = .landscapeLeft
        expectation(
          for: NSPredicate { _, _ in
            MainActor.assumeIsolated {
              let window = app.windows.firstMatch.frame
              return window.width > window.height
            }
          }, evaluatedWith: nil)
        waitForExpectations(timeout: 10)
        try check(app, "\(game) wide")
        XCUIDevice.shared.orientation = .portrait
      }
      app.terminate()
    }
  }

  @MainActor
  private func check(_ app: XCUIApplication, _ name: String) throws {
    let window = app.windows.firstMatch.frame
    let area = playArea(app).frame
    keepScreenshot("Table \(name)")
    XCTAssertEqual(area.midX, window.midX, accuracy: 2, name)
    XCTAssertGreaterThanOrEqual(area.minY, app.navigationBars.firstMatch.frame.maxY - 1, name)
    XCTAssertLessThanOrEqual(area.maxY, window.maxY, "\(name) does not fit")
    for button in try controls([.button, .slider], in: app) {
      XCTAssertTrue(
        window.insetBy(dx: -1, dy: -1).contains(button.frame), "\(name): \(button.label)")
    }
  }
}
