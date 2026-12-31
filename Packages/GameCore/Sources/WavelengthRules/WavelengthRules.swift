import GameCore

/// One player sees where the target is on a scale and says a clue. The other one sets the needle.
public enum WavelengthRules: GameRules {
  public static let roundCount = 8
  /// Both win with this many points together. The most is 4 in each round.
  public static let pointsToWin = 18
  static let choices = 2

  /// How far the needle can be from the middle of the target, for how many points.
  public static let zones: [(points: Int, distance: Int)] = [(4, 3), (3, 9), (2, 15)]

  public static func points(for guess: Place, target: Place) -> Int {
    zones.first { abs(guess.value - target.value) <= $0.distance }?.points ?? 0
  }

  public enum Move: Codable, Equatable, Sendable {
    /// The guide picks one of the scales.
    case choose(Scale)
    /// The other player sets the needle. It cannot be moved again.
    case guess(Place)
    /// Asks for the next round. It starts once both players have.
    case nextRound
  }

  public struct State: Codable, Equatable, Sendable {
    /// Counts from 1. Zero before the first round.
    var round = 0
    /// Of both players together, before this round.
    var earlierPoints = 0
    /// Says the clue in this round.
    var guide: Player
    var used: [Scale] = []
    var choices: [Scale] = []
    var scale: Scale?
    var target = Place(50)
    var guess: Place?
    var ready: Set<Player> = [.host, .guest]

    var points: Int {
      earlierPoints + (guess.map { WavelengthRules.points(for: $0, target: target) } ?? 0)
    }
  }

  public struct PlayerView: Codable, Equatable, Sendable {
    public let round: Int
    /// Of both players together.
    public let points: Int
    public let guide: Player
    /// Only for the guide, until one is picked.
    public let choices: [Scale]
    public let scale: Scale?
    /// For the guide once the scale is picked, and for the other player after the guess.
    public let target: Place?
    public let guess: Place?
    public let isReady: Bool
    public let opponentIsReady: Bool

    /// What the guess brought.
    public var roundPoints: Int? {
      guard let guess, let target else { return nil }
      return WavelengthRules.points(for: guess, target: target)
    }
  }

  public static func initial(seed: UInt64, firstPlayer: Player) -> State {
    // Each round needs its own seed, so even the first one waits for `advance`, which changes
    // the guide.
    State(guide: firstPlayer.other)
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
      guard player != state.guide else { throw MoveError.notYourTurn }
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
      round: state.round, points: state.points, guide: state.guide,
      choices: isGuide && state.scale == nil ? state.choices : [], scale: state.scale,
      target: seesTarget ? state.target : nil, guess: state.guess,
      isReady: state.ready.contains(player), opponentIsReady: state.ready.contains(player.other))
  }

  public static func outcome(of state: State) -> Outcome? {
    guard state.round == roundCount, state.guess != nil else { return nil }
    return state.points >= pointsToWin ? .teamWin : .teamLoss
  }

  /// Starts a round once both players are ready.
  public static func advance(
    _ state: inout State, by elapsed: Duration, freshSeed: () -> UInt64
  ) -> Bool {
    guard state.ready.count == 2, outcome(of: state) == nil else { return false }
    var generator = SplitMix64(seed: freshSeed())
    var scales = Scale.all.filter { !state.used.contains($0) }
    generator.shuffle(&scales)
    let choices = Array(scales.prefix(Self.choices))
    state.earlierPoints = state.points
    state.round += 1
    state.guide = state.guide.other
    state.choices = choices
    state.used += choices
    (state.scale, state.guess, state.ready) = (nil, nil, [])
    // Never so close to an end that a part of the target is missing.
    let edge = zones.last!.distance
    state.target = Place(edge + generator.next(below: 101 - 2 * edge))
    return true
  }

  public static func isPossible(_ state: State) -> Bool {
    if state.round == 0 { return state == State(guide: state.guide) }
    return (1...roundCount).contains(state.round)
      && (0...(state.round - 1) * 4).contains(state.earlierPoints)
      && state.used.count == state.round * choices && Set(state.used).count == state.used.count
      && state.choices == state.used.suffix(choices)
      && state.scale.map(state.choices.contains) ?? (state.guess == nil)
      && state.ready.count < 2 && (state.guess != nil || state.ready.isEmpty)
  }
}
