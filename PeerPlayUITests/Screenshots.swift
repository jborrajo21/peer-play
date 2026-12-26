import XCTest

extension XCTestCase {
  /// Saved in the test results, so that each screen can be looked at after a run.
  @MainActor
  func keepScreenshot(_ name: String) {
    let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
