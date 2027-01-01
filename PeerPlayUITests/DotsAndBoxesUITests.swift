import XCTest

final class DotsAndBoxesUITests: XCTestCase {
  /// The scripted player always draws the first line that is free, from the top left.
  @MainActor
  func test_S20_06_drawingLinesAndTakingABox() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback"]
    app.launch()
    app.openGame("dotsAndBoxes")
    let status = app.staticTexts["status"]
    func line(_ index: Int) -> XCUIElement { app.buttons["line-\(index)"] }
    func isDrawn(_ index: Int) -> Bool { line(index).value as? String == "drawn" }
    func waitForMyTurn() {
      expectation(for: NSPredicate(format: "label == 'Your turn'"), evaluatedWith: status)
      waitForExpectations(timeout: 10)
    }
    XCTAssertTrue(line(0).waitForExistence(timeout: 20))
    XCTAssertEqual(
      app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'line-'")).count, 60)

    // Three sides of the box at the bottom right: below, left and right of it.
    let sides = [29, 58, 59]
    for (count, side) in sides.enumerated() {
      waitForMyTurn()
      XCTAssertFalse(isDrawn(side))
      if side == 29 {
        // Just outside a dot at the edge.
        line(side).coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.95)).tap()
      } else {
        line(side).tap()
      }
      expectation(for: NSPredicate { _, _ in isDrawn(side) && isDrawn(count) }, evaluatedWith: nil)
      waitForExpectations(timeout: 10)
    }
    waitForMyTurn()
    // Lines that are there already do nothing.
    line(0).tap()
    XCTAssertEqual(status.label, "Your turn")
    XCTAssertEqual(line(24).value as? String, "free, next to boxes with 0 and 3 sides")
    keepScreenshot("Dots and Boxes")

    line(24).tap()
    let mine = app.descendants(matching: .any).matching(
      NSPredicate(format: "label == 'You, 1'")
    ).firstMatch
    XCTAssertTrue(mine.waitForExistence(timeout: 5))
    // A box gives another turn.
    XCTAssertEqual(status.label, "Your turn")
    keepScreenshot("Dots and Boxes box")
  }

  @MainActor
  func test_S20_06_aWholeGame() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback"]
    app.launch()
    app.openGame("dotsAndBoxes")
    let status = app.staticTexts["status"]
    XCTAssertTrue(app.buttons["line-0"].waitForExistence(timeout: 20))
    let result = app.staticTexts["result"]
    let free = app.buttons.matching(NSPredicate(format: "value BEGINSWITH 'free'"))
    let deadline = Date.now.addingTimeInterval(200)
    while !result.exists, Date.now < deadline {
      guard status.label == "Your turn" else { continue }
      let last = free.element(boundBy: max(0, free.count - 1))
      if last.exists { last.tap() }
    }
    XCTAssertTrue(result.waitForExistence(timeout: 5))
    XCTAssertTrue(["You won", "Robin won"].contains(result.label))
    keepScreenshot("Dots and Boxes result")
  }

  @MainActor
  func test_S33_06_wholeGamesOfThreeAndFour() {
    for (arguments, others) in [
      (["-players", "3"], ["Robin", "Sam"]),
      (["-players", "4", "-playAsGuest", "dotsAndBoxes"], ["Sam", "Alex", "Robin"]),
    ] {
      let app = XCUIApplication()
      app.launchArguments = ["-loopback"] + arguments
      app.launch()
      if arguments.count == 2 { choose("dotsAndBoxes", in: app) }
      XCTAssertTrue(app.buttons["line-83"].waitForExistence(timeout: 20))
      for name in others {
        XCTAssertTrue(
          app.descendants(matching: .any)["\(name), 0"].firstMatch.exists, name)
      }
      let status = app.staticTexts["status"]
      let result = app.staticTexts["result"]
      let free = app.buttons.matching(NSPredicate(format: "value BEGINSWITH 'free'"))
      let deadline = Date.now.addingTimeInterval(200)
      var turns = 0
      while !result.exists, Date.now < deadline {
        guard status.exists, status.label == "Your turn" else { continue }
        let count = free.count
        // From the bottom, while the others draw from the top.
        let last = free.element(boundBy: max(0, count - 1))
        if last.exists { last.tap() }
        turns += 1
        if turns == 12 { keepScreenshot("Dots and Boxes of \(others.count + 1)") }
      }
      XCTAssertTrue(result.waitForExistence(timeout: 5))
      XCTAssertTrue(result.label.hasSuffix(" won"), result.label)
      keepScreenshot("Dots and Boxes result of \(others.count + 1)")
    }
  }
}
