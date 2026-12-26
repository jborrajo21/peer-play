import Foundation
import GameCore
import PeerKit
import SwiftUI
import Testing
import UIKit

@testable import PeerPlay

/// Ends after one move.
private enum OneMoveRules: GameRules {
  static func initial(seed: UInt64, firstPlayer: Player) -> Bool { false }
  static func apply(_ move: Bool, by player: Player, to state: inout Bool) throws { state = move }
  static func view(of state: Bool, for player: Player) -> Bool { state }
  static func outcome(of state: Bool) -> Outcome? { state ? .draw : nil }
}

@MainActor @Suite(.serialized) struct ScreenLockTests {
  private func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<500 {
      if condition() { return true }
      try? await Task.sleep(for: .milliseconds(10))
    }
    return false
  }

  @Test("S2-10: the screen stays on during a match only")
  func screenStaysOn() async throws {
    let app = AppModel(
      games: [GameDefinition(.checkers, rules: OneMoveRules.self)],
      folder: .temporaryDirectory.appending(path: UUID().uuidString))
    let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let window = UIWindow(windowScene: scene)
    window.rootViewController = UIHostingController(rootView: RootView(app: app))
    window.makeKeyAndVisible()
    defer { window.isHidden = true }

    app.startLoopback()
    let session = try #require(app.session)
    #expect(await eventually { session.status == .connected })
    #expect(!UIApplication.shared.isIdleTimerDisabled)

    session.startMatch(of: .checkers)
    #expect(await eventually { UIApplication.shared.isIdleTimerDisabled })
    (session.match as? Match<OneMoveRules>)?.play(true)
    #expect(await eventually { !UIApplication.shared.isIdleTimerDisabled })

    session.startMatch(of: .checkers)
    #expect(await eventually { UIApplication.shared.isIdleTimerDisabled })
    session.quitMatch()
    #expect(await eventually { !UIApplication.shared.isIdleTimerDisabled })
  }
}
