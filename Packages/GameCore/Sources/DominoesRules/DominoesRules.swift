import GameCore

/// The draw game for two: match the ends of the row, and draw while nothing fits.
public enum DominoesRules: GameRules {
  /// Whoever has this many points after a round wins.
  public static let pointsToWin = 50
  static let handSize = 7

  /// A domino. The lower number comes first.
  public struct Tile: Codable, Hashable, Sendable {
    public let low: Int
    public let high: Int

    init(_ a: Int, _ b: Int) {
      (low, high) = (min(a, b), max(a, b))
    }

    public init(from decoder: any Decoder) throws {
      let container = try decoder.singleValueContainer()
      let numbers = try container.decode([Int].self)
      guard numbers.count == 2, 0 <= numbers[0], numbers[0] <= numbers[1], numbers[1] <= 6 else {
        throw DecodingError.dataCorruptedError(
          in: container, debugDescription: "Not a domino")
      }
      (low, high) = (numbers[0], numbers[1])
    }

    public func encode(to encoder: any Encoder) throws {
      var container = encoder.singleValueContainer()
      try container.encode([low, high])
    }

    public var isDouble: Bool { low == high }
    public var pips: Int { low + high }
    public func has(_ number: Int) -> Bool { low == number || high == number }

    /// All 28, from 0-0 to 6-6.
    public static let all = (0...6).flatMap { low in (low...6).map { Tile(low, $0) } }
  }

  public enum End: String, Codable, CaseIterable, Sendable {
    case left, right
  }

  /// A domino in the row, as seen from left to right.
  public struct Placed: Codable, Equatable, Hashable, Sendable {
    public let tile: Tile
    /// Whether the higher number is on the left.
    public let isTurned: Bool

    public var left: Int { isTurned ? tile.high : tile.low }
    public var right: Int { isTurned ? tile.low : tile.high }
  }

  /// The dominoes on the table.
  public struct Row: Codable, Equatable, Sendable {
    public private(set) var tiles: [Placed] = []
    /// Where the first one played is, because the row grows to both sides.
    public private(set) var start = 0

    /// The number that is open at an end.
    public func number(at end: End) -> Int? {
      end == .left ? tiles.first?.left : tiles.last?.right
    }

    /// Where a domino fits. An empty row has only one place.
    public func ends(for tile: Tile) -> [End] {
      guard let left = number(at: .left), let right = number(at: .right) else { return [.right] }
      return (tile.has(left) ? [.left] : []) + (tile.has(right) ? [.right] : [])
    }

    /// Only for places that `ends` allows.
    mutating func add(_ tile: Tile, at end: End) {
      switch (end, number(at: end)) {
      case (_, nil): tiles = [Placed(tile: tile, isTurned: false)]
      case (.left, let open?):
        tiles.insert(Placed(tile: tile, isTurned: tile.high != open), at: 0)
        start += 1
      case (.right, let open?): tiles.append(Placed(tile: tile, isTurned: tile.low != open))
      }
    }

    var isPossible: Bool {
      zip(tiles, tiles.dropFirst()).allSatisfy { $0.right == $1.left }
        && (tiles.isEmpty ? start == 0 : tiles.indices.contains(start))
    }
  }

  public enum Move: Codable, Equatable, Sendable {
    case play(Tile, at: End)
    /// Takes one from the pile. Only possible if nothing fits.
    case draw
    /// Only possible if nothing fits and the pile is empty.
    case pass
    /// Asks for the next round. It is dealt once both players have.
    case nextRound
  }

  /// What a player did, which both can see.
  public enum Action: Codable, Equatable, Sendable {
    case played(Tile, at: End)
    /// Drew this many in a row.
    case drew(Int)
    case passed
  }

  public struct Step: Codable, Equatable, Sendable {
    public let player: Player
    public let action: Action
  }

  public struct Result: Codable, Equatable, Sendable {
    /// What each player still had.
    public let hands: [Player: [Tile]]
    /// Nil if both had the same number of pips left.
    public let winner: Player?
    public let points: Int

    init(hands: [Player: [Tile]]) {
      self.hands = hands
      let host = (hands[.host] ?? []).reduce(0) { $0 + $1.pips }
      let guest = (hands[.guest] ?? []).reduce(0) { $0 + $1.pips }
      // An empty hand wins even against one with only the double blank.
      let isEmpty = Player.allCases.filter { (hands[$0] ?? []).isEmpty }
      winner = isEmpty.first ?? (host == guest ? nil : host < guest ? .host : .guest)
      points = abs(host - guest)
    }
  }

  public struct State: Codable, Equatable, Sendable {
    /// Counts from 1. Zero before the first deal.
    var round = 0
    var scores: [Player: Int] = [.host: 0, .guest: 0]
    /// Face down, in random order. No seed is ever kept.
    var pile: [Tile] = []
    var hands: [Player: [Tile]] = [:]
    var row = Row()
    var turn: Player
    var steps: [Step] = []
    var result: Result?
    var ready: Set<Player> = [.host, .guest]
    /// Starts the next round.
    var first: Player
  }

  public struct PlayerView: Codable, Equatable, Sendable {
    public let round: Int
    public let scores: [Player: Int]
    public let turn: Player
    public let myHand: [Tile]
    public let opponentTileCount: Int
    public let pileCount: Int
    public let row: Row
    /// Everything that happened in this round.
    public let steps: [Step]
    /// At the end of a round.
    public let result: Result?
    public let isReady: Bool
    public let opponentIsReady: Bool

    /// Every way to play the dominoes in the hand.
    public var plays: [Move] {
      myHand.flatMap { tile in row.ends(for: tile).map { .play(tile, at: $0) } }
    }
  }

