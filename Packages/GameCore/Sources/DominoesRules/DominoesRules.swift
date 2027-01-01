import GameCore

/// The draw game: match the ends of the row, and draw while nothing fits. Two or three play for
/// themselves. Four play in pairs and have all dominoes, and the points of a pair are kept under
/// the one who came first.
public enum DominoesRules: GameRules {
  /// With two, whoever has this many points after a round wins.
  public static let pointsToWin = 50
  public static let tableSizes = [2, 3, 4]

  /// A round is worth more when more dominoes are left.
  public static func pointsToWin(for players: Int) -> Int { players == 2 ? pointsToWin : 100 }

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
    /// Asks for the next round. It is dealt once everyone has.
    case nextRound
  }

  /// What a player did, which everyone can see.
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
    /// The side that won. Nil if the best had the same number of pips left.
    public let winner: Player?
    public let points: Int

    init(hands: [Player: [Tile]]) {
      self.hands = hands
      let players = Player.table(of: hands.count)
      var pips: [Player: Int] = [:]
      for player in players {
        pips[players.side(of: player), default: 0] += (hands[player] ?? []).reduce(0) {
          $0 + $1.pips
        }
      }
      // An empty hand wins even against one with only the double blank. What the partner still has
      // does not count then.
      if let isOut = players.first(where: { (hands[$0] ?? []).isEmpty }) {
        let side = players.side(of: isOut)
        winner = side
        points = pips.filter { $0.key != side }.values.reduce(0, +)
        return
      }
      let fewest = pips.values.min() ?? 0
      let best = players.sides.filter { pips[$0] == fewest }
      winner = best.count == 1 ? best[0] : nil
      points = best.count == 1 ? pips.values.reduce(0) { $0 + $1 - fewest } : 0
    }
  }

  public struct State: Codable, Equatable, Sendable {
    /// Counts from 1. Zero before the first deal.
    var round = 0
    /// In the order of their turns.
    var players = Player.pair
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
    public let tileCounts: [Player: Int]
    public let pileCount: Int
    public let row: Row
    /// Everything that happened in this round.
    public let steps: [Step]
    /// At the end of a round.
    public let result: Result?
    public let isReady: Bool

    /// Every way to play the dominoes in the hand.
    public var plays: [Move] {
      myHand.flatMap { tile in row.ends(for: tile).map { .play(tile, at: $0) } }
    }
  }

  public static func initial(seed: UInt64, firstPlayer: Player) -> State {
    initial(seed: seed, firstPlayer: firstPlayer, players: 2)
  }

  public static func initial(seed: UInt64, firstPlayer: Player, players count: Int) -> State {
    let players = Player.table(of: count)
    // Each round needs its own seed, so even the first one waits for `advance`.
    return State(
      players: players, scores: Dictionary(uniqueKeysWithValues: players.sides.map { ($0, 0) }),
      turn: firstPlayer, ready: Set(players), first: firstPlayer)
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
      state.turn = state.players.next(after: player)
      state.finishIfBlocked()
    case .nextRound: break
    }
  }

  public static func view(of state: State, for player: Player) -> PlayerView {
    PlayerView(
      round: state.round, scores: state.scores, turn: state.turn,
      myHand: state.hands[player] ?? [], tileCounts: state.hands.mapValues(\.count),
      pileCount: state.pile.count, row: state.row, steps: state.steps, result: state.result,
      isReady: state.ready.contains(player))
  }

  public static func outcome(of state: State) -> Outcome? {
    // Only one side gets points in a round, so never two at once.
    let goal = pointsToWin(for: state.players.count)
    guard let side = state.players.sides.first(where: { state.scores[$0, default: 0] >= goal })
    else { return nil }
    let winners = state.players.filter { state.players.side(of: $0) == side }
    return winners.count == 1 ? .win(side) : .winners(winners)
  }

  /// Deals once everyone is ready.
  public static func advance(
    _ state: inout State, by elapsed: Duration, freshSeed: () -> UInt64
  ) -> Bool {
    guard state.ready.count == state.players.count, outcome(of: state) == nil else { return false }
    var generator = SplitMix64(seed: freshSeed())
    var tiles = Tile.all
    generator.shuffle(&tiles)
    state.deal(tiles)
    return true
  }

  public static func isPossible(_ state: State) -> Bool {
    let players = state.players
    guard tableSizes.contains(players.count), players == Player.table(of: players.count),
      ([state.turn, state.first] + state.ready + state.steps.map(\.player) + state.hands.keys)
        .allSatisfy(players.contains), Set(state.scores.keys) == Set(players.sides)
    else { return false }
    let hands = players.map { state.hands[$0] ?? [] }
    let tiles = state.pile + hands.flatMap { $0 } + state.row.tiles.map(\.tile)
    guard (0...1_000_000).contains(state.round),
      players.sides.allSatisfy({ (0...1_000).contains(state.scores[$0] ?? -1) }),
      state.scores.values.count(where: { $0 >= pointsToWin(for: players.count) }) < 2
    else { return false }
    guard state.round > 0 else {
      return tiles.isEmpty && state.result == nil && state.ready.count == players.count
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
    var left = DominoesRules.Tile.all.count - players.count * DominoesRules.handSize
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
    for player in [first] + players.following(first) {
      hands[player] = pile.suffix(DominoesRules.handSize)
      pile.removeLast(DominoesRules.handSize)
    }
    turn = first
    first = players.next(after: first)
  }

  fileprivate mutating func play(
    _ tile: DominoesRules.Tile, at end: DominoesRules.End, by player: Player
  ) {
    hands[player, default: []].removeAll { $0 == tile }
    row.add(tile, at: end)
    steps.append(.init(player: player, action: .played(tile, at: end)))
    turn = players.next(after: player)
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
