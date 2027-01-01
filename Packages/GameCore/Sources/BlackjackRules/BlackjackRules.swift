import GameCore

/// Blackjack for two to four, without a bank. All play their hands at the same time, and see only
/// the first card of the others until everyone is done. So nobody gains anything by waiting.
public enum BlackjackRules: GameRules {
  /// The first player with this many points wins.
  public static let pointsToWin = 7
  public static let tableSizes = [2, 3, 4]

  public enum Move: Codable, Equatable, Sendable {
    case hit, stand
    /// Takes exactly one more card, for one more point.
    case double
    /// Asks for the next round. It is dealt once everyone has.
    case nextRound
  }

  public struct Result: Codable, Equatable, Sendable {
    /// Nil if the best hands are worth the same, or all are above 21.
    public let winner: Player?
    /// What the winner gets.
    public let points: Int
    public let hands: [Player: [Card]]
    public let doubled: Set<Player>
  }

  public struct State: Codable, Equatable, Sendable {
    /// Counts from 1. Zero before the first deal.
    var round = 0
    /// In the order around the table.
    let players: [Player]
    var scores: [Player: Int]
    /// Undealt cards, in random order. No seed is ever kept.
    var deck: [Card] = []
    var cards: [Player: [Card]] = [:]
    var done: Set<Player> = []
    var doubled: Set<Player> = []
    var result: Result?
    var ready: Set<Player>
    /// Gets the first card of the next round.
    var first: Player

    init(players: [Player], first: Player) {
      (self.players, self.first) = (players, first)
      ready = Set(players)
      scores = Dictionary(uniqueKeysWithValues: players.map { ($0, 0) })
    }
  }

  public struct PlayerView: Codable, Equatable, Sendable {
    public let round: Int
    public let scores: [Player: Int]
    public let myCards: [Card]
    /// The first card of each other player, the only one that is known before the result.
    public let firstCards: [Player: Card]
    public let isDone: Bool
    public let done: Set<Player>
    public let hasDoubled: Bool
    public let result: Result?
    public let isReady: Bool

    public var canHit: Bool { result == nil && !isDone && HandTotal(myCards).total < 21 }
    public var canDouble: Bool { canHit && myCards.count == 2 }
  }

  public static func initial(seed: UInt64, firstPlayer: Player) -> State {
    initial(seed: seed, firstPlayer: firstPlayer, players: 2)
  }

  public static func initial(seed: UInt64, firstPlayer: Player, players: Int) -> State {
    // Each deal needs its own seed, so even the first round waits for `advance`.
    State(players: Player.table(of: players), first: firstPlayer)
  }

  public static func apply(_ move: Move, by player: Player, to state: inout State) throws {
    guard outcome(of: state) == nil else { throw MoveError.gameOver }
    if move == .nextRound {
      guard state.result != nil, !state.ready.contains(player) else { throw MoveError.notAllowed }
      state.ready.insert(player)
      return
    }
    guard state.round > 0, state.result == nil, !state.done.contains(player) else {
      throw MoveError.notAllowed
    }
    if move != .stand {
      let cards = state.cards[player, default: []]
      guard HandTotal(cards).total < 21, move == .hit || cards.count == 2 else {
        throw MoveError.notAllowed
      }
      state.draw(for: player)
      if move == .double { state.doubled.insert(player) }
    }
    if move != .hit || HandTotal(state.cards[player, default: []]).total >= 21 {
      state.done.insert(player)
    }
    if state.done.count == state.players.count { state.finish() }
  }

  public static func view(of state: State, for player: Player) -> PlayerView {
    PlayerView(
      round: state.round, scores: state.scores, myCards: state.cards[player] ?? [],
      firstCards: state.cards.filter { $0.key != player }.compactMapValues(\.first),
      isDone: state.done.contains(player), done: state.done,
      hasDoubled: state.doubled.contains(player), result: state.result,
      isReady: state.ready.contains(player))
  }

  public static func outcome(of state: State) -> Outcome? {
    state.players.first { state.scores[$0, default: 0] >= pointsToWin }.map { .win($0) }
  }

  /// Deals once everyone is ready.
  public static func advance(
    _ state: inout State, by elapsed: Duration, freshSeed: () -> UInt64
  ) -> Bool {
    guard state.ready.count == state.players.count, outcome(of: state) == nil else { return false }
    var generator = SplitMix64(seed: freshSeed())
    state.deal(Card.shuffledDeck(using: &generator))
    return true
  }

  public static func isPossible(_ state: State) -> Bool {
    let cards = state.deck + state.cards.values.flatMap { $0 }
    let isDealt = state.round > 0
    let count = state.players.count
    let scores = state.players.map { state.scores[$0] ?? -1 }
    return tableSizes.contains(count) && state.players == Player.table(of: count)
      && state.players.contains(state.first) && state.scores.count == count
      && state.done.isSubset(of: state.players) && state.ready.isSubset(of: state.players)
      && (0...1_000_000).contains(state.round)
      // A round is worth at most one point, and one more for each player.
      && scores.allSatisfy((0...pointsToWin + count).contains)
      && scores.filter { $0 >= pointsToWin }.count < 2
      && (isDealt ? Set(cards).count == 52 && cards.count == 52 : cards.isEmpty)
      && Set(state.cards.keys) == (isDealt ? Set(state.players) : [])
      && state.cards.values.allSatisfy { $0.count >= 2 }
      && state.doubled.isSubset(of: state.done)
      && (state.result.map { $0 == state.comparison } ?? (outcome(of: state) == nil))
      && (state.result != nil) == (isDealt && state.done.count == count)
      && (isDealt ? state.result != nil || state.ready.isEmpty : state.ready.count == count)
  }
}

extension BlackjackRules.State {
  mutating func deal(_ shuffled: [Card]) {
    round += 1
    deck = shuffled
    (cards, done, doubled, result, ready) = ([:], [], [], nil, [])
    let order = [first] + players.following(first)
    for player in order + order { draw(for: player) }
    first = players.next(after: first)
  }

  fileprivate mutating func draw(for player: Player) {
    // Even four hands never use up a deck: its 32 lowest cards have far more than 4 × 21 points.
    if let card = deck.popLast() { cards[player, default: []].append(card) }
  }

  fileprivate mutating func finish() {
    let result = comparison
    if let winner = result.winner { scores[winner, default: 0] += result.points }
    self.result = result
  }

  /// A point for the round, one for each player who doubled, and one for a blackjack.
  fileprivate var comparison: BlackjackRules.Result {
    let totals = cards.mapValues(HandTotal.init)
    let best = totals.values.map(\.strength).max() ?? 0
    let leaders = players.filter { totals[$0]?.strength == best }
    let winner = best > 0 && leaders.count == 1 ? leaders[0] : nil
    var points = 0
    if let winner {
      points = 1 + doubled.count + (totals[winner]?.isBlackjack == true ? 1 : 0)
    }
    return .init(winner: winner, points: points, hands: cards, doubled: doubled)
  }
}
