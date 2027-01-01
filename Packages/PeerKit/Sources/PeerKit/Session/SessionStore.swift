import Foundation
import GameCore

public struct SavedMatch: Codable, Equatable, Sendable {
  public let id: UUID
  public let game: Game
  public let firstPlayer: Player
  /// Nil means two.
  var players: Int?
  public var playerCount: Int { players ?? 2 }
  /// The host's full state. The guest has none: it receives a view on reconnecting.
  public var hostState: Data?

  public init(id: UUID, game: Game, firstPlayer: Player, players: Int = 2, hostState: Data?) {
    self.players = players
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
  /// The host and the guest who played. Nobody else may keep the result.
  public let players: [UUID]?

  public init(id: UUID, game: Game, outcome: Outcome, players: [UUID]) {
    (self.id, self.game, self.outcome, self.players) = (id, game, outcome, players)
  }
}

/// What a phone needs to return to a session after the app was closed.
public struct SavedSession: Codable, Equatable, Sendable {
  public let id: UUID
  public let role: Player
  public let code: String
  /// The host, or on the host the first guest.
  public var opponent: PlayerIdentity
  /// Everyone in the order of their seats. Nil when there were only two.
  public var members: [PlayerIdentity]?
  public var match: SavedMatch?
  /// Told to the other phone on each reconnect, in case it missed the result.
  public var lastFinished: FinishedMatch?

  public init(
    id: UUID, role: Player, code: String, opponent: PlayerIdentity,
    members: [PlayerIdentity]? = nil, match: SavedMatch?,
    lastFinished: FinishedMatch? = nil
  ) {
    self.id = id
    self.role = role
    self.code = code
    self.opponent = opponent
    self.members = members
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
