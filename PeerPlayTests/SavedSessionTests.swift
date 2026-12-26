import Foundation
import GameCore
import PeerKit
import Testing

@testable import PeerPlay

@MainActor @Suite struct SavedSessionTests {
  private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)

  @Test("S2-07: a damaged file gives a message instead of a session")
  func damagedFile() throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data("nonsense".utf8).write(to: folder.appending(path: "session.json"))
    let app = AppModel(games: [], folder: folder)
    #expect(app.discardedSave)
    #expect(app.saved == nil)
    #expect(!AppModel(games: [], folder: folder).discardedSave)
  }

  @Test("S2-07: a match that cannot be restored gives a message too")
  func damagedMatch() throws {
    let match = SavedMatch(
      id: UUID(), game: .chess, firstPlayer: .host, hostState: Data("nonsense".utf8))
    try SessionStore(folder: folder).save(
      SavedSession(
        id: UUID(), role: .host, code: "123456",
        opponent: PlayerIdentity(id: UUID(), name: "Ana"), match: match, lastFinished: nil))
    let app = AppModel(games: [], folder: folder)
    #expect(app.saved != nil)
    app.resumeSavedSession()
    #expect(app.session == nil)
    #expect(app.discardedSave)
  }
}
