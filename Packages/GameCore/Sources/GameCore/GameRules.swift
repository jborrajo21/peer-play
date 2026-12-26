public enum Player: String, Codable, CaseIterable, Sendable {
  case host, guest

  public var other: Player { self == .host ? .guest : .host }
}

public enum Outcome: Codable, Equatable, Sendable {
  case win(Player)
  case draw
  /// Co-op results, shared by both players.
  case teamWin, teamLoss
}

/// The rules of one game, with no interface or networking. The host runs them.
public protocol GameRules: Sendable {
  associatedtype State: Codable & Equatable & Sendable
  associatedtype Move: Codable & Equatable & Sendable
  associatedtype PlayerView: Codable & Equatable & Sendable

  static func initial(seed: UInt64, firstPlayer: Player) -> State
  /// Throws, leaving `state` unchanged, when the move is not allowed.
  static func apply(_ move: Move, by player: Player, to state: inout State) throws
  /// Only what `player` is allowed to know.
  static func view(of state: State, for player: Player) -> PlayerView
  static func outcome(of state: State) -> Outcome?
  /// Whether a saved state could have come from a game. Damaged ones are not restored.
  static func isPossible(_ state: State) -> Bool
  /// Lets time pass and lets the host supply fresh randomness. Called often while both players
  /// are connected, and never while they are not. Returns whether the players must be told.
  static func advance(
    _ state: inout State, by elapsed: Duration, freshSeed: () -> UInt64
  ) -> Bool
}

extension GameRules {
  public static func isPossible(_ state: State) -> Bool { true }

  public static func advance(
    _ state: inout State, by elapsed: Duration, freshSeed: () -> UInt64
  ) -> Bool {
    false
  }
}

/// Why a move was refused, for games that need no more detail.
public enum MoveError: Error, Equatable, Sendable {
  case notYourTurn, notAllowed, gameOver
}
