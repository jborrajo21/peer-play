/// A seat at the table. Most games are for two: the host and one guest.
public enum Player: String, Codable, CaseIterable, Sendable {
  case host, guest, third, fourth

  /// The two players of a game for two.
  public static let pair: [Player] = [.host, .guest]

  /// The players of a game for this many, in the order of their turns.
  public static func table(of count: Int) -> [Player] {
    Array(allCases.prefix(max(0, count)))
  }

  /// The other one in a game for two.
  public var other: Player { self == .host ? .guest : .host }
}

extension [Player] {
  /// Whoever comes after `player`, going round the table.
  public func next(after player: Player) -> Player {
    following(player).first ?? player
  }

  /// Everyone else, in the order of their turns after `player`.
  public func following(_ player: Player) -> [Player] {
    guard let index = firstIndex(of: player) else { return self }
    return Array(self[(index + 1)...] + self[..<index])
  }

  /// Who plays against each other in games that four play in pairs. Partners sit opposite, and the
  /// one who came first stands for both.
  public var sides: [Player] { count == 4 ? Player.pair : self }

  public func side(of player: Player) -> Player {
    guard count == 4 else { return player }
    return player == .host || player == .third ? .host : .guest
  }
}

public enum Outcome: Codable, Equatable, Sendable {
  case win(Player)
  case draw
  /// Co-op results, shared by both players.
  case teamWin, teamLoss
  /// Several players won together against the others.
  case winners([Player])
}

/// The rules of one game, with no interface or networking. The host runs them.
public protocol GameRules: Sendable {
  associatedtype State: Codable & Equatable & Sendable
  associatedtype Move: Codable & Equatable & Sendable
  associatedtype PlayerView: Codable & Equatable & Sendable

  /// How many can play. Two, unless the game says otherwise.
  static var tableSizes: [Int] { get }
  /// A game for two.
  static func initial(seed: UInt64, firstPlayer: Player) -> State
  /// `players` is one of `tableSizes`.
  static func initial(seed: UInt64, firstPlayer: Player, players: Int) -> State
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
  public static var tableSizes: [Int] { [2] }

  public static func initial(seed: UInt64, firstPlayer: Player, players: Int) -> State {
    initial(seed: seed, firstPlayer: firstPlayer)
  }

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
