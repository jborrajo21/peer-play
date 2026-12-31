import GameCore

/// Blackjack for two, without a bank. Both play their hands at the same time, and see only the
/// first card of the other one until both are done. So nobody gains anything by waiting.
public enum BlackjackRules: GameRules {
  /// The first player with this many points wins.
  public static let pointsToWin = 7

  public enum Move: Codable, Equatable, Sendable {
    case hit, stand
    /// Takes exactly one more card, for one more point.
    case double
    /// Asks for the next round. It is dealt once both players have.
    case nextRound
  }

  public struct Result: Codable, Equatable, Sendable {
    /// Nil if both hands are worth the same, or both are above 21.
    public let winner: Player?
    /// What the winner gets.
    public let points: Int
    public let hands: [Player: [Card]]
    public let doubled: Set<Player>
  }

  public struct State: Codable, Equatable, Sendable {
    /// Counts from 1. Zero before the first deal.
    var round = 0
    var scores: [Player: Int] = [.host: 0, .guest: 0]
    /// Undealt cards, in random order. No seed is ever kept.
    var deck: [Card] = []
    var cards: [Player: [Card]] = [:]
    var done: Set<Player> = []
    var doubled: Set<Player> = []
    var result: Result?
    var ready: Set<Player> = [.host, .guest]
    /// Gets the first card of the next round.
    var first: Player
  }

  public struct PlayerView: Codable, Equatable, Sendable {
    public let round: Int
    public let scores: [Player: Int]
    public let myCards: [Card]
    /// The only one that is known before the result.
    public let opponentFirstCard: Card?
    public let isDone: Bool
    public let opponentIsDone: Bool
    public let hasDoubled: Bool
    public let result: Result?
    public let isReady: Bool
    public let opponentIsReady: Bool

    public var canHit: Bool { result == nil && !isDone && HandTotal(myCards).total < 21 }
    public var canDouble: Bool { canHit && myCards.count == 2 }
  }

  public static func initial(seed: UInt64, firstPlayer: Player) -> State {
    // Each deal needs its own seed, so even the first round waits for `advance`.
    State(first: firstPlayer)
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
    if state.done.count == 2 { state.finish() }
  }

  public static func view(of state: State, for player: Player) -> PlayerView {
    PlayerView(
      round: state.round, scores: state.scores, myCards: state.cards[player] ?? [],
      opponentFirstCard: state.cards[player.other]?.first, isDone: state.done.contains(player),
      opponentIsDone: state.done.contains(player.other),
      hasDoubled: state.doubled.contains(player), result: state.result,
      isReady: state.ready.contains(player), opponentIsReady: state.ready.contains(player.other))
  }

  public static func outcome(of state: State) -> Outcome? {
    Player.allCases.first { state.scores[$0, default: 0] >= pointsToWin }.map { .win($0) }
  }

  /// Deals once both players are ready.
  public static func advance(
    _ state: inout State, by elapsed: Duration, freshSeed: () -> UInt64
  ) -> Bool {
    guard state.ready.count == 2, outcome(of: state) == nil else { return false }
    var generator = SplitMix64(seed: freshSeed())
    state.deal(Card.shuffledDeck(using: &generator))
    return true
  }

  public static func isPossible(_ state: State) -> Bool {
    let cards = state.deck + state.cards.values.flatMap { $0 }
    let isDealt = state.round > 0
    let scores = Player.allCases.map { state.scores[$0] ?? -1 }
    return (0...1_000_000).contains(state.round)
      // A round is worth at most four points.
      && scores.allSatisfy((0..<pointsToWin + 4).contains)
      && scores.filter { $0 >= pointsToWin }.count < 2
      && (isDealt ? Set(cards).count == 52 && cards.count == 52 : cards.isEmpty)
      && (!isDealt || Player.allCases.allSatisfy { (state.cards[$0]?.count ?? 0) >= 2 })
      && (state.result != nil) == (isDealt && state.done.count == 2)
      && (isDealt ? state.result != nil || state.ready.isEmpty : state.ready.count == 2)
  }
}

extension BlackjackRules.State {
  mutating func deal(_ shuffled: [Card]) {
    round += 1
    deck = shuffled
    (cards, done, doubled, result, ready) = ([:], [], [], nil, [])
    for player in [first, first.other, first, first.other] { draw(for: player) }
    first = first.other
  }

  fileprivate mutating func draw(for player: Player) {
    // Two hands never use up a deck: 21 points take at most 11 cards.
    if let card = deck.popLast() { cards[player, default: []].append(card) }
  }

  /// A point for the round, one for each player who doubled, and one for a blackjack.
  fileprivate mutating func finish() {
    let totals = cards.mapValues(HandTotal.init)
    let (host, guest) = (totals[.host]?.strength ?? 0, totals[.guest]?.strength ?? 0)
    let winner: Player? = host == guest ? nil : host > guest ? .host : .guest
    var points = 0
    if let winner {
      points = 1 + doubled.count + (totals[winner]?.isBlackjack == true ? 1 : 0)
      scores[winner, default: 0] += points
    }
    result = .init(winner: winner, points: points, hands: cards, doubled: doubled)
  }
}