  public static func initial(seed: UInt64, firstPlayer: Player) -> State {
    // Each round needs its own seed, so even the first one waits for `advance`.
    State(turn: firstPlayer, first: firstPlayer)
  }

  public static func apply(_ move: Move, by player: Player, to state: inout State) throws {
    guard outcome(of: state) == nil else { throw MoveError.gameOver }
    if move == .nextRound {
      guard state.result != nil, !state.ready.contains(player) else { throw MoveError.notAllowed }
      state.ready.insert(player)
      return
    }
    guard state.round > 0, state.result == nil else { throw MoveError.notAllowed }
    guard state.turn == player else { throw MoveError.notYourTurn }
    let hand = state.hands[player] ?? []
    let isStuck = hand.allSatisfy { state.row.ends(for: $0).isEmpty }
    switch move {
    case .play(let tile, let end):
      guard hand.contains(tile), state.row.ends(for: tile).contains(end) else {
        throw MoveError.notAllowed
      }
      state.play(tile, at: end, by: player)
    case .draw:
      guard isStuck, let tile = state.pile.popLast() else { throw MoveError.notAllowed }
      state.hands[player, default: []].append(tile)
      if case .drew(let count) = state.steps.last?.action, state.steps.last?.player == player {
        state.steps[state.steps.count - 1] = Step(player: player, action: .drew(count + 1))
      } else {
        state.steps.append(Step(player: player, action: .drew(1)))
      }
      // The last one of the pile may fit nowhere either.
      state.finishIfBlocked()
    case .pass:
      guard isStuck, state.pile.isEmpty else { throw MoveError.notAllowed }
      state.steps.append(Step(player: player, action: .passed))
      state.turn = player.other
      state.finishIfBlocked()
    case .nextRound: break
    }
  }

  public static func view(of state: State, for player: Player) -> PlayerView {
    PlayerView(
      round: state.round, scores: state.scores, turn: state.turn,
      myHand: state.hands[player] ?? [], opponentTileCount: state.hands[player.other]?.count ?? 0,
      pileCount: state.pile.count, row: state.row, steps: state.steps, result: state.result,
      isReady: state.ready.contains(player), opponentIsReady: state.ready.contains(player.other))
  }

  public static func outcome(of state: State) -> Outcome? {
    // Only one player gets points in a round, so never both at once.
    Player.allCases.first { state.scores[$0, default: 0] >= pointsToWin }.map { .win($0) }
  }

  /// Deals once both players are ready.
  public static func advance(
    _ state: inout State, by elapsed: Duration, freshSeed: () -> UInt64
  ) -> Bool {
    guard state.ready.count == 2, outcome(of: state) == nil else { return false }
    var generator = SplitMix64(seed: freshSeed())
    var tiles = Tile.all
    generator.shuffle(&tiles)
    state.deal(tiles)
    return true
  }

  public static func isPossible(_ state: State) -> Bool {
    let hands = Player.allCases.map { state.hands[$0] ?? [] }
    let tiles = state.pile + hands.flatMap { $0 } + state.row.tiles.map(\.tile)
    guard (0...1_000_000).contains(state.round),
      Player.allCases.allSatisfy({ (0...1_000).contains(state.scores[$0] ?? -1) }),
      Player.allCases.count(where: { state.scores[$0, default: 0] >= pointsToWin }) < 2
    else { return false }
    guard state.round > 0 else {
      return tiles.isEmpty && state.result == nil && state.ready.count == 2
    }
    guard tiles.count == 28, Set(tiles) == Set(Tile.all), state.row.isPossible,
      state.stepsArePossible
    else { return false }
    let isOver = hands.contains(where: \.isEmpty) || state.isBlocked
    if let result = state.result { return isOver && result == Result(hands: state.hands) }
    return !isOver && state.ready.isEmpty && outcome(of: state) == nil
  }
}

extension DominoesRules.State {
  /// Whether these steps lead from the deal to this row and this pile.
  fileprivate var stepsArePossible: Bool {
    var played = DominoesRules.Row()
    var left = DominoesRules.Tile.all.count - 2 * DominoesRules.handSize
    for step in steps {
      switch step.action {
      case .played(let tile, let end):
        guard played.ends(for: tile).contains(end) else { return false }
        played.add(tile, at: end)
      case .drew(let count):
        guard count > 0, count <= left else { return false }
        left -= count
      case .passed:
        guard left == 0 else { return false }
      }
    }
    return played == row && left == pile.count
  }

  mutating func deal(_ shuffled: [DominoesRules.Tile]) {
    round += 1
    pile = shuffled
    (row, steps, result, ready) = (.init(), [], nil, [])
    for player in [first, first.other] {
      hands[player] = pile.suffix(DominoesRules.handSize)
      pile.removeLast(DominoesRules.handSize)
    }
    turn = first
    first = first.other
  }

  fileprivate mutating func play(
    _ tile: DominoesRules.Tile, at end: DominoesRules.End, by player: Player
  ) {
    hands[player, default: []].removeAll { $0 == tile }
    row.add(tile, at: end)
    steps.append(.init(player: player, action: .played(tile, at: end)))
    turn = player.other
    if hands[player]?.isEmpty == true { finish() } else { finishIfBlocked() }
  }

  /// Whether nobody can ever play again in this round.
  fileprivate var isBlocked: Bool {
    pile.isEmpty && hands.values.allSatisfy { $0.allSatisfy { row.ends(for: $0).isEmpty } }
  }

  fileprivate mutating func finishIfBlocked() {
    if isBlocked { finish() }
  }

  private mutating func finish() {
    let result = DominoesRules.Result(hands: hands)
    if let winner = result.winner { scores[winner, default: 0] += result.points }
    self.result = result
  }
}
