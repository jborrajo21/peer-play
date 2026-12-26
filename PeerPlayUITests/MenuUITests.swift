import XCTest

final class MenuUITests: XCTestCase {
  @MainActor
  func test_S0_03_menuListsNineUnavailableGames() {
    let app = XCUIApplication()
    app.launch()
    let games = [
      "battleships", "checkers", "chess", "liarsDice", "crazyEights", "poker", "airHockey",
      "tiltMaze", "reactor",
    ]
    for game in games {
      let row = app.descendants(matching: .any)["game-\(game)"].firstMatch
      XCTAssertTrue(row.waitForExistence(timeout: 20), "\(game) is missing")
      XCTAssertTrue(row.label.contains("Unavailable"), "\(game) is not marked unavailable")
    }
  }
}
