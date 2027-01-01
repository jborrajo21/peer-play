import GameCore

/// No-limit Texas Hold'em for two to four. Whoever has all the chips wins.
public enum PokerRules: GameRules {
  public static let startingChips = 1_000
  public static let tableSizes = [2, 3, 4]
  static let handsPerLevel = 10

  public enum Move: Codable, Equatable, Sendable {
    case fold, check, call
    /// Bets or raises, so that the player's bet in this round becomes `to`.
    case raise(to: Int)
    /// Asks for the next hand. It is dealt once everyone with chips has.
    case nextHand
  }

  public struct Result: Codable, Equatable, Sendable {
    public let pot: Int
    /// What each player got from the pot. Several do when it is split, or when somebody was all in
    /// for less than the others.
    public let winnings: [Player: Int]
    /// All hands, also those that were folded.
    public let hands: [Player: [Card]]
    /// The hands that were not folded. Nil if only one was left.
    public let values: [Player: HandValue]?

    /// Nil when several got something.
    public var winner: Player? { winnings.count == 1 ? winnings.keys.first : nil }
  }

  public struct State: Codable, Equatable, Sendable {
    /// Counts from 1. Zero before the first deal.
    var handNumber = 0
    /// In the order around the table, also those without chips.
    let players: [Player]
    var button: Player
    var stacks: [Player: Int]
    /// Undealt cards, in random order. No seed is ever kept.
    var deck: [Card] = []
    /// Only of those who still had chips.
    var cards: [Player: [Card]] = [:]
    var folded: Set<Player> = []
    var board: [Card] = []
    /// Chips from earlier betting rounds of this hand.
    var pot = 0
    /// Who put how much of that in.
    var paid: [Player: Int] = [:]
    var bets: [Player: Int]
    /// Who has acted since the last full bet or raise.
    var acted: Set<Player> = []
    /// The smallest allowed raise.
    var minimumRaise = 0
    /// Nil while no bet is awaited.
    var turn: Player?
    var result: Result?
    var lastMove: Move?
    var lastPlayer: Player?
    var ready: Set<Player>

    init(players: [Player], button: Player) {
      (self.players, self.button) = (players, button)
      stacks = Dictionary(uniqueKeysWithValues: players.map { ($0, startingChips) })
      bets = stacks.mapValues { _ in 0 }
      ready = Set(players)
    }

    var smallBlind: Int { PokerRules.smallBlind(hand: handNumber) }

    /// Who can still win this hand.
    var inHand: [Player] { players.filter { cards[$0] != nil && !folded.contains($0) } }

    /// The bet that everyone has to match.
    var currentBet: Int {
      let highest = bets.values.max() ?? 0
      // A big blind who has fewer chips does not make it cheaper for the others, as long as they
      // play for a side pot.
      let canBet = inHand.count { stacks[$0, default: 0] > 0 }
      return board.isEmpty && cards.count > 2 && canBet > 1 ? max(highest, 2 * smallBlind) : highest
    }
  }

  public struct PlayerView: Codable, Equatable, Sendable {
    public let handNumber: Int
    public let button: Player
    public let smallBlind: Int
    public let stacks: [Player: Int]
    public let bets: [Player: Int]
    public let pot: Int
    public let myCards: [Card]
    /// Who got cards in this hand.
    public let dealt: [Player]
    public let folded: [Player]
    public let board: [Card]
    public let turn: Player?
    /// What this player would add by calling.
    public let toCall: Int
    /// The bets this player may raise to, or nil if raising is not allowed.
    public let raiseLimits: ClosedRange<Int>?
    /// The latest action of this hand.
    public let lastMove: Move?
    public let lastPlayer: Player?
    public let result: Result?
    public let isReady: Bool
  }

  public static func initial(seed: UInt64, firstPlayer: Player) -> State {
    initial(seed: seed, firstPlayer: firstPlayer, players: 2)
  }

