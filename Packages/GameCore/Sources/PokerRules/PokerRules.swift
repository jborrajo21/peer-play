import GameCore

/// Heads-up no-limit Texas Hold'em.
public enum PokerRules: GameRules {
  public static let startingChips = 1_000
  static let handsPerLevel = 10

  public enum Move: Codable, Equatable, Sendable {
    case fold, check, call
    /// Bets or raises, so that the player's bet in this round becomes `to`.
    case raise(to: Int)
    /// Asks for the next hand. It is dealt once both players have.
    case nextHand
  }

  public struct Result: Codable, Equatable, Sendable {
    /// Nil when the pot is split.
    public let winner: Player?
    public let pot: Int
    /// Both hands after a showdown, and nil after a fold.
    public let hands: [Player: [Card]]?
    public let values: [Player: HandValue]?
  }

  public struct State: Codable, Equatable, Sendable {
    /// Counts from 1. Zero before the first deal.
    var handNumber = 0
    var button: Player
    var stacks: [Player: Int] = [.host: startingChips, .guest: startingChips]
    /// Undealt cards, in random order. No seed is ever kept.
    var deck: [Card] = []
    var cards: [Player: [Card]] = [:]
    var board: [Card] = []
    /// Chips from earlier betting rounds of this hand.
    var pot = 0
    var bets: [Player: Int] = [.host: 0, .guest: 0]
    /// Who has acted since the last bet or raise.
    var acted: Set<Player> = []
    /// The smallest allowed raise.
    var minimumRaise = 0
    /// Nil while no bet is awaited.
    var turn: Player?
    var result: Result?
    var lastMove: Move?
    var ready: Set<Player> = [.host, .guest]

    var smallBlind: Int { PokerRules.smallBlind(hand: handNumber) }
  }

  public struct PlayerView: Codable, Equatable, Sendable {
    public let handNumber: Int
    public let button: Player
    public let smallBlind: Int
    public let stacks: [Player: Int]
    public let bets: [Player: Int]
    public let pot: Int
    public let myCards: [Card]
    public let board: [Card]
    public let turn: Player?
    /// What this player would add by calling.
    public let toCall: Int
    /// The bets this player may raise to, or nil if raising is not allowed.
    public let raiseLimits: ClosedRange<Int>?
    /// The latest action of this hand.
    public let lastMove: Move?
    public let result: Result?
    public let isReady: Bool
    public let opponentIsReady: Bool
  }

  public static func initial(seed: UInt64, firstPlayer: Player) -> State {
    // Each deal needs its own seed, so even the first hand waits for `advance`.
    State(button: firstPlayer.other)
  }

  /// Blinds double every ten hands.
  public static func smallBlind(hand: Int) -> Int {
    10 << min(max(0, hand - 1) / handsPerLevel, 20)
  }

  public static func apply(_ move: Move, by player: Player, to state: inout State) throws {
    guard outcome(of: state) == nil else { throw MoveError.gameOver }
    if move == .nextHand {
      guard state.result != nil, !state.ready.contains(player) else { throw MoveError.notAllowed }
      state.ready.insert(player)
      return
    }
    guard state.result == nil, let turn = state.turn else { throw MoveError.notAllowed }
    guard turn == player else { throw MoveError.notYourTurn }
    let toCall = toCall(player, in: state)
    switch move {
    case .fold:
      guard toCall > 0 else { throw MoveError.notAllowed }
      state.lastMove = move
      state.returnUnmatchedChips()
      state.finish(winner: player.other, showsHands: false)
      return
    case .check:
      guard toCall == 0 else { throw MoveError.notAllowed }
    case .call:
      guard toCall > 0 else { throw MoveError.notAllowed }
      state.bet(toCall, by: player)
    case .raise(let total):
      guard let limits = raiseLimits(player, in: state), limits.contains(total) else {
        throw MoveError.notAllowed
      }
      let raise = total - state.bets[player.other, default: 0]
      // An all-in for less than a full raise does not raise the minimum.
      state.minimumRaise = max(state.minimumRaise, raise)
      state.bet(total - state.bets[player, default: 0], by: player)
      state.acted = []
    case .nextHand: return
    }
    state.lastMove = move
    state.acted.insert(player)
    state.continueBetting(from: player.other)
  }

  public static func view(of state: State, for player: Player) -> PlayerView {
    let isActive = state.turn == player && state.result == nil
    return PlayerView(
      handNumber: state.handNumber, button: state.button, smallBlind: state.smallBlind,
      stacks: state.stacks, bets: state.bets, pot: state.pot,
      myCards: state.cards[player] ?? [], board: state.board, turn: state.turn,
      toCall: isActive ? toCall(player, in: state) : 0,
      raiseLimits: isActive ? raiseLimits(player, in: state) : nil,
      lastMove: state.lastMove, result: state.result, isReady: state.ready.contains(player),
      opponentIsReady: state.ready.contains(player.other))
  }

