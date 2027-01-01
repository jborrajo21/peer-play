import GameCore

/// One player sees where the target is on a scale and says a clue. The next one sets the needle,
/// after talking about it with the others if there are more.
public enum WavelengthRules: GameRules {
  public static let roundCount = 8
  /// All win with this many points together. The most is 4 in each round.
  public static let pointsToWin = 18
  public static let tableSizes = [2, 3, 4]
  static let choices = 2

  /// Everyone is the guide as often as the others.
  public static func roundCount(for players: Int) -> Int { players == 3 ? 9 : roundCount }
  /// About as many in each round.
  public static func pointsToWin(for players: Int) -> Int { players == 3 ? 20 : pointsToWin }

  /// How far the needle can be from the middle of the target, for how many points.
  public static let zones: [(points: Int, distance: Int)] = [(4, 3), (3, 9), (2, 15)]

  public static func points(for guess: Place, target: Place) -> Int {
    zones.first { abs(guess.value - target.value) <= $0.distance }?.points ?? 0
  }

  public enum Move: Codable, Equatable, Sendable {
    /// The guide picks one of the scales.
    case choose(Scale)
    /// The player after the guide sets the needle. It cannot be moved again.
    case guess(Place)
    /// Asks for the next round. It starts once everyone has.
    case nextRound
  }

  public struct State: Codable, Equatable, Sendable {
    /// Counts from 1. Zero before the first round.
    var round = 0
    /// In the order of their turns as the guide.
    var players = Player.pair
    /// Of all players together, before this round.
    var earlierPoints = 0
    /// Says the clue in this round.
    var guide: Player
    var used: [Scale] = []
    var choices: [Scale] = []
    var scale: Scale?
    var target = Place(50)
    var guess: Place?
    var ready: Set<Player> = [.host, .guest]

    /// Sets the needle in this round.
    var guesser: Player { players.next(after: guide) }

    var points: Int {
      earlierPoints + (guess.map { WavelengthRules.points(for: $0, target: target) } ?? 0)
    }
  }

  public struct PlayerView: Codable, Equatable, Sendable {
    public let round: Int
    /// Of all players together.
    public let points: Int
    public let guide: Player
    public let guesser: Player
    /// Only for the guide, until one is picked.
    public let choices: [Scale]
    public let scale: Scale?
    /// For the guide once the scale is picked, and for the others after the guess.
    public let target: Place?
    public let guess: Place?
    public let isReady: Bool

    /// What the guess brought.
    public var roundPoints: Int? {
      guard let guess, let target else { return nil }
      return WavelengthRules.points(for: guess, target: target)
    }
  }

  public static func initial(seed: UInt64, firstPlayer: Player) -> State {
    initial(seed: seed, firstPlayer: firstPlayer, players: 2)
  }

  public static func initial(seed: UInt64, firstPlayer: Player, players count: Int) -> State {
    let players = Player.table(of: count)
    // Each round needs its own seed, so even the first one waits for `advance`, which changes
    // the guide.
    return State(
      players: players, guide: players.following(firstPlayer).last ?? firstPlayer,
      ready: Set(players))
  }

  public static func apply(_ move: Move, by player: Player, to state: inout State) throws {
    guard outcome(of: state) == nil else { throw MoveError.gameOver }
    switch move {
    case .choose(let scale):
      guard state.round > 0, state.scale == nil, state.choices.contains(scale) else {
        throw MoveError.notAllowed
      }
      guard player == state.guide else { throw MoveError.notYourTurn }
      state.scale = scale
    case .guess(let place):
      guard state.scale != nil, state.guess == nil else { throw MoveError.notAllowed }
      guard player == state.guesser else { throw MoveError.notYourTurn }
      state.guess = place
    case .nextRound:
      guard state.guess != nil, !state.ready.contains(player) else { throw MoveError.notAllowed }
      state.ready.insert(player)
    }
  }

  public static func view(of state: State, for player: Player) -> PlayerView {
    let isGuide = player == state.guide
    let seesTarget = state.guess != nil || (isGuide && state.scale != nil)
    return PlayerView(
      round: state.round, points: state.points, guide: state.guide, guesser: state.guesser,
      choices: isGuide && state.scale == nil ? state.choices : [], scale: state.scale,
      target: seesTarget ? state.target : nil, guess: state.guess,
      isReady: state.ready.contains(player))
  }

  public static func outcome(of state: State) -> Outcome? {
    let count = state.players.count
    guard state.round == roundCount(for: count), state.guess != nil else { return nil }
    return state.points >= pointsToWin(for: count) ? .teamWin : .teamLoss
  }

  /// Starts a round once everyone is ready.
  public static func advance(
    _ state: inout State, by elapsed: Duration, freshSeed: () -> UInt64
  ) -> Bool {
    guard state.ready.count == state.players.count, outcome(of: state) == nil else { return false }
    var generator = SplitMix64(seed: freshSeed())
    var scales = Scale.all.filter { !state.used.contains($0) }
    generator.shuffle(&scales)
    let choices = Array(scales.prefix(Self.choices))
    state.earlierPoints = state.points
    state.round += 1
    state.guide = state.players.next(after: state.guide)
    state.choices = choices
    state.used += choices
    (state.scale, state.guess, state.ready) = (nil, nil, [])
    // Never so close to an end that a part of the target is missing.
    let edge = zones.last!.distance
    state.target = Place(edge + generator.next(below: 101 - 2 * edge))
    return true
  }

  public static func isPossible(_ state: State) -> Bool {
    let players = state.players
    guard tableSizes.contains(players.count), players == Player.table(of: players.count),
      players.contains(state.guide), state.ready.isSubset(of: players)
    else { return false }
    if state.round == 0 {
      return state == State(players: players, guide: state.guide, ready: Set(players))
    }
    return (1...roundCount(for: players.count)).contains(state.round)
      && (0...(state.round - 1) * 4).contains(state.earlierPoints)
      && state.used.count == state.round * choices && Set(state.used).count == state.used.count
      && state.choices == state.used.suffix(choices)
      && state.scale.map(state.choices.contains) ?? (state.guess == nil)
      && state.ready.count < players.count && (state.guess != nil || state.ready.isEmpty)
  }
}
