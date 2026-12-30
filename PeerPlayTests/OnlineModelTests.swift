import Foundation
import GameCore
import PeerKit
import Testing

@testable import PeerPlay

@MainActor @Suite(.timeLimit(.minutes(1))) struct OnlineModelTests {
  private func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<1_500 {
      if condition() { return true }
      try? await Task.sleep(for: .milliseconds(10))
    }
    return false
  }

  @Test("S16-08: a host and a guest meet with the host's code, also after the wait was interrupted")
  func meeting() async throws {
    let relay = try LocalRelay()
    defer { relay.stop() }
    let address = try await relay.start()
    var met: [Player: OnlineCode] = [:]
    var transports: [any ByteTransport] = []
    func model() -> OnlineModel {
      OnlineModel { role, code, transport in
        met[role] = code
        transports.append(transport)
      }
    }
    let (host, guest) = (model(), model())
    host.host(on: address)
    guard case .hosting(let code) = host.phase else {
      Issue.record("Not hosting")
      return
    }
    // As when the app was in the background to send the code.
    try await Task.sleep(for: .seconds(1))
    relay.disconnectAll()
    guest.join(code, on: address)
    #expect(await eventually { met.count == 2 })
    #expect(met == [.host: code, .guest: code])
    #expect(host.phase == .choosing && guest.phase == .choosing)
    for transport in transports { transport.close() }
  }

  @Test("S16-04: a saved online session is resumed online")
  func resuming() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try SessionStore(folder: folder).save(
      SavedSession(
        id: UUID(), role: .guest, code: "ABCD-EFGH-JKLM",
        opponent: PlayerIdentity(id: UUID(), name: "Ana"), match: nil))
    let app = AppModel(folder: folder)
    app.resumeSavedSession()
    #expect(app.session?.code.isOnline == true)
    app.closeSession()
  }
}
