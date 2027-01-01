import XCTest

let everyGame = [
  "battleships", "checkers", "chess", "connectFour", "dotsAndBoxes", "liarsDice", "dominoes",
  "pool",
  "crazyEights",
  "poker",
  "blackjack", "scopa", "airHockey", "pingPong", "tiltMaze", "reactor", "wavelength",
]

/// Every game in loopback mode, for the tests of how they look.
extension XCTestCase {
  /// Starts a game and goes past its first questions, to the screen that is played on.
  @MainActor
  func open(_ game: String, _ arguments: [String] = []) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback", "-seed", "5"] + arguments
    app.launch()
    choose(game, in: app)
    let first: XCUIElement? =
      switch game {
      case "chess": app.buttons["No clock"]
      case "battleships": app.buttons["Ready"]
      case "liarsDice": app.buttons["roll"]
      case "reactor": app.buttons["level-one"]
      default: nil
      }
    if let first {
      // Lists load only the rows near the screen.
      _ = first.waitForExistence(timeout: 5)
      for _ in 0..<8 where !first.exists || !first.isHittable { app.swipeUp(velocity: .slow) }
      first.tap()
    }
    _ = playArea(app).waitForExistence(timeout: 5)
    for _ in 0..<4 where !playArea(app).exists { app.swipeUp(velocity: .slow) }
    XCTAssertTrue(playArea(app).exists, game)
    if game == "battleships" {
      XCTAssertTrue(app.buttons["Ready"].waitForNonExistence(timeout: 10))
      XCTAssertTrue(
        app.descendants(matching: .any)["target-0-0"].firstMatch.waitForExistence(timeout: 10))
    }
    return app
  }

  /// Taps a game in the list, which only loads the rows near the screen.
  @MainActor
  func choose(_ game: String, in app: XCUIApplication) {
    let row = app.buttons["game-\(game)"]
    XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 60), "\(game) opens")
    for _ in 0..<12 where !row.exists || !row.isHittable { app.swipeUp(velocity: .slow) }
    row.tap()
  }

  /// Everything of these kinds on the screen, except inside the element with that identifier.
  /// Asking each element for its frame takes far longer.
  @MainActor
  func controls(
    _ kinds: Set<XCUIElement.ElementType>, in app: XCUIApplication, except hidden: String? = nil
  ) throws -> [(label: String, frame: CGRect)] {
    func find(_ element: any XCUIElementSnapshot) -> [(label: String, frame: CGRect)] {
      if let hidden, element.identifier == hidden { return [] }
      return (kinds.contains(element.elementType) ? [(element.label, element.frame)] : [])
        + element.children.flatMap(find)
    }
    let found = find(try app.snapshot()).filter { !$0.frame.isEmpty }
    XCTAssertFalse(found.isEmpty, "There are no controls")
    return found
  }

  @MainActor
  func playArea(_ app: XCUIApplication) -> XCUIElement {
    app.descendants(matching: .any)["play-area"].firstMatch
  }

  /// From the first square to the last, without the margin beside the board.
  @MainActor
  func boardWidth(_ app: XCUIApplication, _ game: String) -> CGFloat {
    let (first, last): (String, String) =
      switch game {
      case "battleships": ("target-0-0", "target-9-0")
      case "airHockey", "pingPong": ("table", "table")
      case "tiltMaze": ("maze", "maze")
      case "connectFour": ("column-0", "column-6")
      case "dotsAndBoxes": ("line-30", "line-35")
      default: ("square-0-0", "square-0-7")
      }
    let elements = app.descendants(matching: .any)
    return elements[first].firstMatch.frame.union(elements[last].firstMatch.frame).width
  }
}
