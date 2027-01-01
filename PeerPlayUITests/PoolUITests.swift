import XCTest

final class PoolUITests: XCTestCase {
  @MainActor
  func test_S23_03_spin() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback", "-seed", "5"]
    app.launch()
    app.openGame("pool")
    let table = app.descendants(matching: .any)["table"].firstMatch
    let power = app.descendants(matching: .any)["power"].firstMatch
    let spin = app.buttons["spin"]
    let picker = app.descendants(matching: .any)["spin-picker"].firstMatch
    XCTAssertTrue(spin.waitForExistence(timeout: 20))
    expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: spin)
    waitForExpectations(timeout: 10)
    XCTAssertEqual(spin.value as? String, "hits the middle")

    spin.tap()
    XCTAssertTrue(picker.waitForExistence(timeout: 5))
    func point(_ x: Double, _ y: Double) -> XCUICoordinate {
      picker.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }
    point(0.5, 0.5).press(forDuration: 0.1, thenDragTo: point(0.6, 0.59))
    XCTAssertEqual(picker.value as? String, "below and right of the middle")
    keepScreenshot("Pool spin")
    // The aim stays as it was, as the table is covered.
    XCTAssertTrue((table.value as? String ?? "").hasPrefix("aiming at"))
    point(0.5, 0.95).tap()
    XCTAssertTrue(picker.waitForNonExistence(timeout: 5))
    XCTAssertEqual(spin.value as? String, "hits below and right of the middle")
    keepScreenshot("Pool spin chosen")

    power.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).press(
      forDuration: 0.05,
      thenDragTo: power.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)))
    expectation(for: NSPredicate(format: "value == 'hits the middle'"), evaluatedWith: spin)
    waitForExpectations(timeout: 10)
  }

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

  @MainActor
  func test_S34_04_twoAgainstTwo() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback", "-seed", "5", "-players", "4"]
    app.launch()
    choose("pool", in: app)
    let table = app.descendants(matching: .any)["table"].firstMatch
    let power = app.descendants(matching: .any)["power"].firstMatch
    let status = app.staticTexts["status"]
    func value() -> String { table.value as? String ?? "" }
    XCTAssertTrue(table.waitForExistence(timeout: 20))
    for name in ["You and Sam", "Robin and Alex"] {
      XCTAssertTrue(app.descendants(matching: .any)[name].firstMatch.exists, name)
    }
    expectation(for: NSPredicate { _, _ in value().hasPrefix("aiming at") }, evaluatedWith: nil)
    waitForExpectations(timeout: 10)
    power.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).press(
      forDuration: 0.05,
      thenDragTo: power.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
    // All the others shoot before it is this player's turn again.
    var turns: [String] = []
    let deadline = Date.now.addingTimeInterval(200)
    while Date.now < deadline, !app.staticTexts["result"].exists {
      let label = status.exists ? status.label : ""
      if let name = ["Robin", "Sam", "Alex"].first(where: { label.hasSuffix("\($0)’s turn") }),
        turns.last != name
      {
        turns.append(name)
      }
      if turns.count >= 3, value().hasPrefix("aiming at") { break }
      if turns.isEmpty, value().hasPrefix("aiming at") {
        // The break pocketed a ball, so this player goes on.
        power.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).press(
          forDuration: 0.05,
          thenDragTo: power.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
      }
    }
    XCTAssertEqual(Array(turns.prefix(3)), ["Robin", "Sam", "Alex"])
    keepScreenshot("Pool two against two")
    app.terminate()

    // Not for three. Connect Four is for two only, and Dots and Boxes for three too.
    app.launchArguments = ["-loopback", "-players", "3"]
    app.launch()
    XCTAssertTrue(app.buttons["game-dotsAndBoxes"].waitForExistence(timeout: 20))
    XCTAssertFalse(app.buttons["game-pool"].exists)
  }
}
