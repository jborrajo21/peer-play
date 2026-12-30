import Foundation
import GameCore

public struct SavedMatch: Codable, Equatable, Sendable {
  public let id: UUID
  public let game: Game
  public let firstPlayer: Player
  /// The host's full state. The guest has none: it receives a view on reconnecting.
  public var hostState: Data?

  public init(id: UUID, game: Game, firstPlayer: Player, hostState: Data?) {
    self.id = id
    self.game = game
    self.firstPlayer = firstPlayer
    self.hostState = hostState
  }
}

public struct FinishedMatch: Codable, Equatable, Sendable {
  public let id: UUID
  public let game: Game
  public let outcome: Outcome

  public init(id: UUID, game: Game, outcome: Outcome) {
    (self.id, self.game, self.outcome) = (id, game, outcome)
  }
}

/// What a phone needs to return to a session after the app was closed.
public struct SavedSession: Codable, Equatable, Sendable {
  public let id: UUID
  public let role: Player
  public let code: String
  public var opponent: PlayerIdentity
  public var match: SavedMatch?
  /// Told to the other phone on each reconnect, in case it missed the result.
  public var lastFinished: FinishedMatch?

  public init(
    id: UUID, role: Player, code: String, opponent: PlayerIdentity, match: SavedMatch?,
    lastFinished: FinishedMatch? = nil
  ) {
    self.id = id
    self.role = role
    self.code = code
    self.opponent = opponent
    self.match = match
    self.lastFinished = lastFinished
  }
}

public struct SessionStore {
  private let file: SavedFile<SavedSession>

  public init(folder: URL) {
    file = SavedFile(url: folder.appendingPathComponent("session.json"), format: 1)
  }

  public func save(_ session: SavedSession) throws { try file.save(session) }
  public func load() -> LoadResult<SavedSession> { file.load() }
  public func delete() { file.delete() }
}
