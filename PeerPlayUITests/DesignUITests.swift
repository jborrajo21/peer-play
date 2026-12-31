import XCTest

/// Also run on the smallest and the largest iPhone by scripts/validate.sh.
final class DesignUITests: XCTestCase {
  private static let games = chosenGames(from: allGames)
  private static let allGames = [
    "battleships", "checkers", "chess", "connectFour", "dotsAndBoxes", "liarsDice", "dominoes",
    "pool",
    "crazyEights",
    "poker",
    "blackjack", "scopa", "airHockey", "pingPong", "tiltMaze", "reactor", "wavelength",
  ]

  override func setUp() async throws {
    continueAfterFailure = true
    // All games are listed here, so an empty choice is a wrong name.
    XCTAssertFalse(Self.games.isEmpty, "There is no such game")
  }

  override func tearDown() async throws {
    await MainActor.run { XCUIDevice.shared.appearance = .light }
  }

  /// Starts a game and goes past its first questions, to the screen that is played on.
  @MainActor
  private func open(_ game: String, _ arguments: [String] = []) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["-loopback", "-seed", "5"] + arguments
    app.launch()
    let row = app.buttons["game-\(game)"]
    XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 60), "\(game) opens")
    for _ in 0..<12 where !row.exists || !row.isHittable { app.swipeUp(velocity: .slow) }
    row.tap()
    let first: XCUIElement? =
      switch game {
      case "chess": app.buttons["No clock"]
      case "battleships": app.buttons["Ready"]
      case "liarsDice": app.buttons["roll"]
      case "reactor": app.buttons["level-one"]
      default: nil
      }
    if let first {
      // Lists load only the rows near the screen.
      _ = first.waitForExistence(timeout: 5)
      for _ in 0..<8 where !first.exists || !first.isHittable { app.swipeUp(velocity: .slow) }
      first.tap()
    }
    _ = playArea(app).waitForExistence(timeout: 5)
    for _ in 0..<4 where !playArea(app).exists { app.swipeUp(velocity: .slow) }
    XCTAssertTrue(playArea(app).exists, game)
    if game == "battleships" {
      XCTAssertTrue(app.buttons["Ready"].waitForNonExistence(timeout: 10))
      XCTAssertTrue(
        app.descendants(matching: .any)["target-0-0"].firstMatch.waitForExistence(timeout: 10))
    }
    return app
  }

  @MainActor
  private func playArea(_ app: XCUIApplication) -> XCUIElement {
    app.descendants(matching: .any)["play-area"].firstMatch
  }

  @MainActor
  func test_S12_01_S12_02_S12_04_layout() {
    for game in Self.games {
      let app = open(game)
      let window = app.windows.firstMatch.frame
      let area = playArea(app).frame
      let bar = app.navigationBars.firstMatch

      XCTAssertEqual(area.midX, window.midX, accuracy: 2, game)
      XCTAssertGreaterThanOrEqual(area.minY, bar.frame.maxY - 1, "\(game) is under the bar")
      XCTAssertLessThanOrEqual(area.minX, window.maxX, game)
      if game != "reactor" {  // Its modules scroll.
        XCTAssertLessThanOrEqual(area.maxY, window.maxY, "\(game) does not fit")
      }
      // No control outside the play area may lie on top of it.
      let inside = Set(
        playArea(app).descendants(matching: .button).allElementsBoundByIndex.map(\.frame.debugged))
      for button in app.buttons.allElementsBoundByIndex
      where !inside.contains(button.frame.debugged) {
        let overlap = button.frame.intersection(area)
        XCTAssertTrue(
          overlap.isNull || overlap.height < 1 || overlap.width < 1,
          "\(button.label) covers \(game)")
      }

      let isBoard = [
        "battleships", "checkers", "chess", "connectFour", "dotsAndBoxes", "airHockey", "pingPong",
        "tiltMaze",
      ].contains(game)
      if isBoard {
        XCTAssertGreaterThanOrEqual(boardWidth(app, game) / window.width, 0.92, game)
      }

      let drop = app.buttons.matching(identifier: "Drop connection")
      XCTAssertEqual(drop.count, 1, game)
      XCTAssertTrue(bar.buttons["Drop connection"].exists, game)
      XCTAssertGreaterThan(drop.firstMatch.frame.midX, window.midX, game)
      XCTAssertFalse(app.buttons["Share the game"].exists, game)
      app.terminate()
    }
  }

  /// From the first square to the last, without the margin beside the board.
  @MainActor
  private func boardWidth(_ app: XCUIApplication, _ game: String) -> CGFloat {
    let (first, last): (String, String) =
      switch game {
      case "battleships": ("target-0-0", "target-9-0")
      case "airHockey", "pingPong": ("table", "table")
      case "tiltMaze": ("maze", "maze")
      case "connectFour": ("column-0", "column-6")
      case "dotsAndBoxes": ("line-30", "line-35")
      default: ("square-0-0", "square-0-7")
      }
    let elements = app.descendants(matching: .any)
    return elements[first].firstMatch.frame.union(elements[last].firstMatch.frame).width
  }

  @MainActor
  func test_S12_04_S12_05_chessMovesAndSharing() {
    let app = open("chess")
    func tap(_ row: Int, _ column: Int) {
      app.descendants(matching: .any)["square-\(row)-\(column)"].firstMatch.tap()
    }
    tap(1, 3)
    tap(3, 3)
    let toggle = app.buttons["toggle-moves"]
    XCTAssertTrue(toggle.waitForExistence(timeout: 10))
    let moves = app.staticTexts["moves"]
    XCTAssertFalse(moves.exists)
    toggle.tap()
    XCTAssertTrue(moves.waitForExistence(timeout: 5))
    XCTAssertTrue(moves.label.hasPrefix("1. d4"))
    keepScreenshot("Chess moves")
    toggle.tap()
    XCTAssertTrue(moves.waitForNonExistence(timeout: 5))

    app.buttons["Resign"].tap()
    app.sheets.buttons["Resign"].firstMatch.tap()
    let share = app.navigationBars.buttons["Share the game"]
    XCTAssertTrue(share.waitForExistence(timeout: 10))
    XCTAssertEqual(app.buttons.matching(identifier: "Share the game").count, 1)
    XCTAssertGreaterThan(share.frame.midX, app.windows.firstMatch.frame.midX)
  }

  @MainActor
  func test_S12_08_lightAndDark() {
    for (appearance, name) in [(XCUIDevice.Appearance.light, "light"), (.dark, "dark")] {
      XCUIDevice.shared.appearance = appearance
      for game in Self.games {
        let app = open(game)
        let screenshot = XCUIScreen.main.screenshot()
        keep(screenshot, named: "Look \(game) \(name)")
        XCTAssertEqual(isDark(screenshot.image), appearance == .dark, "\(game) \(name)")
        app.terminate()
      }
    }
  }

  /// Whether the left edge near the top, which shows only background, is dark.
  private func isDark(_ image: UIImage) -> Bool {
    var pixel = [UInt8](repeating: 0, count: 4)
    guard let picture = image.cgImage,
      let context = CGContext(
        data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
      let strip = picture.cropping(
        to: CGRect(x: 2, y: picture.height * 3 / 100, width: 20, height: picture.height / 100))
    else { return false }
    context.interpolationQuality = .medium
    context.draw(strip, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    return pixel[0..<3].allSatisfy { $0 < 100 }
  }

  @MainActor
  func test_S12_08_largestText() {
    let arguments = [
      "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
    ]
    for game in Self.games {
      let app = open(game, arguments)
      let window = app.windows.firstMatch.frame
      keepScreenshot("Large \(game)")
      for button in app.buttons.allElementsBoundByIndex where !button.frame.isEmpty {
        XCTAssertGreaterThanOrEqual(button.frame.minX, window.minX - 1, "\(game): \(button.label)")
        XCTAssertLessThanOrEqual(button.frame.maxX, window.maxX + 1, "\(game): \(button.label)")
      }
      app.terminate()
    }
  }
}

extension CGRect {
  fileprivate var debugged: String { debugDescription }
}
