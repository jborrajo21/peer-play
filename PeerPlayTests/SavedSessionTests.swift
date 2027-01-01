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

  @Test("S15-05: playing alone leaves a saved session with another phone as it is")
  func soloIsSeparate() async throws {
    let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
    try SessionStore(folder: folder).save(
      SavedSession(
        id: UUID(), role: .guest, code: "123456",
        opponent: PlayerIdentity(id: UUID(), name: "Ana"), match: nil))
    let app = AppModel(folder: folder, defaults: defaults)
    app.startSolo(.checkers, against: .hard)
    for _ in 0..<500 where app.session?.match == nil {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(app.session?.match?.game == .checkers)
    app.session?.appEnteredBackground()

    // As after closing the app.
    let next = AppModel(folder: folder, defaults: defaults)
    #expect(next.saved?.opponent.name == "Ana")
    #expect(next.savedSolo?.match?.game == .checkers)
    next.resumeSavedSolo()
    #expect(next.solo?.difficulty == .hard)
    next.closeSession()
    app.closeSession()
    let last = AppModel(folder: folder, defaults: defaults)
    #expect(last.saved?.opponent.name == "Ana")
    #expect(last.savedSolo == nil)
  }

  @Test("S15-05: a finished solo game is not offered again, and a damaged one gives a message")
  func finishedOrDamagedSolo() throws {
    let store = SessionStore(folder: folder.appending(path: "solo"))
    let id = UUID()
    func save(finished: Bool) throws {
      try store.save(
        SavedSession(
          id: UUID(), role: .host, code: "123456", opponent: Difficulty.easy.computer,
          match: SavedMatch(
            id: id, game: .checkers, firstPlayer: .host, hostState: Data("nonsense".utf8)),
          lastFinished: finished
            ? FinishedMatch(id: id, game: .checkers, outcome: .draw, players: []) : nil))
    }
    try save(finished: true)
    var app = AppModel(folder: folder)
    #expect(app.savedSolo == nil && !app.discardedSolo)

    try save(finished: false)
    app = AppModel(folder: folder)
    #expect(app.savedSolo != nil)
    app.resumeSavedSolo()
    #expect(app.session == nil && app.discardedSolo)
  }

  @Test("S15-05: two quick taps start one game")
  func quickTaps() {
    let app = AppModel(folder: folder)
    app.startSolo(.checkers, against: .easy)
    let first = app.solo
    app.startSolo(.chess, against: .hard)
    #expect(app.solo === first)
    app.closeSession()
  }
}
