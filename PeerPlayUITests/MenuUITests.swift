import XCTest

final class MenuUITests: XCTestCase {
  @MainActor
  func test_S0_03_menuListsAllGames() {
    checkMenu(launchArguments: [])
  }

  @MainActor
  func test_menuWorksAtTheLargestTextSize() {
    checkMenu(launchArguments: [
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
    ])
  }

  @MainActor
  private func checkMenu(launchArguments: [String]) {
    let app = XCUIApplication()
    app.launchArguments = launchArguments
    app.launch()
    let titles = [
      "Battleships", "Checkers", "Chess", "Liar’s Dice", "Crazy Eights", "Poker", "Air Hockey",
      "Ping Pong", "Tilt Maze", "Reactor",
    ]
    let available = [
      "Battleships", "Checkers", "Chess", "Liar’s Dice", "Crazy Eights", "Poker", "Air Hockey",
      "Ping Pong", "Tilt Maze", "Reactor",
    ]
    let rows = app.descendants(matching: .any)
      .matching(NSPredicate(format: "identifier BEGINSWITH 'game-'"))
    XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 20))

    // The list only loads rows near the screen, so collect them while scrolling.
    var labels: [String] = []
    for _ in 0..<12 {
      for row in rows.allElementsBoundByIndex where !labels.contains(row.label) {
        labels.append(row.label)
      }
      app.swipeUp(velocity: .slow)
    }
    XCTAssertEqual(
      labels, titles.map { "\($0), \(available.contains($0) ? "Connect to play" : "Unavailable")" })
  }
}
