import XCTest

final class WavelengthUITests: XCTestCase {
  @MainActor
  func test_S24_06_bothRolesToTheEnd() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback", "-seed", "5"]
    app.launch()
    app.openGame("wavelength")
    let dial = app.descendants(matching: .any)["dial"].firstMatch
    let status = app.staticTexts["status"]
    let next = app.buttons["next"]
    let lock = app.buttons["lock"]
    let choice = app.buttons["choice-1"]
    func value() -> String { dial.value as? String ?? "" }

    /// Buttons that have just appeared do not react yet.
    func tap(_ button: XCUIElement) {
      Thread.sleep(forTimeInterval: 0.6)
      button.tap()
    }

    XCTAssertTrue(choice.waitForExistence(timeout: 20))
    let height = dial.frame.minY
    for round in 1...8 {
      if !round.isMultiple(of: 2) {
        // This player knows the target.
        XCTAssertTrue(choice.waitForExistence(timeout: 20))
        XCTAssertEqual(value(), "empty")
        if round == 1 { keepScreenshot("Wavelength choice") }
        let scale = choice.label
        tap(choice)
        expectation(
          for: NSPredicate(format: "value BEGINSWITH 'target at'"), evaluatedWith: dial)
        waitForExpectations(timeout: 5)
        XCTAssertEqual(app.descendants(matching: .any)["scale"].firstMatch.label, scale)
        XCTAssertFalse(lock.exists)
        if round == 1 { keepScreenshot("Wavelength guide") }
      } else {
        // This player guesses, and must not see the target.
        XCTAssertTrue(lock.waitForExistence(timeout: 20))
        XCTAssertEqual(value(), "needle at 50, of 100")
        XCTAssertFalse(choice.exists)
        let middle = dial.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        middle.press(
          forDuration: 0.05,
          thenDragTo: dial.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
        let place = Int(value().split(separator: " ")[2].dropLast()) ?? 0
        XCTAssertTrue((65...90).contains(place), value())
        if round == 2 { keepScreenshot("Wavelength guess") }
        tap(lock)
        expectation(
          for: NSPredicate(format: "value BEGINSWITH 'needle at \(place), target at'"),
          evaluatedWith: dial)
        waitForExpectations(timeout: 5)
      }
      guard round < 8 else { break }
      XCTAssertEqual(dial.frame.minY, height, accuracy: 1, "The dial moved")
      XCTAssertTrue(next.waitForExistence(timeout: 10))
      XCTAssertTrue(status.label.hasSuffix("points"), status.label)
      if round <= 2 { keepScreenshot("Wavelength result \(round)") }
      tap(next)
    }
    let result = app.staticTexts["result"]
    XCTAssertTrue(result.waitForExistence(timeout: 10))
    XCTAssertTrue(
      ["You did it together", "You lost this one together"].contains(result.label), result.label)
    XCTAssertFalse(next.exists)
    XCTAssertFalse(app.staticTexts["tally"].exists)
    keepScreenshot("Wavelength end")
  }
}