  public static func initial(seed: UInt64, firstPlayer: Player, players count: Int) -> State {
    let players = Player.table(of: count)
    // Each deal needs its own seed, so even the first hand waits for `advance`. It moves the
    // button on to the first player.
    return State(players: players, button: players.following(firstPlayer).last ?? firstPlayer)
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
      state.lastPlayer = player
      state.folded.insert(player)
      if state.inHand.count > 1 {
        state.continueBetting(from: state.players.next(after: player))
      } else {
        state.returnUnmatchedChips()
        state.finish()
      }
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
      let raise = total - state.currentBet
      state.bet(total - state.bets[player, default: 0], by: player)
      // An all-in for less than a full raise does not raise the minimum, and whoever has already
      // acted may only call it.
      if raise >= state.minimumRaise { (state.minimumRaise, state.acted) = (raise, []) }
    case .nextHand: return
    }
    (state.lastMove, state.lastPlayer) = (move, player)
    state.acted.insert(player)
    state.continueBetting(from: state.players.next(after: player))
  }

  public static func view(of state: State, for player: Player) -> PlayerView {
    let isActive = state.turn == player && state.result == nil
    return PlayerView(
      handNumber: state.handNumber, button: state.button, smallBlind: state.smallBlind,
      stacks: state.stacks, bets: state.bets, pot: state.pot,
      myCards: state.cards[player] ?? [],
      dealt: state.players.filter { state.cards[$0] != nil },
      folded: state.players.filter(state.folded.contains), board: state.board, turn: state.turn,
      toCall: isActive ? toCall(player, in: state) : 0,
      raiseLimits: isActive ? raiseLimits(player, in: state) : nil,
      lastMove: state.lastMove, lastPlayer: state.lastPlayer, result: state.result,
      isReady: state.ready.contains(player))
  }

  public static func outcome(of state: State) -> Outcome? {
    guard state.result != nil else { return nil }
    let left = state.players.filter { state.stacks[$0, default: 0] > 0 }
    return left.count == 1 ? .win(left[0]) : nil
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
    let chips = Array(state.stacks.values) + Array(state.bets.values) + [state.pot]
    let cards = state.deck + state.cards.values.flatMap { $0 } + state.board
    let isDealt = state.handNumber > 0
    let players = state.players
    let total = players.count * startingChips
    return tableSizes.contains(players.count) && players == Player.table(of: players.count)
      && ([state.button] + [state.turn, state.lastPlayer].compactMap { $0 } + state.ready
        + state.folded + state.cards.keys + state.paid.keys).allSatisfy(players.contains)
      && Set(state.stacks.keys) == Set(players) && Set(state.bets.keys) == Set(players)
      && chips.allSatisfy((0...total).contains) && chips.reduce(0, +) == total
      && state.paid.values.allSatisfy((0...total).contains)
      && state.paid.values.reduce(0, +) == state.pot
      && (0...1_000_000).contains(state.handNumber)
      && (0...100_000_000).contains(state.minimumRaise)
      && (isDealt ? Set(cards).count == 52 && cards.count == 52 : cards.isEmpty)
      && (!isDealt || state.cards.count >= 2)
      && state.cards.values.allSatisfy { $0.count == 2 }
      // Whoever has chips also has cards.
      && (!isDealt || players.allSatisfy { state.cards[$0] != nil || state.stacks[$0] == 0 })
      && [0, 3, 4, 5].contains(state.board.count)
      // Either somebody has to act, or the hand is over.
      && (isDealt
        ? (state.turn == nil) == (state.result != nil) && !state.inHand.isEmpty
          && (state.result != nil || state.ready.isEmpty)
        : state.turn == nil && state.result == nil && state.ready.count == players.count)
      && (state.turn.map { state.inHand.contains($0) && state.stacks[$0, default: 0] > 0 } ?? true)
  }

  private static func toCall(_ player: Player, in state: State) -> Int {
    let missing = state.currentBet - state.bets[player, default: 0]
    return min(missing, state.stacks[player, default: 0])
  }

  /// A raise is at least as large as the one before, or everything the player has.
  private static func raiseLimits(_ player: Player, in state: State) -> ClosedRange<Int>? {
    let current = state.currentBet
    let most = state.bets[player, default: 0] + state.stacks[player, default: 0]
    // Nobody can answer a raise when all others are all in.
    guard state.inHand.contains(where: { $0 != player && state.stacks[$0, default: 0] > 0 }),
      most > current, !state.acted.contains(player)
    else { return nil }
    return min(current + state.minimumRaise, most)...most
  }

  /// The same for each. The first ones get the odd chips.
  static func split(_ pot: Int, among players: [Player]) -> [Player: Int] {
    var shares: [Player: Int] = [:]
    for (index, player) in players.enumerated() {
      shares[player] = pot / players.count + (index < pot % players.count ? 1 : 0)
    }
    return shares
  }

  /// Divides the chips that everyone put in. Nobody can win more from another player than they put
  /// in themselves. `values` has the hands that were not folded, and `order` who gets odd chips.
  static func winnings(
    from paid: [Player: Int], values: [Player: HandValue], order: [Player]
  ) -> [Player: Int] {
    var winnings: [Player: Int] = [:]
    var below = 0
    let levels = Set(values.keys.map { paid[$0, default: 0] }).sorted()
    for level in levels {
      // Folded chips above all levels cannot exist: whoever folds was behind.
      let pot = paid.values.reduce(0) { $0 + min($1, level) - min($1, below) }
      below = level
      let contenders = order.filter { values[$0] != nil && paid[$0, default: 0] >= level }
      let best = contenders.compactMap { values[$0] }.max()
      for (player, share) in split(pot, among: contenders.filter { values[$0] == best })
      where share > 0 {
        winnings[player, default: 0] += share
      }
    }
    return winnings
  }
}

