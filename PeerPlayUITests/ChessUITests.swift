import XCTest

final class ChessUITests: XCTestCase {
  @MainActor
  func test_theGuestSeesTheirOwnColourAtTheBottom() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback", "-playAsGuest", "chess"]
    app.launch()
    // In this mode the guest goes first, and so plays white.
    let king = app.descendants(matching: .any)["square-0-4"].firstMatch
    XCTAssertTrue(king.waitForExistence(timeout: 20))
    XCTAssertEqual(king.value as? String, "white king")
    let other = app.descendants(matching: .any)["square-7-4"].firstMatch
    XCTAssertGreaterThan(king.frame.midY, other.frame.midY)
  }

  /// The scripted guest answers with fixed moves, so that a white pawn promotes with mate.
  @MainActor
  func test_S5_11_winWithAPromotion() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback"]
    app.launch()
    let game = app.buttons["game-chess"]
    XCTAssertTrue(game.waitForExistence(timeout: 20))
    game.tap()
    let time = app.buttons["5 minutes"]
    XCTAssertTrue(time.waitForExistence(timeout: 10))
    time.tap()

    let status = app.staticTexts["status"]
    XCTAssertTrue(status.waitForExistence(timeout: 10))
    func tap(_ name: String) {
      let bytes = Array(name.utf8)
      app.descendants(matching: .any)["square-\(bytes[1] - 49)-\(bytes[0] - 97)"].firstMatch.tap()
    }
    let moves = ["d2d4", "c2c4", "f2f4", "b2b4", "d4c5", "c5d6", "d6e7", "e7d8"]
    for (index, move) in moves.enumerated() {
      let isMyTurn = NSPredicate(format: "label ENDSWITH 'Your turn'")
      expectation(for: isMyTurn, evaluatedWith: status)
      waitForExpectations(timeout: 15)
      if index == 2 { keepScreenshot("Chess") }
      tap(String(move.prefix(2)))
      tap(String(move.suffix(2)))
    }
    let queen = app.buttons["Queen"]
    XCTAssertTrue(queen.waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Knight"].exists)
    keepScreenshot("Promotion")
    queen.tap()

    let result = app.staticTexts["result"]
    XCTAssertTrue(result.waitForExistence(timeout: 10))
    XCTAssertEqual(result.label, "You won")
    XCTAssertEqual(status.label, "Checkmate")
    keepScreenshot("Checkmate")
  }
}
