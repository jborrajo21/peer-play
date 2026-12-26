import XCTest

final class CheckersUITests: XCTestCase {
  /// The corners are where they should be on screen, with the player's own pieces nearest.
  @MainActor
  func test_S4_05_eachPlayerSeesTheirPiecesAtTheBottom() {
    for (arguments, mine, bottomLeft, topLeft) in [
      (["-loopback"], "2-2", "0-0", "7-0"),
      (["-loopback", "-playAsGuest", "checkers"], "5-5", "7-7", "0-7"),
    ] {
      let app = XCUIApplication()
      app.launchArguments = arguments
      app.launch()
      if arguments.count == 1 {
        let game = app.buttons["game-checkers"]
        XCTAssertTrue(game.waitForExistence(timeout: 20))
        game.tap()
      }
      func square(_ name: String) -> XCUIElement {
        app.descendants(matching: .any)["square-\(name)"].firstMatch
      }
      XCTAssertTrue(square("0-0").waitForExistence(timeout: 20))
      let frames = (0..<8).flatMap { row in (0..<8).map { square("\(row)-\($0)").frame } }
      XCTAssertEqual(square(bottomLeft).frame.minX, frames.map(\.minX).min()!, accuracy: 1)
      XCTAssertEqual(square(bottomLeft).frame.maxY, frames.map(\.maxY).max()!, accuracy: 1)
      XCTAssertEqual(square(topLeft).frame.minX, frames.map(\.minX).min()!, accuracy: 1)
      XCTAssertEqual(square(topLeft).frame.minY, frames.map(\.minY).min()!, accuracy: 1)
      XCTAssertEqual(square(mine).value as? String, "your man")
      XCTAssertGreaterThan(square(mine).frame.midY, square("3-1").frame.midY)
      XCTAssertGreaterThan(square(mine).frame.midY, square("4-0").frame.midY)
    }
  }

  @MainActor
  func test_S4_06_selectingShowsLegalSquaresAndTappingMoves() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback"]
    app.launch()
    let game = app.buttons["game-checkers"]
    XCTAssertTrue(game.waitForExistence(timeout: 20))
    game.tap()

    func square(_ row: Int, _ column: Int) -> XCUIElement {
      app.descendants(matching: .any)["square-\(row)-\(column)"].firstMatch
    }
    func targets() -> [String] {
      app.descendants(matching: .any)
        .matching(NSPredicate(format: "value CONTAINS 'can move here'"))
        .allElementsBoundByIndex.map(\.identifier).sorted()
    }
    XCTAssertTrue(square(2, 2).waitForExistence(timeout: 10))
    XCTAssertEqual(square(2, 2).value as? String, "your man")
    XCTAssertEqual(targets(), [])
    square(1, 1).tap()  // blocked, so nothing happens
    XCTAssertEqual(targets(), [])
    square(2, 2).tap()
    XCTAssertEqual(targets(), ["square-3-1", "square-3-3"])
    keepScreenshot("Checkers")

    square(3, 3).tap()
    XCTAssertEqual(square(3, 3).value as? String, "your man")
    XCTAssertEqual(square(2, 2).value as? String, "empty")
    let status = app.staticTexts["status"]
    let isMyTurn = NSPredicate(format: "label BEGINSWITH 'Your turn'")
    expectation(for: isMyTurn, evaluatedWith: status)
    waitForExpectations(timeout: 10)
  }
}
