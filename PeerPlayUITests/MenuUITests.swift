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
      "Battleships", "Checkers", "Chess", "Connect Four", "Dots and Boxes", "Liar’s Dice",
      "Dominoes", "8-Ball Pool",
      "Crazy Eights", "Poker",
      "Blackjack",
      "Scopa",
      "Air Hockey",
      "Ping Pong", "Tilt Maze", "Reactor", "Wavelength",
    ]
    let onlyForTwo = ["Tilt Maze", "Reactor", "Wavelength"]
    let rows = app.descendants(matching: .any)
      .matching(NSPredicate(format: "identifier BEGINSWITH 'game-'"))
    XCTAssertTrue(app.textFields["player-name"].waitForExistence(timeout: 20))

    XCTAssertFalse(app.buttons["Play online"].exists)
    XCTAssertTrue(app.buttons["Play with others"].exists)
    XCTAssertFalse(app.buttons["Play against the computer"].exists)
    keepScreenshot("Menu")

    // The list only loads rows near the screen, so collect them while scrolling.
    var labels: [String] = []
    for _ in 0..<12 {
      for row in rows.allElementsBoundByIndex where !labels.contains(row.label) {
        labels.append(row.label)
      }
      app.swipeUp(velocity: .slow)
    }
    XCTAssertEqual(
      labels, titles.map { onlyForTwo.contains($0) ? "\($0), Connect to play" : $0 })
    keepScreenshot("Menu games")
  }
}
