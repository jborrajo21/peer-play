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
}
