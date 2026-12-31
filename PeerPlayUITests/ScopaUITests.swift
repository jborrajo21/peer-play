import XCTest

final class ScopaUITests: XCTestCase {
  @MainActor
  func test_S18_08_S18_11_aWholeRound() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback", "-seed", "5"]
    app.launch()
    let game = app.buttons["game-scopa"]
    XCTAssertTrue(app.buttons["game-battleships"].waitForExistence(timeout: 20))
    for _ in 0..<5 where !(game.exists && game.isHittable) { app.swipeUp(velocity: .slow) }
    game.tap()

    let hand = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'hand-'"))
    let table = app.descendants(matching: .any).matching(
      NSPredicate(format: "identifier BEGINSWITH 'table-'"))
    let nextRound = app.buttons["next-round"]
    XCTAssertTrue(hand.firstMatch.waitForExistence(timeout: 20))
    XCTAssertEqual(hand.count, 3)
    XCTAssertEqual(table.count, 4)
    keepScreenshot("Scopa")

    let status = app.staticTexts["status"]
    let deadline = Date.now.addingTimeInterval(150)
    var hasSelected = false
    while !nextRound.exists, Date.now < deadline {
      let card = hand.firstMatch
      guard status.label == "Your turn", card.exists, card.isEnabled else { continue }
      let name = card.identifier
      let onTable = table.allElementsBoundByIndex.map(\.identifier)
      let taking = take(value(name), from: onTable)
      card.tap()
      if !hasSelected {
        XCTAssertTrue(card.isSelected)
        hasSelected = true
        keepScreenshot("Scopa selected")
      }
      if taking.isEmpty {
        // Any place on the table will do.
        app.descendants(matching: .any)["play-area"].firstMatch
          .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
      }
      for other in taking { app.buttons[other].tap() }
      XCTAssertTrue(app.buttons[name].waitForNonExistence(timeout: 5), "\(name) \(taking)")
    }
    XCTAssertTrue(nextRound.waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["round-points"].label.hasPrefix("Points: you "))
    // "Primiera: you 70, Robin 0", with four cards for each number above 0.
    let numbers = app.staticTexts["round-primiera"].label.split(whereSeparator: { !$0.isNumber })
      .compactMap { Int($0) }
    XCTAssertEqual(numbers.count, 2)
    for (id, number) in zip(["my-primiera", "opponent-primiera"], numbers) {
      let primiera = app.descendants(matching: .any)[id].firstMatch
      // The cards are large enough to be recognised.
      XCTAssertGreaterThan(primiera.frame.height, 60)
      let cards = primiera.value as? String ?? ""
      let count = cards.components(separatedBy: " of ").count - 1
      XCTAssertEqual(count == 4, number > 0, "\(id): \(cards), \(number)")
    }
    keepScreenshot("Scopa result")

    nextRound.tap()
    XCTAssertTrue(hand.firstMatch.waitForExistence(timeout: 10))
    XCTAssertTrue(app.staticTexts["Round 2 · First to 11 points"].exists)
  }

  private func value(_ identifier: String) -> Int { Int(identifier.split(separator: "-")[1])! }

  /// One card of the same value, or else the first sum.
  private func take(_ value: Int, from cards: [String]) -> [String] {
    if let same = cards.first(where: { self.value($0) == value }) { return [same] }
    func sum(_ missing: Int, _ rest: ArraySlice<String>) -> [String]? {
      if missing == 0 { return [] }
      for index in rest.indices where self.value(rest[index]) <= missing {
        let others = sum(missing - self.value(rest[index]), rest[(index + 1)...])
        if let others { return [rest[index]] + others }
      }
      return nil
    }
    return sum(value, cards[...]) ?? []
  }
}
