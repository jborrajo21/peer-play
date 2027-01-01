import XCTest

final class DominoesUITests: XCTestCase {
  @MainActor
  func test_S21_10_aWholeRound() {
    let app = XCUIApplication()
    // Each round has a new random deal, so this has to work with any.
    app.launchArguments = ["-loopback"]
    app.launch()
    app.openGame("dominoes")

    let hand = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'hand-'"))
    let table = app.descendants(matching: .any)["table"].firstMatch
    let status = app.staticTexts["status"]
    let action = app.buttons["draw-or-pass"]
    let nextRound = app.buttons["next-round"]
    let playAgain = app.buttons["Play again"]
    XCTAssertTrue(hand.firstMatch.waitForExistence(timeout: 20))
    XCTAssertEqual(hand.count, 7)
    XCTAssertTrue((table.value as? String ?? "").hasPrefix("Empty, 14 in the pile"))

    let deadline = Date.now.addingTimeInterval(230)
    var hasKept = false
    var most = 0
    let place = table.frame
    while !nextRound.exists, Date.now < deadline {
      if playAgain.exists {
        // Rarely, a single round is worth 50 points.
        playAgain.tap()
        XCTAssertTrue(hand.firstMatch.waitForExistence(timeout: 10))
        continue
      }
      if hand.count > max(7, most) {
        // Nothing moves when a second row of dominoes is needed.
        most = hand.count
        XCTAssertEqual(table.frame.minY, place.minY, accuracy: 1, "\(most) dominoes")
        XCTAssertLessThanOrEqual(
          hand.element(boundBy: most - 1).frame.maxY, app.windows.firstMatch.frame.maxY)
        keepScreenshot("Dominoes \(most) in the hand")
      }
      if action.exists {
        if action.isEnabled { action.tap() }
        continue
      }
      guard status.exists, status.label.hasSuffix("Your turn") else { continue }
      let before = table.value as? String ?? ""
      // Like "3 at the left end, 5 at the right end, ..."
      let words = before.split(separator: " ")
      let ends = before.hasPrefix("Empty") ? [] : [String(words[0]), String(words[5])]
      let tiles = hand.allElementsBoundByIndex.map(\.identifier)
      func fits(_ tile: String, _ end: String) -> Bool {
        tile.split(separator: "-").dropFirst().contains(Substring(end))
      }
      guard
        let tile = tiles.first(where: { tile in
          ends.isEmpty || ends.contains { fits(tile, $0) }
        })
      else { continue }
      app.buttons[tile].tap()
      if ends.count == 2, ends[0] != ends[1], ends.allSatisfy({ fits(tile, $0) }) {
        XCTAssertTrue(app.buttons[tile].isSelected)
        keepScreenshot("Dominoes chosen")
        table.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.95)).tap()
      }
      XCTAssertTrue(app.buttons[tile].waitForNonExistence(timeout: 5), "\(tile) on \(before)")
      if !hasKept, words.count > 11, Int(words[10]) ?? 0 > 7 {
        hasKept = true
        keepScreenshot("Dominoes")
      }
    }
    XCTAssertTrue(nextRound.waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["round-result"].exists)
    keepScreenshot("Dominoes result")
    nextRound.tap()
    XCTAssertTrue(hand.firstMatch.waitForExistence(timeout: 10))
    XCTAssertTrue(app.staticTexts["Round 2 · First to 50 points · 14 in the pile"].exists)
  }

  @MainActor
  func test_S30_05_aRoundOfThreeAndOfTwoPairs() {
    for (arguments, names) in [
      (["-players", "3"], ["You", "Robin", "Sam"]),
      (["-players", "4", "-playAsGuest", "dominoes"], ["You and Alex", "Sam and Robin"]),
    ] {
      let app = XCUIApplication()
      app.launchArguments = ["-loopback"] + arguments
      app.launch()
      if arguments.count == 2 { choose("dominoes", in: app) }
      let hand = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'hand-'"))
      let table = app.descendants(matching: .any)["table"].firstMatch
      let action = app.buttons["draw-or-pass"]
      let result = app.staticTexts["round-result"]
      XCTAssertTrue(hand.firstMatch.waitForExistence(timeout: 20))
      XCTAssertEqual(hand.count, 7)
      for name in names {
        let label = NSPredicate(format: "label BEGINSWITH %@", name + ",")
        XCTAssertTrue(app.staticTexts.matching(label).firstMatch.exists, name)
      }
      keepScreenshot("Dominoes start of \(arguments[1])")
      let deadline = Date.now.addingTimeInterval(200)
      var turns = 0
      while !result.exists, Date.now < deadline {
        if action.exists {
          if action.isEnabled { action.tap() }
          continue
        }
        let myTurn = NSPredicate(format: "identifier == 'status' AND label ENDSWITH 'Your turn'")
        guard app.staticTexts.matching(myTurn).firstMatch.exists else { continue }
        let value = table.value as? String ?? ""
        let words = value.split(separator: " ")
        let ends = value.hasPrefix("Empty") ? [] : [words[0], words[5]]
        let fitting = hand.allElementsBoundByIndex.map(\.identifier).first { tile in
          ends.isEmpty || tile.split(separator: "-").dropFirst().contains { ends.contains($0) }
        }
        guard let fitting else { continue }
        app.buttons[fitting].tap()
        let chosen = NSPredicate(format: "identifier == %@ AND selected == true", fitting)
        if app.buttons.matching(chosen).firstMatch.exists {
          table.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.95)).tap()
        }
        _ = app.buttons[fitting].waitForNonExistence(timeout: 5)
        turns += 1
        if turns == 4 { keepScreenshot("Dominoes table of \(arguments[1])") }
      }
      XCTAssertTrue(result.exists)
      keepScreenshot("Dominoes result of \(arguments[1])")
    }
  }
}