extension PokerRules.State {
  mutating func deal(_ shuffled: [Card]) {
    handNumber += 1
    let hasChips = { (player: Player) in self.stacks[player, default: 0] > 0 }
    // At least two have chips, or the match would be over.
    button = players.following(button).first(where: hasChips) ?? button
    let order = (players.following(button) + [button]).filter(hasChips)
    deck = shuffled
    // One card at a time, starting after the button.
    cards = [:]
    for _ in 0..<2 {
      for player in order { cards[player, default: []] += drawCards(1) }
    }
    (board, pot, paid, folded, acted) = ([], 0, [:], [], [])
    bets = bets.mapValues { _ in 0 }
    (result, lastMove, lastPlayer) = (nil, nil, nil)
    ready = []
    minimumRaise = 2 * smallBlind
    // With only two, the button has the small blind.
    let blinds = order.count == 2 ? [order[1], order[0]] : order
    bet(smallBlind, by: blinds[0])
    bet(2 * smallBlind, by: blinds[1])
    continueBetting(from: players.next(after: blinds[1]))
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
      turn = ([first] + players.following(first)).first(where: mustAct)
      if turn != nil { return }
      returnUnmatchedChips()
      collectBets()
      acted = []
      minimumRaise = 2 * smallBlind
      if board.count >= 5 {
        finish()
      } else {
        (lastMove, lastPlayer) = (nil, nil)
        board += drawCards(board.isEmpty ? 3 : 1)
        first = players.next(after: button)
      }
    }
  }

  private func mustAct(_ player: Player) -> Bool {
    guard inHand.contains(player), stacks[player, default: 0] > 0 else { return false }
    let canOthers = inHand.contains { $0 != player && stacks[$0, default: 0] > 0 }
    return bets[player, default: 0] < currentBet || (!acted.contains(player) && canOthers)
  }

  /// Gives back the part of the highest bet that nobody else matched.
  fileprivate mutating func returnUnmatchedChips() {
    let highest = bets.sorted { $0.value > $1.value }
    guard highest.count > 1 else { return }
    let matched = highest[1].value
    stacks[highest[0].key, default: 0] += highest[0].value - matched
    bets[highest[0].key] = matched
  }

  private mutating func collectBets() {
    for (player, bet) in bets where bet > 0 {
      pot += bet
      paid[player, default: 0] += bet
      bets[player] = 0
    }
  }

  /// Pays the pot and shows all hands. They decide, unless only one is left.
  fileprivate mutating func finish() {
    collectBets()
    turn = nil
    let left = inHand
    var (winnings, values): ([Player: Int], [Player: HandValue]?) = ([:], nil)
    if left.count == 1 {
      winnings = [left[0]: pot]
    } else {
      let shown = Dictionary(
        uniqueKeysWithValues: left.map { ($0, HandValue(best: cards[$0, default: []] + board)) })
      values = shown
      winnings = PokerRules.winnings(
        from: paid, values: shown, order: players.following(button) + [button])
    }
    for (player, share) in winnings { stacks[player, default: 0] += share }
    result = PokerRules.Result(pot: pot, winnings: winnings, hands: cards, values: values)
    (pot, paid) = (0, [:])
    // Whoever has no chips left does not have to ask for the next hand.
    ready = Set(players.filter { stacks[$0] == 0 })
  }

  private mutating func drawCards(_ count: Int) -> [Card] {
    let drawn = Array(deck.suffix(count).reversed())
    deck.removeLast(drawn.count)
    return drawn
  }
}
