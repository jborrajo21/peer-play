import GameCore

public enum CrazyEightsRules: GameRules {
  static let handSize = 7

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
    public let opponentCardCount: Int
    public let topCard: Card
    /// The suit to follow. Differs from the top card's after an eight.
    public let suit: Suit
    public let drawPileCount: Int
    public let turn: Player
    /// Whether the player whose turn it is has drawn.
    public let hasDrawn: Bool
    public let canDraw: Bool
    public let canPass: Bool
    /// The other player's latest action, or this player's.
    public let lastAction: Action?
  }

  public static func initial(seed: UInt64, firstPlayer: Player) -> State {
    var generator = SplitMix64(seed: seed)
    var deck = Card.shuffledDeck(using: &generator)
    // An eight cannot start the discards, because nobody has named a suit.
    while deck[deck.count - 2 * handSize - 1].rank == .eight { generator.shuffle(&deck) }
    let first = Array(deck.suffix(handSize))
    let second = Array(deck.dropLast(handSize).suffix(handSize))
    deck.removeLast(2 * handSize)
    let top = deck.removeLast()
    return State(
      generator: generator, hands: [firstPlayer: first, firstPlayer.other: second],
      drawPile: deck, discards: [top], suit: top.suit, turn: firstPlayer)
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
  }

  public static func view(of state: State, for player: Player) -> PlayerView {
    let isActive = state.turn == player && outcome(of: state) == nil
    return PlayerView(
      myHand: state.hands[player] ?? [],
      opponentCardCount: state.hands[player.other]?.count ?? 0,
      topCard: state.discards.last ?? Card(.two, of: state.suit), suit: state.suit,
      drawPileCount: state.drawPile.count, turn: state.turn, hasDrawn: state.hasDrawn,
      canDraw: isActive && !state.hasDrawn && state.canDrawAny,
      canPass: isActive && canPass(in: state), lastAction: state.lastAction)
  }

  public static func outcome(of state: State) -> Outcome? {
    let counts = state.hands.mapValues(\.count)
    guard let host = counts[.host], let guest = counts[.guest] else { return nil }
    let isOver = host == 0 || guest == 0 || state.stuckPasses >= 2
    guard isOver else { return nil }
    return host == guest ? .draw : .win(host < guest ? .host : .guest)
  }

  private static func canPass(in state: State) -> Bool { state.hasDrawn || !state.canDrawAny }
}

extension CrazyEightsRules.State {
  fileprivate mutating func endTurn() {
    turn = turn.other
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
