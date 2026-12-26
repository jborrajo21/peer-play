import Testing
import UIKit

@MainActor @Test func theAppHasItsIcon() throws {
  let icons = try #require(Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any])
  let primary = try #require(icons["CFBundlePrimaryIcon"] as? [String: Any])
  #expect(primary["CFBundleIconName"] as? String == "AppIcon")
  #expect(Bundle.main.url(forResource: "Assets", withExtension: "car") != nil)
}
