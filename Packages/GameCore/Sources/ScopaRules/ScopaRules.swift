import GameCore

/// Scopa for two: take cards from the table with one of the same value, or with the sum.
public enum ScopaRules: GameRules {
  /// Whoever has this many points after a round wins, unless both have the same.
  public static let pointsToWin = 11
  static let handSize = 3
  /// Nobody plays more cards than this in a round.
  static let mostScopas = 18

  public enum Move: Codable, Equatable, Sendable {
    /// Plays a card. `taking` is empty exactly if it cannot take anything.
    case play(Card, taking: [Card])
    /// Asks for the next round. It is dealt once both players have.
    case nextRound
  }

  public struct Play: Codable, Equatable, Sendable {
    public let player: Player
    public let card: Card
    public let taken: [Card]
    /// Whether it cleared the table, for a point.
    public let isScopa: Bool
  }

  /// What one player has taken in a round.
  public struct Count: Codable, Equatable, Sendable {
    public let cards: Int
    public let coins: Int
    public let hasSettebello: Bool
    /// Zero without a card of each suit.
    public let primiera: Int
    public let scopas: Int

    init(_ taken: [Card], scopas: Int) {
      cards = taken.count
      coins = taken.count(where: \.isCoin)
      hasSettebello = taken.contains(.settebello)
      let best = ScopaRules.primieraCards(in: taken)
      primiera = best.count < 4 ? 0 : best.values.map(\.primieraValue).reduce(0, +)
      self.scopas = scopas
    }

    /// One point for each of the four comparisons that is won, and one for each scopa.
    public func points(against other: Count) -> Int {
      (cards > other.cards ? 1 : 0) + (coins > other.coins ? 1 : 0) + (hasSettebello ? 1 : 0)
        + (primiera > other.primiera ? 1 : 0) + min(scopas, ScopaRules.mostScopas)
    }
  }

  public struct State: Codable, Equatable, Sendable {
    /// Counts from 1. Zero before the first deal.
    var round = 0
    var scores: [Player: Int] = [.host: 0, .guest: 0]
    /// Undealt cards, in random order. No seed is ever kept.
    var deck: [Card] = []
    var hands: [Player: [Card]] = [:]
    var table: [Card] = []
    var taken: [Player: [Card]] = [:]
    var scopas: [Player: Int] = [:]
    var turn: Player
    /// Gets what is left on the table at the end of the round.
    var lastTaker: Player
    var lastPlay: Play?
    var result: [Player: Count]?
    var ready: Set<Player> = [.host, .guest]
    /// Starts the next round.
    var first: Player
  }

  public struct PlayerView: Codable, Equatable, Sendable {
    public let round: Int
    public let scores: [Player: Int]
    public let turn: Player
    public let myHand: [Card]
    public let opponentCardCount: Int
    public let deckCount: Int
    public let table: [Card]
    /// Both players saw these being taken.
    public let taken: [Player: [Card]]
    public let scopas: [Player: Int]
    public let lastPlay: Play?
    /// At the end of a round.
    public let result: [Player: Count]?
    public let isReady: Bool
    public let opponentIsReady: Bool

    /// Every way to play the cards in the hand.
    public var plays: [Move] {
      myHand.flatMap { card -> [Move] in
        let options = ScopaRules.captures(with: card, from: table)
        return options.isEmpty
          ? [.play(card, taking: [])] : options.map { .play(card, taking: $0) }
      }
    }
  }

  /// The best card of each suit that a player has taken. A primiera needs all four.
  public static func primieraCards(in taken: [Card]) -> [Suit: Card] {
    Dictionary(grouping: taken, by: \.suit)
      .compactMapValues { $0.max { $0.primieraValue < $1.primieraValue } }
  }

  /// What a card can take. If there is a card of the same value, sums are not allowed.
  public static func captures(with card: Card, from table: [Card]) -> [[Card]] {
    // Another phone could send any table, and too many sums would take forever.
    guard Set(table).count == table.count else { return [] }
    let same = table.filter { $0.scopaValue == card.scopaValue }
    if !same.isEmpty { return same.map { [$0] } }
    var sums: [[Card]] = []
    func add(_ chosen: [Card], from index: Int, missing: Int) {
      if missing == 0 { return sums.append(chosen) }
      for next in index..<table.count where table[next].scopaValue <= missing {
        add(chosen + [table[next]], from: next + 1, missing: missing - table[next].scopaValue)
      }
    }
    add([], from: 0, missing: card.scopaValue)
    return sums
  }

  public static func initial(seed: UInt64, firstPlayer: Player) -> State {
    // Each round needs its own seed, so even the first one waits for `advance`.
    State(turn: firstPlayer, lastTaker: firstPlayer, first: firstPlayer)
  }

  public static func apply(_ move: Move, by player: Player, to state: inout State) throws {
    guard outcome(of: state) == nil else { throw MoveError.gameOver }
    switch move {
    case .nextRound:
      guard state.result != nil, !state.ready.contains(player) else { throw MoveError.notAllowed }
      state.ready.insert(player)
    case .play(let card, let taking):
      guard state.round > 0, state.result == nil else { throw MoveError.notAllowed }
      guard state.turn == player else { throw MoveError.notYourTurn }
      let options = captures(with: card, from: state.table)
      guard state.hands[player, default: []].contains(card),
        options.isEmpty
          ? taking.isEmpty
          : options.contains(where: { $0.count == taking.count && Set($0) == Set(taking) })
      else { throw MoveError.notAllowed }
      state.play(card, taking: taking, by: player)
    }
  }

