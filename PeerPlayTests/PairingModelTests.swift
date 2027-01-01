import PeerKit
import Testing

@testable import PeerPlay

@MainActor @Suite struct PairingModelTests {
  @Test func hostingKeepsItsCodeAcrossTheBackground() throws {
    let model = PairingModel(playerName: "Test") { _, _, _, _, _ in }
    model.startHosting()
    guard case .hosting(let code) = model.phase else {
      Issue.record("not hosting")
      return
    }
    model.appEnteredBackground()
    model.appBecameActive()
    #expect(model.phase == .hosting(code))
    #expect(model.isPairing)
    model.cancel()
    #expect(model.phase == .choosing)
    #expect(!model.isPairing)
  }

  @Test func becomingActiveDoesNothingWhenIdle() {
    let model = PairingModel(playerName: "Test") { _, _, _, _, _ in }
    model.appEnteredBackground()
    model.appBecameActive()
    #expect(model.phase == .choosing)
  }
}
