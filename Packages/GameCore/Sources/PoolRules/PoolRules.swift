import GameCore

/// 8-ball: pocket the seven balls of your group, and then the 8. Four play in pairs, who share a
/// group, and take turns with the other pair.
public enum PoolRules: GameRules {
  public static let tableSizes = [2, 4]

  public enum Group: String, Codable, Sendable {
    /// 1 to 7 and 9 to 15.
    case solids, stripes

    public var numbers: ClosedRange<Int> { self == .solids ? 1...7 : 9...15 }
    public var other: Group { self == .solids ? .stripes : .solids }

    /// Nil for the cue ball and the 8.
    public init?(of number: Int) {
      switch number {
      case 1...7: self = .solids
      case 9...15: self = .stripes
      default: return nil
      }
    }
  }

  public enum Foul: String, Codable, Sendable {
    case cueBallPocketed, nothingHit, wrongBallFirst, noCushion
  }

  /// Where the player may put the cue ball before the shot.
  public enum Placing: String, Codable, Sendable {
    case none, behindLine, anywhere
  }

  /// A finished shot, with everything needed to show it again.
  public struct Record: Codable, Equatable, Sendable {
    /// Counts the shots of a match from 1.
    public let number: Int
    public let player: Player
    /// Before the shot.
    public let balls: PoolTable.Balls
    public let shot: PoolTable.Shot
    public let pocketed: [Int]
    public let foul: Foul?
  }

  public struct State: Codable, Equatable, Sendable {
    /// While the player can place the cue ball, it lies somewhere that is allowed.
    var balls: PoolTable.Balls
    var turn: Player
    var isBreak = true
    var placing = Placing.behindLine
    /// The side that has the solids. Nil while the table is open.
    var solids: Player?
    var last: Record?
    /// The balls of the last shot still roll for this many seconds on the screens. Until then,
    /// nobody can play and nobody has won.
    var rolling = 0.0
    /// The side that has won.
    var winner: Player?
    /// In the order of their turns.
    var players = Player.pair
  }

  public enum Move: Codable, Equatable, Sendable {
    /// `cueBall` is where the player puts it, if that is allowed now.
    case shoot(PoolTable.Shot, cueBall: Vector?)
  }

  public struct PlayerView: Codable, Equatable, Sendable {
    /// After the last shot.
    public let balls: PoolTable.Balls
    public let turn: Player
    public let isBreak: Bool
    public let placing: Placing
    /// The side that has the solids.
    public let solids: Player?
    public let players: [Player]
    public let last: Record?
    /// While the last shot is shown.
    public let isRolling: Bool

    /// Nil while the table is open.
    public func group(of player: Player) -> Group? {
      solids.map { $0 == players.side(of: player) ? .solids : .stripes }
    }

    /// The balls that a player still has to pocket before the 8. Nil while the table is open.
    public func left(of player: Player) -> [Int]? {
      group(of: player).map { $0.numbers.filter { balls[$0] != nil } }
    }

    /// The balls that the player may hit first.
    public var targets: [Int] {
      PoolRules.targets(of: players.side(of: turn), balls, solids: solids)
    }

    /// Whether the cue ball may be put here now.
    public func canPlace(at place: Vector) -> Bool {
      PoolRules.canPlace(at: place, placing, balls)
    }
  }

  static func targets(of side: Player, _ balls: PoolTable.Balls, solids: Player?) -> [Int] {
    let numbers =
      solids.map { Array(($0 == side ? Group.solids : .stripes).numbers) }
      ?? balls.numbers.filter { $0 != 0 && $0 != 8 }
    let own = numbers.filter { balls[$0] != nil }
    return own.isEmpty ? [8] : own
  }

  static func canPlace(at place: Vector, _ placing: Placing, _ balls: PoolTable.Balls) -> Bool {
    guard placing != .none else { return false }
    // It may stay where it is, also right next to a pocket.
    if place == balls[0] { return true }
    return (placing == .anywhere || place.y >= PoolTable.headLine) && balls.isFree(place)
      && !PoolTable.isAtPocket(place)
  }

  public static func initial(seed: UInt64, firstPlayer: Player) -> State {
    initial(seed: seed, firstPlayer: firstPlayer, players: 2)
  }

  public static func initial(seed: UInt64, firstPlayer: Player, players: Int) -> State {
    var generator = SplitMix64(seed: seed)
    // The 8 is in the middle, and the corners at the back have one ball of each group.
    var solids = Array(1...7)
    var stripes = Array(9...15)
    generator.shuffle(&solids)
    generator.shuffle(&stripes)
    var corners = [solids.removeLast(), stripes.removeLast()]
    generator.shuffle(&corners)
    var others = solids + stripes
    generator.shuffle(&others)
    var positions = [Vector?](repeating: nil, count: 16)
    positions[0] = PoolTable.headSpot
    let distance = 2 * PoolTable.radius + 0.000_6
    for row in 0..<5 {
      for column in 0...row {
        let number =
          switch (row, column) {
          case (2, 1): 8
          case (4, 0): corners[0]
          case (4, 4): corners[1]
          default: others.removeLast()
          }
        // Nobody racks perfectly, so no two breaks are the same.
        let place = Vector(
          (Double(column) - Double(row) / 2) * distance, -Double(row) * distance * 0.866_1)
        positions[number] =
          PoolTable.footSpot + place
          + Vector(generator.error(0.000_2), generator.error(0.000_2))
      }
    }
    return State(balls: .init(positions), turn: firstPlayer, players: Player.table(of: players))
  }

