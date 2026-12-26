import XCTest

final class CheckersUITests: XCTestCase {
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
