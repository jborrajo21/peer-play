import XCTest

/// The scripted player always answers with the same moves: see Loopback.
final class ChessReviewUITests: XCTestCase {
  @MainActor
  private func start(_ arguments: [String] = []) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback"] + arguments
    app.launch()
    let game = app.buttons["game-chess"]
    XCTAssertTrue(game.waitForExistence(timeout: 20))
    game.tap()
    let time = app.buttons["No clock"]
    XCTAssertTrue(time.waitForExistence(timeout: 10))
    time.tap()
    XCTAssertTrue(app.staticTexts["status"].waitForExistence(timeout: 10))
    return app
  }

  @MainActor
  private func square(_ name: String, _ app: XCUIApplication) -> XCUIElement {
    let bytes = Array(name.utf8)
    return app.descendants(matching: .any)["square-\(bytes[1] - 49)-\(bytes[0] - 97)"].firstMatch
  }

  @MainActor
  private func wait(for text: String, in element: XCUIElement, timeout: TimeInterval = 15) {
    expectation(for: NSPredicate(format: "label CONTAINS %@", text), evaluatedWith: element)
    waitForExpectations(timeout: timeout)
  }

  /// Plays moves such as "d2d4", each once it is the player's turn.
  @MainActor
  private func play(_ moves: [String], _ app: XCUIApplication) {
    for move in moves {
      wait(for: "Your turn", in: app.staticTexts["status"])
      square(String(move.prefix(2)), app).tap()
      square(String(move.suffix(2)), app).tap()
    }
  }

  @MainActor
  private func resign(_ app: XCUIApplication) {
    app.buttons["Resign"].tap()
    app.sheets.buttons["Resign"].firstMatch.tap()
    XCTAssertTrue(app.staticTexts["result"].waitForExistence(timeout: 10))
  }

  @MainActor
  func test_S14_01_theArrowsShowEarlierPositions() {
    let app = start(["-thinkingTime", "7"])
    let status = app.staticTexts["status"]
    let (back, forward) = (app.buttons["step-back"], app.buttons["step-forward"])
    let corner = square("a1", app).frame
    func value(_ name: String) -> String? { square(name, app).value as? String }

    play(["d2d4", "c2c4"], app)
    // d4 a5 c4: the opponent is thinking.
    XCTAssertFalse(forward.isEnabled)
    back.tap()
    XCTAssertTrue(status.label.hasPrefix("After 1… a5"))
    XCTAssertEqual(value("c4"), "empty")
    XCTAssertEqual(value("a5"), "black pawn")
    back.tap()
    XCTAssertEqual(value("a5"), "empty")
    XCTAssertEqual(value("d4"), "white pawn")
    back.tap()
    XCTAssertTrue(status.label.hasPrefix("Start of the game"))
    XCTAssertEqual(value("d4"), "empty")
    XCTAssertFalse(back.isEnabled)
    XCTAssertEqual(square("a1", app).frame, corner)
    keepScreenshot("Looking back")
    // A new move is shown at once.
    wait(for: "Your turn", in: status)
    XCTAssertEqual(value("d6"), "black pawn")
    XCTAssertFalse(forward.isEnabled)

    // In an earlier position a tap only returns to the game.
    back.tap()
    back.tap()
    XCTAssertEqual(value("c4"), "empty")
    square("c2", app).tap()
    XCTAssertTrue(status.label.contains("Your turn"))
    XCTAssertEqual(value("c4"), "white pawn")
    XCTAssertEqual(value("c3"), "empty")
    back.tap()
    XCTAssertTrue(forward.isEnabled)
    forward.tap()
    XCTAssertTrue(status.label.contains("Your turn"))

    resign(app)
    // On a small screen, the result covers the arrows until the page is scrolled.
    // It slides in first.
    sleep(1)
    if back.frame.maxY > app.staticTexts["result"].frame.minY { app.swipeUp() }
    keepScreenshot("Looking back after the game")
    let (page, arrow) = (square("a1", app).frame, back.frame)
    back.tap()
    XCTAssertTrue(status.label.hasPrefix("After 2. c4"))
    XCTAssertEqual(value("d6"), "empty")
    XCTAssertEqual(square("a1", app).frame, page)
    XCTAssertEqual(back.frame, arrow)
    back.press(forDuration: 2)
    XCTAssertTrue(status.label.hasPrefix("Start of the game"))
    // The first tap after holding counts too, also a very short one.
    forward.tap()
    forward.tap()
    XCTAssertTrue(status.label.hasPrefix("After 1… a5"))
    back.press(forDuration: 0.01)
    XCTAssertTrue(status.label.hasPrefix("After 1. d4"))
  }

  @MainActor
  func test_S14_07_theTallyShowsWhatWasTaken() {
    let app = start()
    let bars = app.descendants(matching: .any)
    let (mine, theirs) = (bars["my-bar"].firstMatch, bars["opponent-bar"].firstMatch)
    XCTAssertFalse(mine.label.contains("taken"))
    play(["d2d4", "c2c4", "f2f4", "b2b4", "d4c5", "c5d6", "d6e7", "g1f3"], app)
    wait(for: "has taken 3 pawns, ahead by 3", in: mine)
    XCTAssertFalse(theirs.label.contains("ahead"))
    keepScreenshot("Tally")
    // Going back also takes back the tally.
    app.buttons["step-back"].press(forDuration: 5)
    XCTAssertFalse(mine.label.contains("taken"))
  }

  @MainActor
  func test_S14_08_theReviewStaysWhenTheOtherPlayerLeaves() {
    let app = start(["-leaveAfter", "10"])
    play(["d2d4"], app)
    wait(for: "Your turn", in: app.staticTexts["status"])
    resign(app)
    app.buttons["Game review"].tap()
    let verdict = app.descendants(matching: .any)["verdict"].firstMatch
    XCTAssertTrue(verdict.waitForExistence(timeout: 30))
    let alert = app.alerts["The session ended"]
    XCTAssertTrue(alert.waitForExistence(timeout: 20))
    alert.buttons["OK"].tap()
    XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
    app.buttons["step-forward"].firstMatch.tap()
    XCTAssertTrue(verdict.label.contains("1. d4"))
    app.buttons["Close"].tap()
    XCTAssertTrue(
      app.descendants(matching: .any)["game-chess"].firstMatch.waitForExistence(timeout: 5))
  }

  @MainActor
  func test_S14_08_aFinishedGameIsReviewed() {
    let app = start(["-rematchAfter", "20"])
    // Leaves the queen where a pawn can take it.
    play(["d2d4", "c2c4", "d1a4", "a4a5"], app)
    wait(for: "Your turn", in: app.staticTexts["status"])
    resign(app)
    app.buttons["Game review"].tap()

    let verdict = app.descendants(matching: .any)["verdict"].firstMatch
    XCTAssertTrue(verdict.waitForExistence(timeout: 30))
    XCTAssertTrue(verdict.label.contains("Start of the game"))
    let bars = app.descendants(matching: .any)
    XCTAssertTrue(bars["my-accuracy"].firstMatch.label.contains("Accuracy"))
    XCTAssertTrue(bars["opponent-accuracy"].firstMatch.label.contains("Accuracy"))
    let forward = app.buttons["step-forward"].firstMatch
    forward.tap()
    XCTAssertTrue(verdict.label.contains("1. d4 is a book move"))
    XCTAssertEqual(square("d4", app).value as? String, "white pawn")
    app.buttons["step-end"].tap()
    XCTAssertFalse(forward.isEnabled)
    keepScreenshot("Review end")
    app.buttons["step-start"].tap()
    for _ in 0..<5 { forward.tap() }
    XCTAssertTrue(verdict.label.contains("3. Qa4+"))
    keepScreenshot("Review")
    XCUIDevice.shared.appearance = .dark
    sleep(1)
    app.swipeUp()
    keepScreenshot("Review in the dark")
    XCUIDevice.shared.appearance = .light
    app.swipeDown()
    app.descendants(matching: .any)["score-graph"].firstMatch
      .coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).tap()
    XCTAssertTrue(verdict.label.contains("Start of the game"))

    // Robin starts another game. The review stays until the player goes to it.
    let go = app.buttons["go-to-game"]
    XCTAssertTrue(go.waitForExistence(timeout: 30))
    XCTAssertTrue(verdict.exists)
    keepScreenshot("Review with a new game")
    go.tap()
    XCTAssertTrue(app.buttons["No clock"].waitForExistence(timeout: 10))
    XCTAssertFalse(verdict.exists)
  }
}
