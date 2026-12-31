import XCTest

final class DominoesUITests: XCTestCase {
  @MainActor
  func test_S21_10_aWholeRound() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback", "-seed", "5"]
    app.launch()
    app.openGame("dominoes")

    let hand = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'hand-'"))
    let table = app.descendants(matching: .any)["table"].firstMatch
    let status = app.staticTexts["status"]
    let action = app.buttons["draw-or-pass"]
    let nextRound = app.buttons["next-round"]
    XCTAssertTrue(hand.firstMatch.waitForExistence(timeout: 20))
    XCTAssertEqual(hand.count, 7)
    XCTAssertTrue((table.value as? String ?? "").hasPrefix("Empty, 14 in the pile"))

    let deadline = Date.now.addingTimeInterval(150)
    var hasKept = false
    while !nextRound.exists, Date.now < deadline {
      if action.exists {
        if action.isEnabled { action.tap() }
        continue
      }
      guard status.exists, status.label == "Your turn" else { continue }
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
    XCTAssertTrue(app.staticTexts["Round 2 · First to 50 points"].exists)
  }
}
