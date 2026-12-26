import XCTest

extension XCTestCase {
  /// Saved in the test results, so that each screen can be looked at after a run.
  @MainActor
  func keepScreenshot(_ name: String) {
    keep(XCUIScreen.main.screenshot(), named: name)
  }

  @MainActor
  func keep(_ screenshot: XCUIScreenshot, named name: String) {
    let attachment = XCTAttachment(screenshot: screenshot)
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
