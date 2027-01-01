import XCTest

final class PairingUITests: XCTestCase {
  @MainActor
  private func openPairing(simulating condition: String) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["-simulate", condition]
    app.launch()
    app.buttons["Connect to a device"].tap()
    return app
  }

  @MainActor
  func test_theHostSeesACode() {
    let app = XCUIApplication()
    app.launch()
    let connect = app.buttons["Connect to a device"]
    XCTAssertTrue(connect.waitForExistence(timeout: 20))
    connect.tap()
    app.buttons["Host a match"].tap()
    XCTAssertTrue(app.staticTexts["pairing-code"].waitForExistence(timeout: 10))
    keepScreenshot("Host nearby")
    app.buttons["Cancel"].tap()
  }

  @MainActor
  func test_S1_09_deniedPermissionShowsInstructionsAndNoSpinner() {
    let app = openPairing(simulating: "permissionDenied")
    for role in ["Host a match", "Join a match"] {
      app.buttons[role].tap()
      let message = app.descendants(matching: .any)["pairing-error"].firstMatch
      XCTAssertTrue(message.waitForExistence(timeout: 10))
      XCTAssertTrue(message.label.contains("turn on Local Network"))
      let settings = app.descendants(matching: .any)["Open Settings"].firstMatch
      XCTAssertTrue(settings.exists && settings.isHittable)
      XCTAssertEqual(app.activityIndicators.count, 0)
      app.buttons["Cancel"].tap()
    }
  }

  @MainActor
  func test_S1_10_wifiOffTellsThePlayerToSwitchItOn() {
    let app = openPairing(simulating: "wifiOff")
    let advice = app.descendants(matching: .any)["wifi-off"].firstMatch
    XCTAssertTrue(advice.waitForExistence(timeout: 10))
    XCTAssertTrue(advice.label.contains("Switch Wi-Fi on"))
  }

  @MainActor
  func test_S25_07_joiningWithACode() {
    // Nobody answers there, but the app can find it.
    let host = NetService(
      domain: "local.", type: "_duogames._tcp.", name: "Robin nearby", port: 49999)
    host.publish()
    defer { host.stop() }
    let app = XCUIApplication()
    app.launch()
    app.buttons["Connect to a device"].tap()
    app.buttons["Join a match"].tap()
    let row = app.buttons["Robin nearby"]
    XCTAssertTrue(row.waitForExistence(timeout: 20))
    row.tap()
    let field = app.textFields["code-field"]
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    // Not "join", because that is also the name of the Return key on an iPad.
    let join = app.buttons["join-button"]
    field.tap()
    field.typeText("12 a345")
    XCTAssertEqual(field.value as? String, "12345")
    XCTAssertFalse(join.isEnabled)
    field.typeText("6\n")
    XCTAssertTrue(app.staticTexts["Connecting…"].waitForExistence(timeout: 5), "Return joins")
    app.buttons["Cancel"].tap()

    app.buttons["Join a match"].tap()
    XCTAssertTrue(row.waitForExistence(timeout: 20))
    row.tap()
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.tap()
    field.typeText("1234567")
    XCTAssertEqual(field.value as? String, "123456")
    keepScreenshot("Join with a code")
    join.tap()
    XCTAssertTrue(app.staticTexts["Connecting…"].waitForExistence(timeout: 5))
    app.buttons["Cancel"].tap()
  }
}
