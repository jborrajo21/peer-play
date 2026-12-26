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

  @MainActor
  func test_S12_13_oneMoveCanBePlannedDuringTheOpponentsTurn() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback", "-thinkingTime", "8"]
    app.launch()
    let game = app.buttons["game-chess"]
    XCTAssertTrue(game.waitForExistence(timeout: 20))
    game.tap()
    let time = app.buttons["No clock"]
    XCTAssertTrue(time.waitForExistence(timeout: 10))
    time.tap()
    let status = app.staticTexts["status"]
    XCTAssertTrue(status.waitForExistence(timeout: 10))

    func square(_ name: String) -> XCUIElement {
      let bytes = Array(name.utf8)
      return app.descendants(matching: .any)["square-\(bytes[1] - 49)-\(bytes[0] - 97)"].firstMatch
    }
    func tap(_ from: String, _ to: String) {
      square(from).tap()
      square(to).tap()
    }
    func wait(for text: String) {
      expectation(for: NSPredicate(format: "label CONTAINS %@", text), evaluatedWith: status)
      waitForExpectations(timeout: 15)
    }

    wait(for: "Your turn")
    tap("d2", "d4")
    wait(for: "Robin’s turn")
    // Nothing is on e5 to take, so this one is dropped.
    tap("d4", "e5")
    wait(for: "Your next move: d4 to e5")
    XCTAssertEqual(square("e5").value as? String, "empty, planned move")
    keepScreenshot("Premove")
    wait(for: "Your turn")
    XCTAssertEqual(square("d4").value as? String, "white pawn")

    tap("c2", "c4")
    wait(for: "Robin’s turn")
    tap("f2", "f4")
    wait(for: "Your next move: f2 to f4")
    // A tap elsewhere cancels it.
    square("h5").tap()
    XCTAssertFalse(status.label.contains("Your next move"))
    wait(for: "Your turn")
    XCTAssertEqual(square("f2").value as? String, "white pawn")

    tap("f2", "f4")
    wait(for: "Robin’s turn")
    // A second plan replaces the first, and is played at once.
    tap("g2", "g4")
    tap("b2", "b4")
    wait(for: "Your next move: b2 to b4")
    let played = NSPredicate(format: "value == 'white pawn'")
    expectation(for: played, evaluatedWith: square("b4"))
    waitForExpectations(timeout: 15)
    XCTAssertEqual(square("g2").value as? String, "white pawn")
    XCTAssertTrue(status.label.hasPrefix("Robin’s turn"))
  }
}