  public static func outcome(of state: State) -> Outcome? {
    guard state.result != nil else { return nil }
    return Player.allCases.first { state.stacks[$0] == 0 }.map { .win($0.other) }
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
    let chips = Array(state.stacks.values) + Array(state.bets.values) + [state.pot]
    let cards = state.deck + state.cards.values.flatMap { $0 } + state.board
    let isDealt = state.handNumber > 0
    return chips.allSatisfy((0...2 * startingChips).contains)
      && chips.reduce(0, +) == 2 * startingChips
      && (0...1_000_000).contains(state.handNumber)
      && (0...100_000_000).contains(state.minimumRaise)
      && (isDealt ? Set(cards).count == 52 && cards.count == 52 : cards.isEmpty)
      && (!isDealt || Player.allCases.allSatisfy { state.cards[$0]?.count == 2 })
      && [0, 3, 4, 5].contains(state.board.count)
  }

  private static func toCall(_ player: Player, in state: State) -> Int {
    let missing = state.bets[player.other, default: 0] - state.bets[player, default: 0]
    return min(max(0, missing), state.stacks[player, default: 0])
  }

  /// A raise is at least as large as the one before, or everything the player has.
  private static func raiseLimits(_ player: Player, in state: State) -> ClosedRange<Int>? {
    let current = state.bets[player.other, default: 0]
    let most = state.bets[player, default: 0] + state.stacks[player, default: 0]
    // Nobody can answer a raise against a player who is all in.
    guard state.stacks[player.other, default: 0] > 0, most > current else { return nil }
    return min(current + state.minimumRaise, most)...most
  }

  /// Half each. An odd chip goes to the player without the button.
  static func split(_ pot: Int, button: Player) -> [Player: Int] {
    [button: pot / 2, button.other: pot - pot / 2]
  }
}

extension PokerRules.State {
  mutating func deal(_ shuffled: [Card]) {
    handNumber += 1
    button = button.other
    deck = shuffled
    // One card at a time, starting with the player without the button.
    cards = [:]
    for _ in 0..<2 {
      for player in [button.other, button] { cards[player, default: []] += drawCards(1) }
    }
    (board, pot, bets, acted) = ([], 0, [.host: 0, .guest: 0], [])
    (result, lastMove, ready) = (nil, nil, [])
    minimumRaise = 2 * smallBlind
    bet(smallBlind, by: button)
    bet(2 * smallBlind, by: button.other)
    continueBetting(from: button)
  }

  /// Bets the amount, or everything if the player has less.
  fileprivate mutating func bet(_ amount: Int, by player: Player) {
    let amount = min(amount, stacks[player, default: 0])
    stacks[player, default: 0] -= amount
    bets[player, default: 0] += amount
  }

  /// Asks the next player who has a decision to make. If nobody has, deals on.
  fileprivate mutating func continueBetting(from first: Player) {
    var first = first
    while result == nil {
      turn = [first, first.other].first(where: mustAct)
      if turn != nil { return }
      returnUnmatchedChips()
      pot += bets.values.reduce(0, +)
      (bets, acted) = ([.host: 0, .guest: 0], [])
      minimumRaise = 2 * smallBlind
      if board.count >= 5 {
        finish(winner: nil, showsHands: true)
      } else {
        lastMove = nil
        board += drawCards(board.isEmpty ? 3 : 1)
        first = button.other
      }
    }
  }

  private func mustAct(_ player: Player) -> Bool {
    guard stacks[player, default: 0] > 0 else { return false }
    let isBehind = bets[player, default: 0] < bets[player.other, default: 0]
    return isBehind || (!acted.contains(player) && stacks[player.other, default: 0] > 0)
  }

  /// Gives back the part of a bet that the other player did not match.
  fileprivate mutating func returnUnmatchedChips() {
    let matched = bets.values.min() ?? 0
    for (player, bet) in bets {
      stacks[player, default: 0] += bet - matched
      bets[player] = matched
    }
  }

  /// Pays the pot. Without a winner, the hands decide.
  fileprivate mutating func finish(winner: Player?, showsHands: Bool) {
    pot += bets.values.reduce(0, +)
    bets = [.host: 0, .guest: 0]
    turn = nil
    var winner = winner
    var values: [Player: HandValue]?
    if showsHands {
      let host = HandValue(best: cards[.host, default: []] + board)
      let guest = HandValue(best: cards[.guest, default: []] + board)
      values = [.host: host, .guest: guest]
      winner = host == guest ? nil : host > guest ? .host : .guest
    }
    let shares = winner.map { [$0: pot] } ?? PokerRules.split(pot, button: button)
    for (player, share) in shares { stacks[player, default: 0] += share }
    result = PokerRules.Result(
      winner: winner, pot: pot, hands: showsHands ? cards : nil, values: values)
    pot = 0
  }

  private mutating func drawCards(_ count: Int) -> [Card] {
    let drawn = Array(deck.suffix(count).reversed())
    deck.removeLast(drawn.count)
    return drawn
  }
}
