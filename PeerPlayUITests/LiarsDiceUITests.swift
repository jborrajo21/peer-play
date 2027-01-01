import XCTest

final class LiarsDiceUITests: XCTestCase {
  @MainActor
  func test_S6_06_diceAreHiddenUntilHeldAndAMatchReachesElimination() {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback", "-seed", "42"]
    app.launch()
    let game = app.buttons["game-liarsDice"]
    XCTAssertTrue(game.waitForExistence(timeout: 20))
    game.tap()
    let roll = app.buttons["roll"]
    XCTAssertTrue(roll.waitForExistence(timeout: 10))
    roll.tap()

    // Seed 42 gives the host 1, 1, 2, 2, 5.
    let dice = app.descendants(matching: .any)["my-dice"].firstMatch
    XCTAssertTrue(dice.waitForExistence(timeout: 10))
    XCTAssertEqual(dice.value as? String, "covered")
    // Let the roll button finish fading first.
    _ = roll.waitForNonExistence(timeout: 5)
    var covered = dice.screenshot().pngRepresentation
    for _ in 0..<20 {
      let next = dice.screenshot().pngRepresentation
      if next == covered { break }
      covered = next
    }
    var valueWhileHeld: String?
    var pictureWhileHeld: Data?
    var screenshot: XCUIScreenshot?
    let timer = Timer(timeInterval: 1.5, repeats: false) { _ in
      MainActor.assumeIsolated {
        valueWhileHeld = dice.value as? String
        pictureWhileHeld = dice.screenshot().pngRepresentation
        screenshot = XCUIScreen.main.screenshot()
      }
    }
    RunLoop.main.add(timer, forMode: .common)
    dice.press(forDuration: 4)
    if let screenshot { keep(screenshot, named: "Holding dice") }
    XCTAssertEqual(valueWhileHeld, "1, 1, 2, 2, 5")
    XCTAssertEqual(dice.value as? String, "covered")
    // The picture changes too, and changes back.
    XCTAssertNotNil(pictureWhileHeld)
    let settled = covered
    XCTAssertNotEqual(pictureWhileHeld, settled)
    let isCoveredAgain = NSPredicate { _, _ in
      MainActor.assumeIsolated { dice.screenshot().pngRepresentation == settled }
    }
    wait(for: [expectation(for: isCoveredAgain, evaluatedWith: nil)], timeout: 10)

    let result = app.staticTexts["result"]
    let call = app.buttons["Call liar"]
    let bid = app.buttons["place-bid"]
    var hasCaptured = false
    let deadline = Date.now.addingTimeInterval(180)
    while !result.exists, Date.now < deadline {
      if roll.exists {
        if !hasCaptured { keepScreenshot("Reveal") }
        hasCaptured = true
        roll.tap()
      } else if call.exists {
        call.tap()
      } else if bid.exists {
        bid.tap()
      }
      _ = result.waitForExistence(timeout: 0.5)
    }
    XCTAssertTrue(result.exists)
    XCTAssertFalse(roll.exists)
  }

  @MainActor
  func test_thePageScrollsFromTheDice() {
    let app = XCUIApplication()
    app.launchArguments = [
      "-loopback", "-seed", "42", "-UIPreferredContentSizeCategoryName",
      "UICTContentSizeCategoryAccessibilityXXXL",
    ]
    app.launch()
    let game = app.buttons["game-liarsDice"]
    XCTAssertTrue(game.waitForExistence(timeout: 20))
    for _ in 0..<5 where !game.isHittable { app.swipeUp() }
    game.tap()
    let roll = app.buttons["roll"]
    XCTAssertTrue(roll.waitForExistence(timeout: 10))
    roll.tap()
    let dice = app.descendants(matching: .any)["my-dice"].firstMatch
    XCTAssertTrue(dice.waitForExistence(timeout: 10))
    let before = dice.frame.minY
    let start = dice.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
    start.press(
      forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -200)))
    XCTAssertLessThan(dice.frame.minY, before - 50)
  }

  @MainActor
  func test_S26_09_wholeMatchesOfThreeAndFour() {
    for (arguments, others) in [
      (["-players", "3"], ["Robin", "Sam"]),
      (["-players", "4", "-playAsGuest", "liarsDice"], ["Sam", "Alex", "Robin"]),
    ] {
      let app = XCUIApplication()
      app.launchArguments = ["-loopback", "-seed", "42"] + arguments
      app.launch()
      if arguments.count == 2 {
        XCTAssertTrue(
          app.navigationBars["Playing with Robin and Sam"].waitForExistence(timeout: 20))
        // Only games for three are there, and none is greyed out.
        XCTAssertFalse(app.buttons["game-chess"].exists)
        XCTAssertTrue(app.buttons["game-liarsDice"].isEnabled)
        keepScreenshot("Lobby of three")
        choose("liarsDice", in: app)
      }
      let roll = app.buttons["roll"]
      XCTAssertTrue(roll.waitForExistence(timeout: 20))
      roll.tap()
      for name in others {
        XCTAssertTrue(
          app.descendants(matching: .any)["\(name) has 5 covered dice"].firstMatch
            .waitForExistence(timeout: 5), name)
      }
      keepScreenshot("Table of \(others.count + 1)")
      let result = app.staticTexts["result"]
      let call = app.buttons["Call liar"]
      let bid = app.buttons["place-bid"]
      var hasReveal = false
      let deadline = Date.now.addingTimeInterval(200)
      while !result.exists, Date.now < deadline {
        if roll.exists {
          if !hasReveal { keepScreenshot("Reveal of \(others.count + 1)") }
          hasReveal = true
          roll.tap()
        } else if call.exists {
          call.tap()
        } else if bid.exists {
          bid.tap()
        }
        _ = result.waitForExistence(timeout: 0.3)
      }
      XCTAssertTrue(result.exists)
      keepScreenshot("Result of \(others.count + 1)")
      XCTAssertFalse(app.staticTexts["tally"].exists)
    }
  }
}