  public static func apply(_ move: Move, by player: Player, to state: inout State) throws {
    guard state.winner == nil else { throw MoveError.gameOver }
    guard state.turn == player else { throw MoveError.notYourTurn }
    guard case .shoot(let shot, let place) = move, state.rolling == 0, shot.isPossible else {
      throw MoveError.notAllowed
    }
    var balls = state.balls
    if let place {
      guard canPlace(at: place, state.placing, balls) else { throw MoveError.notAllowed }
      balls[0] = place
    }
    state.shoot(shot, from: balls)
  }

  public static func view(of state: State, for player: Player) -> PlayerView {
    PlayerView(
      balls: state.balls, turn: state.turn, isBreak: state.isBreak, placing: state.placing,
      solids: state.solids, players: state.players, last: state.last, isRolling: state.rolling > 0)
  }

  /// Only once the last shot has been shown, or the result would give it away.
  public static func outcome(of state: State) -> Outcome? {
    guard state.rolling == 0, let side = state.winner else { return nil }
    let winners = state.players.filter { state.players.side(of: $0) == side }
    return winners.count == 1 ? .win(side) : .winners(winners)
  }

  public static func advance(
    _ state: inout State, by elapsed: Duration, freshSeed: () -> UInt64
  ) -> Bool {
    guard state.rolling > 0 else { return false }
    let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
    state.rolling = max(0, state.rolling - seconds)
    return state.rolling == 0
  }

  public static func isPossible(_ state: State) -> Bool {
    let players = state.players
    guard tableSizes.contains(players.count), players == Player.table(of: players.count),
      players.contains(state.turn), state.last.map({ players.contains($0.player) }) ?? true,
      [state.solids, state.winner].compactMap({ $0 }).allSatisfy(players.sides.contains)
    else { return false }
    let balls = state.balls
    let numbers = balls.numbers
    guard let cue = balls[0], (0...(PoolTable.longestShot + 1)).contains(state.rolling),
      // Balls that touch may overlap by a rounding error.
      numbers.allSatisfy({ first in
        numbers.allSatisfy { second in
          first >= second
            || (balls[first]! - balls[second]!).size > 2 * PoolTable.radius - PoolTable.tolerance
        }
      }),
      (balls[8] == nil) == (state.winner != nil)
    else { return false }
    if state.placing == .behindLine, cue.y < PoolTable.headLine { return false }
    if state.isBreak {
      return numbers.count == 16 && state.last == nil && state.placing == .behindLine
        && state.solids == nil
    }
    return state.last.map { $0.balls[0] != nil && $0.number > 0 && $0.number < .max } ?? false
  }
}

extension PoolRules.State {
  mutating func shoot(_ shot: PoolTable.Shot, from start: PoolTable.Balls) {
    let player = turn
    let side = players.side(of: player)
    // Nobody but the two sides can have a group or win.
    let others = side.other
    let targets = PoolRules.targets(of: side, start, solids: solids)
    let run = PoolTable.run(shot, on: start)
    let foul: PoolRules.Foul? =
      if run.pocketed.contains(0) {
        .cueBallPocketed
      } else if run.firstHit == nil {
        .nothingHit
      } else if !isBreak, let hit = run.firstHit, !targets.contains(hit) {
        .wrongBallFirst
      } else if !run.hasTouchedCushion, run.pocketed.isEmpty {
        .noCushion
      } else {
        nil
      }
    balls = run.balls
    last = .init(
      number: (last?.number ?? 0) + 1, player: player, balls: start, shot: shot,
      pocketed: run.pocketed, foul: foul)
    // A moment to look at the table before going on.
    rolling = run.seconds + 0.5

    let pocketed = run.pocketed.filter { $0 != 0 && $0 != 8 }
    if run.pocketed.contains(8) {
      if isBreak {
        balls[8] = balls.freePlace(near: PoolTable.footSpot, for: 8)
      } else {
        winner = foul == nil && targets == [8] ? side : others
      }
    }
    var goesOn = false
    if foul == nil {
      if !isBreak, solids == nil, let group = pocketed.first.flatMap(PoolRules.Group.init) {
        solids = group == .solids ? side : others
      }
      let own = solids.map { $0 == side ? PoolRules.Group.solids : .stripes }
      goesOn = pocketed.contains { own == nil || PoolRules.Group(of: $0) == own }
    }
    placing = foul == nil ? .none : .anywhere
    if balls[0] == nil { balls[0] = balls.freePlace(near: PoolTable.headSpot, for: 0) }
    isBreak = false
    if !goesOn { turn = players.next(after: player) }
  }
}
