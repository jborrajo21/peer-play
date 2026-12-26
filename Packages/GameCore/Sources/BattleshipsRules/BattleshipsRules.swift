import GameCore

public enum BattleshipsRules: GameRules {
  public struct State: Codable, Equatable, Sendable {
    var fleets: [Player: [Ship]] = [:]
    /// The cells each player has fired at, oldest first.
    var shots: [Player: [Cell]] = [.host: [], .guest: []]
    var turn: Player
  }

  public enum Move: Codable, Equatable, Sendable {
    case placeFleet([Ship])
    case fire(Cell)
  }

  public enum ShotResult: String, Codable, Sendable {
    case miss, hit, sunk
  }

  public struct Shot: Codable, Equatable, Sendable {
    public let cell: Cell
    /// Every hit on a sunk ship reads as sunk.
    public let result: ShotResult
  }

  public struct PlayerView: Codable, Equatable, Sendable {
    /// Empty until this player has placed them.
    public let myFleet: [Ship]
    public let myShots: [Shot]
    public let opponentShots: [Shot]
    public let sunkShips: [Ship]
    public let opponentIsReady: Bool
    public let turn: Player
    /// The other fleet, once the game is over.
    public let revealedFleet: [Ship]?

    public var isPlacing: Bool { myFleet.isEmpty || !opponentIsReady }
  }

  public static func initial(seed: UInt64, firstPlayer: Player) -> State {
    State(turn: firstPlayer)
  }

  public static func apply(_ move: Move, by player: Player, to state: inout State) throws {
    guard outcome(of: state) == nil else { throw MoveError.gameOver }
    switch move {
    case .placeFleet(let ships):
      guard state.fleets[player] == nil, Fleet.isValid(ships) else { throw MoveError.notAllowed }
      state.fleets[player] = ships
    case .fire(let cell):
      guard state.fleets.count == 2 else { throw MoveError.notAllowed }
      guard state.turn == player else { throw MoveError.notYourTurn }
      guard cell.isOnBoard, !state.shots[player, default: []].contains(cell) else {
        throw MoveError.notAllowed
      }
      state.shots[player, default: []].append(cell)
      let isHit = state.fleets[player.other, default: []].contains { $0.cells.contains(cell) }
      if !isHit { state.turn = player.other }
    }
  }

  public static func view(of state: State, for player: Player) -> PlayerView {
    PlayerView(
      myFleet: state.fleets[player] ?? [],
      myShots: results(of: player, in: state),
      opponentShots: results(of: player.other, in: state),
      sunkShips: sunkShips(of: player.other, in: state),
      opponentIsReady: state.fleets[player.other] != nil,
      turn: state.turn,
      revealedFleet: outcome(of: state) == nil ? nil : state.fleets[player.other])
  }

  public static func outcome(of state: State) -> Outcome? {
    for player in Player.allCases
    where sunkShips(of: player, in: state).count == Fleet.lengths.count {
      return .win(player.other)
    }
    return nil
  }

  private static func sunkShips(of player: Player, in state: State) -> [Ship] {
    let hits = Set(state.shots[player.other] ?? [])
    // In a fixed order, because the order the player placed them in is not public.
    return (state.fleets[player] ?? [])
      .filter { $0.cells.allSatisfy(hits.contains) }
      .sorted { ($0.origin.y, $0.origin.x) < ($1.origin.y, $1.origin.x) }
  }

  private static func results(of shooter: Player, in state: State) -> [Shot] {
    let targets = Set((state.fleets[shooter.other] ?? []).flatMap(\.cells))
    let sunk = Set(sunkShips(of: shooter.other, in: state).flatMap(\.cells))
    return (state.shots[shooter] ?? []).map { cell in
      Shot(
        cell: cell,
        result: sunk.contains(cell) ? .sunk : targets.contains(cell) ? .hit : .miss)
    }
  }
}