  public static func view(of state: State, for player: Player) -> PlayerView {
    PlayerView(
      round: state.round, scores: state.scores, turn: state.turn,
      myHand: state.hands[player] ?? [], opponentCardCount: state.hands[player.other]?.count ?? 0,
      deckCount: state.deck.count, table: state.table, taken: state.taken, scopas: state.scopas,
      lastPlay: state.lastPlay, result: state.result, isReady: state.ready.contains(player),
      opponentIsReady: state.ready.contains(player.other))
  }

  public static func outcome(of state: State) -> Outcome? {
    let (host, guest) = (state.scores[.host, default: 0], state.scores[.guest, default: 0])
    guard max(host, guest) >= pointsToWin, host != guest else { return nil }
    return .win(host > guest ? .host : .guest)
  }

  /// Deals once both players are ready.
  public static func advance(
    _ state: inout State, by elapsed: Duration, freshSeed: () -> UInt64
  ) -> Bool {
    guard state.ready.count == 2, outcome(of: state) == nil else { return false }
    var generator = SplitMix64(seed: freshSeed())
    var cards = Card.italianDeck
    // With three kings on the table nobody could clear it, so the cards are dealt again.
    repeat { generator.shuffle(&cards) } while cards.suffix(4).count { $0.rank == .king } > 2
    state.deal(cards)
    return true
  }

  public static func isPossible(_ state: State) -> Bool {
    let hands = Player.allCases.map { state.hands[$0] ?? [] }
    let taken = Player.allCases.flatMap { state.taken[$0] ?? [] }
    let cards = state.deck + hands.flatMap { $0 } + state.table + taken
    guard (0...1_000_000).contains(state.round),
      Player.allCases.allSatisfy({ (0...1_000_000).contains(state.scores[$0] ?? -1) })
    else { return false }
    guard state.round > 0 else {
      return cards.isEmpty && state.result == nil && state.ready.count == 2
    }
    guard cards.count == 40, Set(cards) == Set(Card.italianDeck),
      Player.allCases.allSatisfy({ (0...mostScopas).contains(state.scopas[$0] ?? -1) })
    else { return false }
    if let result = state.result {
      return taken.count == 40
        && result
          == Dictionary(
            uniqueKeysWithValues: Player.allCases.map {
              ($0, Count(state.taken[$0] ?? [], scopas: state.scopas[$0] ?? 0))
            })
    }
    // Who plays next has as many cards as the other player, or one more.
    let mine = state.hands[state.turn]?.count ?? 0
    let ahead = mine - (state.hands[state.turn.other]?.count ?? 0)
    return outcome(of: state) == nil && state.ready.isEmpty && (1...handSize).contains(mine)
      && (0...1).contains(ahead)
      && state.deck.count.isMultiple(of: 2 * handSize)
  }
}

extension ScopaRules.State {
  /// The last four cards go on the table.
  mutating func deal(_ shuffled: [Card]) {
    round += 1
    deck = shuffled
    table = deck.suffix(4)
    deck.removeLast(4)
    (hands, taken, ready) = ([:], [.host: [], .guest: []], [])
    scopas = [.host: 0, .guest: 0]
    (lastPlay, result) = (nil, nil)
    (turn, lastTaker) = (first, first)
    first = first.other
    dealHands()
  }

  private mutating func dealHands() {
    for player in [turn, turn.other] {
      hands[player] = deck.suffix(ScopaRules.handSize)
      deck.removeLast(ScopaRules.handSize)
    }
  }

  fileprivate mutating func play(_ card: Card, taking: [Card], by player: Player) {
    hands[player, default: []].removeAll { $0 == card }
    let handsAreEmpty = hands.values.allSatisfy(\.isEmpty)
    let isLast = handsAreEmpty && deck.isEmpty
    var isScopa = false
    if taking.isEmpty {
      table.append(card)
    } else {
      table.removeAll(where: taking.contains)
      taken[player, default: []] += taking + [card]
      lastTaker = player
      // The last card of a round takes everything anyway, so it earns nothing.
      isScopa = table.isEmpty && !isLast
      if isScopa { scopas[player, default: 0] += 1 }
    }
    lastPlay = .init(player: player, card: card, taken: taking, isScopa: isScopa)
    turn = player.other
    if isLast { finish() } else if handsAreEmpty { dealHands() }
  }

  private mutating func finish() {
    taken[lastTaker, default: []] += table
    table = []
    let host = ScopaRules.Count(taken[.host] ?? [], scopas: scopas[.host] ?? 0)
    let guest = ScopaRules.Count(taken[.guest] ?? [], scopas: scopas[.guest] ?? 0)
    scores[.host, default: 0] += host.points(against: guest)
    scores[.guest, default: 0] += guest.points(against: host)
    result = [.host: host, .guest: guest]
  }
}
