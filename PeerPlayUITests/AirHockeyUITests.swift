import XCTest

final class AirHockeyUITests: XCTestCase {
  @MainActor
  func test_thePuckCrossesToTheOtherPhoneAndBack() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback"]
    app.launch()
    let game = app.buttons["game-airHockey"]
    XCTAssertTrue(game.waitForExistence(timeout: 20))
    game.tap()
    let table = app.descendants(matching: .any)["table"].firstMatch
    XCTAssertTrue(table.waitForExistence(timeout: 10))
    XCTAssertTrue(app.staticTexts["You 0 – 0 Robin"].exists)
    keepScreenshot("Air hockey")

    // The puck starts at the top. Hit it over the edge; Robin sends it back.
    let below = table.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    let top = table.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02))
    below.press(forDuration: 0.3, thenDragTo: top)
    let crossings = app.staticTexts["crossings"]
    let isBack = NSPredicate { _, _ in
      MainActor.assumeIsolated {
        (Int(crossings.label.filter(\.isNumber)) ?? 0) >= 2
      }
    }
    wait(for: [expectation(for: isBack, evaluatedWith: nil)], timeout: 30)
  }
}
