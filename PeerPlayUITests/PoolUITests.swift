import XCTest

final class PoolUITests: XCTestCase {
  @MainActor
  func test_S22_09_aimingShootingAndTheOtherPlayersShot() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback", "-seed", "5"]
    app.launch()
    app.openGame("pool")

    let table = app.descendants(matching: .any)["table"].firstMatch
    let power = app.descendants(matching: .any)["power"].firstMatch
    let status = app.staticTexts["status"]
    func value() -> String { table.value as? String ?? "" }
    func shots() -> Int { Int(value().split(separator: " ").dropLast().last ?? "") ?? -1 }
    func waitForMyTurn() {
      let isMyTurn = NSPredicate { _, _ in value().hasPrefix("aiming at") }
      expectation(for: isMyTurn, evaluatedWith: nil)
      waitForExpectations(timeout: 60)
    }
    /// Places are parts of the table, from the top left.
    func point(_ x: Double, _ y: Double) -> XCUICoordinate {
      table.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }
    func pull(to y: Double) {
      power.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).press(
        forDuration: 0.05,
        thenDragTo: power.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: y)))
    }

    XCTAssertTrue(table.waitForExistence(timeout: 20))
    waitForMyTurn()
    XCTAssertEqual(status.label, "Your turn")
    // A tap aims at that place: at the cushion on the left, and then at the rack.
    point(0.1, 0.73).tap()
    XCTAssertEqual(value(), "aiming at no ball, 16 balls, 0 shots")
    point(0.5, 0.35).tap()
    XCTAssertFalse(value().hasPrefix("aiming at no ball"), value())
    keepScreenshot("Pool")

    // Before the break, the cue ball can be moved behind the line, but not across it.
    point(0.5, 0.735).press(forDuration: 0.1, thenDragTo: point(0.3, 0.85))
    point(0.3, 0.5).tap()
    XCTAssertTrue(value().hasPrefix("aiming at no ball"), value())
    point(0.5, 0.28).tap()
    XCTAssertFalse(value().hasPrefix("aiming at no ball"), value())
    keepScreenshot("Pool placed")

    // Going back up cancels a shot.
    pull(to: 0.05)
    XCTAssertEqual(shots(), 0)
    pull(to: 0.95)
    expectation(for: NSPredicate { _, _ in shots() == 1 }, evaluatedWith: nil)
    waitForExpectations(timeout: 5)
    keepScreenshot("Pool rolling")
    // Sooner or later, it is this player's turn again after a shot by the other one.
    let deadline = Date.now.addingTimeInterval(120)
    while Date.now < deadline, app.staticTexts["result"].exists == false {
      waitForMyTurn()
      let before = shots()
      if before >= 3 { break }
      point(0.5, 0.1).tap()
      pull(to: 0.6)
      expectation(for: NSPredicate { _, _ in shots() > before }, evaluatedWith: nil)
      waitForExpectations(timeout: 10)
    }
    XCTAssertGreaterThanOrEqual(shots(), 3)
    keepScreenshot("Pool later")
  }
}
