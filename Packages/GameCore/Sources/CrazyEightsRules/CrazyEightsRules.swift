import GameCore

public enum CrazyEightsRules: GameRules {
  public static let tableSizes = [2, 3, 4]

  /// Fewer cards for more players, so that a good part of the deck is left to draw.
  static func handSize(for players: Int) -> Int { players == 2 ? 7 : 5 }

  public enum Action: Codable, Equatable, Sendable {
    case played(Card)
    case drew, passed
  }

  public struct State: Codable, Equatable, Sendable {
    /// Decides future shuffles, so it must never reach the guest.
    var generator: SplitMix64
    var hands: [Player: [Card]] = [:]
    /// The next card to draw is last.
    var drawPile: [Card]
    /// The top card is last.
    var discards: [Card] = []
    var suit: Suit
    var turn: Player
    var hasDrawn = false
    /// Passes in a row by players who could not draw.
    var stuckPasses = 0
    var lastAction: Action?
    /// Whose action that was.
    var lastPlayer: Player?

    /// In the order of their turns.
    var players: [Player] { Player.allCases.filter { hands[$0] != nil } }

    /// Whether any card is left to draw, counting discards that would be shuffled back in.
    var canDrawAny: Bool { !drawPile.isEmpty || discards.count > 1 }
  }

  public enum Move: Codable, Equatable, Sendable {
    /// `suit` is needed for an eight, and only then.
    case play(Card, suit: Suit?)
    case draw, pass
  }

  public struct PlayerView: Codable, Equatable, Sendable {
    public let myHand: [Card]
    public let cardCounts: [Player: Int]
    public let topCard: Card
    /// The suit to follow. Differs from the top card's after an eight.
    public let suit: Suit
    public let drawPileCount: Int
    public let turn: Player
    /// Whether the player whose turn it is has drawn.
    public let hasDrawn: Bool
    public let canDraw: Bool
    public let canPass: Bool
    /// The latest action of anyone.
    public let lastAction: Action?
    public let lastPlayer: Player?
  }

  public static func initial(seed: UInt64, firstPlayer: Player) -> State {
    initial(seed: seed, firstPlayer: firstPlayer, players: 2)
  }

  public static func initial(seed: UInt64, firstPlayer: Player, players count: Int) -> State {
    let players = Player.table(of: count)
    let handSize = handSize(for: count)
    var generator = SplitMix64(seed: seed)
    var deck = Card.shuffledDeck(using: &generator)
    // An eight cannot start the discards, because nobody has named a suit.
    while deck[deck.count - count * handSize - 1].rank == .eight { generator.shuffle(&deck) }
    var hands: [Player: [Card]] = [:]
    for player in [firstPlayer] + players.following(firstPlayer) {
      hands[player] = deck.suffix(handSize)
      deck.removeLast(handSize)
    }
    let top = deck.removeLast()
    return State(
      generator: generator, hands: hands, drawPile: deck, discards: [top], suit: top.suit,
      turn: firstPlayer)
  }

  public static func isPlayable(_ card: Card, on top: Card, suit: Suit) -> Bool {
    card.rank == .eight || card.suit == suit || card.rank == top.rank
  }

  public static func apply(_ move: Move, by player: Player, to state: inout State) throws {
    guard outcome(of: state) == nil else { throw MoveError.gameOver }
    guard state.turn == player else { throw MoveError.notYourTurn }
    switch move {
    case .play(let card, let suit):
      guard let index = state.hands[player]?.firstIndex(of: card), let top = state.discards.last,
        isPlayable(card, on: top, suit: state.suit), (card.rank == .eight) == (suit != nil)
      else { throw MoveError.notAllowed }
      state.hands[player]?.remove(at: index)
      state.discards.append(card)
      state.suit = suit ?? card.suit
      state.stuckPasses = 0
      state.lastAction = .played(card)
      state.endTurn()
    case .draw:
      guard !state.hasDrawn, let card = state.drawCard() else { throw MoveError.notAllowed }
      state.hands[player, default: []].append(card)
      state.hasDrawn = true
      state.stuckPasses = 0
      state.lastAction = .drew
    case .pass:
      guard canPass(in: state) else { throw MoveError.notAllowed }
      state.stuckPasses = state.hasDrawn ? 0 : state.stuckPasses + 1
      state.lastAction = .passed
      state.endTurn()
    }
    state.lastPlayer = player
  }

  public static func view(of state: State, for player: Player) -> PlayerView {
    let isActive = state.turn == player && outcome(of: state) == nil
    return PlayerView(
      myHand: state.hands[player] ?? [],
      cardCounts: state.hands.mapValues(\.count),
      topCard: state.discards.last ?? Card(.two, of: state.suit), suit: state.suit,
      drawPileCount: state.drawPile.count, turn: state.turn, hasDrawn: state.hasDrawn,
      canDraw: isActive && !state.hasDrawn && state.canDrawAny,
      canPass: isActive && canPass(in: state), lastAction: state.lastAction,
      lastPlayer: state.lastPlayer)
  }

  public static func outcome(of state: State) -> Outcome? {
    let players = state.players
    let counts = state.hands.mapValues(\.count)
    guard let fewest = counts.values.min(),
      fewest == 0 || state.stuckPasses >= players.count
    else { return nil }
    let best = players.filter { counts[$0] == fewest }
    if best.count == 1 { return .win(best[0]) }
    return best.count == players.count ? .draw : .winners(best)
  }

  public static func isPossible(_ state: State) -> Bool {
    let players = state.players
    let cards = state.hands.values.flatMap { $0 } + state.drawPile + state.discards
    return tableSizes.contains(players.count) && players == Player.table(of: players.count)
      && players.contains(state.turn) && (state.lastPlayer.map(players.contains) ?? true)
      && cards.count == 52 && Set(cards).count == 52 && !state.discards.isEmpty
      && (0...players.count).contains(state.stuckPasses)
      && (state.stuckPasses == 0 || !state.canDrawAny)
      && state.discards.last.map { $0.rank == .eight || $0.suit == state.suit } == true
  }

  private static func canPass(in state: State) -> Bool { state.hasDrawn || !state.canDrawAny }
}

extension CrazyEightsRules.State {
  fileprivate mutating func endTurn() {
    turn = players.next(after: turn)
    hasDrawn = false
  }

  /// Shuffles the discards back in when the pile is empty, leaving the top one.
  fileprivate mutating func drawCard() -> Card? {
    if drawPile.isEmpty, let top = discards.popLast() {
      drawPile = discards
      discards = [top]
      generator.shuffle(&drawPile)
    }
    return drawPile.popLast()
  }
}
