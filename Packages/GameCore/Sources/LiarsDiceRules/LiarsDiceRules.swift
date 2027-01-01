import GameCore

public enum LiarsDiceRules: GameRules {
  public static let startingDice = 5
  public static let tableSizes = [2, 3, 4]

  public struct Bid: Codable, Equatable, Hashable, Sendable {
    public let count: Int
    public let face: Int

    public init(count: Int, face: Int) {
      self.count = count
      self.face = face
    }

    /// More dice, or as many dice with a higher face.
    public func beats(_ other: Bid) -> Bool {
      count > other.count || (count == other.count && face > other.face)
    }
  }

  /// What a call showed. All hands are public from then on.
  public struct Reveal: Codable, Equatable, Sendable {
    public let bid: Bid
    public let bidder: Player
    public let hands: [Player: [Int]]
    public let actualCount: Int
    /// The player who lost a die.
    public let loser: Player
  }

  public struct State: Codable, Equatable, Sendable {
    /// Decides future rolls, so it must never reach the guest.
    var generator: SplitMix64
    var dice: [Player: [Int]]
    var bid: Bid?
    var bidder: Player?
    var turn: Player
    var round = 1
    /// Set when a round has ended, until everyone who still has dice is ready for the next.
    var reveal: Reveal?
    var ready: Set<Player> = []
  }

  public enum Move: Codable, Equatable, Sendable {
    case bid(Bid)
    case callLiar
    /// Rolls for the next round, once everyone who still has dice has asked.
    case nextRound
  }

  public struct PlayerView: Codable, Equatable, Sendable {
    public let myDice: [Int]
    /// Everyone's number of dice. Zero for a player who is out.
    public let diceCounts: [Player: Int]
    public let bid: Bid?
    public let bidder: Player?
    public let turn: Player
    public let round: Int
    public let reveal: Reveal?
    public let isReady: Bool

    public var totalDice: Int { diceCounts.values.reduce(0, +) }
  }

  public static func initial(seed: UInt64, firstPlayer: Player) -> State {
    initial(seed: seed, firstPlayer: firstPlayer, players: 2)
  }

  public static func initial(seed: UInt64, firstPlayer: Player, players: Int) -> State {
    var state = State(generator: SplitMix64(seed: seed), dice: [:], turn: firstPlayer)
    state.roll(
      counts: Dictionary(uniqueKeysWithValues: Player.table(of: players).map { ($0, startingDice) })
    )
    return state
  }

  public static func isLegal(_ bid: Bid, after current: Bid?, totalDice: Int) -> Bool {
    (1...6).contains(bid.face) && (1...max(1, totalDice)).contains(bid.count)
      && (current.map(bid.beats) ?? true)
  }

  public static func apply(_ move: Move, by player: Player, to state: inout State) throws {
    guard outcome(of: state) == nil else { throw MoveError.gameOver }
    if case .nextRound = move {
      guard let reveal = state.reveal, !state.ready.contains(player),
        state.countsAfter(reveal)[player, default: 0] > 0
      else {
        throw MoveError.notAllowed
      }
      state.ready.insert(player)
      if state.ready.count == state.countsAfter(reveal).count(where: { $0.value > 0 }) {
        state.startRound(after: reveal)
      }
      return
    }
    guard state.reveal == nil else { throw MoveError.notAllowed }
    guard state.turn == player else { throw MoveError.notYourTurn }
    switch move {
    case .bid(let bid):
      guard isLegal(bid, after: state.bid, totalDice: state.totalDice) else {
        throw MoveError.notAllowed
      }
      state.bid = bid
      state.bidder = player
      state.turn = state.active.next(after: player)
    case .callLiar:
      guard let bid = state.bid, let bidder = state.bidder else { throw MoveError.notAllowed }
      let actual = state.dice.values.joined().filter { $0 == bid.face }.count
      state.reveal = Reveal(
        bid: bid, bidder: bidder, hands: state.dice, actualCount: actual,
        loser: actual >= bid.count ? player : bidder)
    case .nextRound: break
    }
  }

  public static func view(of state: State, for player: Player) -> PlayerView {
    PlayerView(
      myDice: state.dice[player] ?? [],
      diceCounts: state.dice.mapValues(\.count),
      bid: state.bid, bidder: state.bidder, turn: state.turn, round: state.round,
      reveal: state.reveal,
      isReady: state.ready.contains(player))
  }

  /// The match ends as soon as only one player has dice left.
  public static func outcome(of state: State) -> Outcome? {
    guard let reveal = state.reveal else { return nil }
    let left = state.countsAfter(reveal).filter { $0.value > 0 }
    return left.count == 1 ? left.first.map { .win($0.key) } : nil
  }
}

extension LiarsDiceRules.State {
  var totalDice: Int { dice.values.reduce(0) { $0 + $1.count } }

  /// Those who still have dice, in the order of their turns.
  var active: [Player] { Player.allCases.filter { dice[$0]?.isEmpty == false } }

  /// Everyone's number of dice once the loser of a round has given one away.
  func countsAfter(_ reveal: LiarsDiceRules.Reveal) -> [Player: Int] {
    var counts = dice.mapValues(\.count)
    counts[reveal.loser] = max(0, counts[reveal.loser, default: 0] - 1)
    return counts
  }

  mutating func roll(counts: [Player: Int]) {
    // In a fixed order, because dictionary order changes between launches.
    for player in Player.allCases where counts[player] != nil {
      dice[player] = (0..<counts[player, default: 0]).map { _ in generator.next(below: 6) + 1 }
        .sorted()
    }
  }

  mutating func startRound(after reveal: LiarsDiceRules.Reveal) {
    let counts = countsAfter(reveal)
    self.reveal = nil
    ready = []
    bid = nil
    bidder = nil
    round &+= 1
    roll(counts: counts)
    // Whoever lost a die begins, or the next player if it was the last one.
    turn =
      active.contains(reveal.loser)
      ? reveal.loser
      : Player.allCases.following(reveal.loser).first(where: active.contains) ?? turn
  }
}

// MARK: Decoding

// Bids, dice and counts can come from the other phone or from a damaged save. Decoding refuses
// impossible ones, so that the rest of the code need not check.

extension KeyedDecodingContainer {
  fileprivate func require(_ isValid: Bool, _ key: Key) throws {
    guard isValid else {
      throw DecodingError.dataCorruptedError(
        forKey: key, in: self, debugDescription: "Not possible in liar's dice")
    }
  }
}

private func isHand(_ dice: [Int]) -> Bool {
  dice.count <= LiarsDiceRules.startingDice && dice.allSatisfy((1...6).contains)
}

extension LiarsDiceRules.Bid {
  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    count = try values.decode(Int.self, forKey: .count)
    face = try values.decode(Int.self, forKey: .face)
    try values.require(
      (1...Player.allCases.count * LiarsDiceRules.startingDice).contains(count), .count)
    try values.require((1...6).contains(face), .face)
  }
}

extension LiarsDiceRules.Reveal {
  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    bid = try values.decode(LiarsDiceRules.Bid.self, forKey: .bid)
    bidder = try values.decode(Player.self, forKey: .bidder)
    hands = try values.decode([Player: [Int]].self, forKey: .hands)
    actualCount = try values.decode(Int.self, forKey: .actualCount)
    loser = try values.decode(Player.self, forKey: .loser)
    try values.require(hands.values.allSatisfy(isHand), .hands)
  }
}

extension LiarsDiceRules.State {
  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    generator = try values.decode(SplitMix64.self, forKey: .generator)
    dice = try values.decode([Player: [Int]].self, forKey: .dice)
    bid = try values.decodeIfPresent(LiarsDiceRules.Bid.self, forKey: .bid)
    bidder = try values.decodeIfPresent(Player.self, forKey: .bidder)
    turn = try values.decode(Player.self, forKey: .turn)
    round = try values.decode(Int.self, forKey: .round)
    reveal = try values.decodeIfPresent(LiarsDiceRules.Reveal.self, forKey: .reveal)
    ready = try values.decode(Set<Player>.self, forKey: .ready)
    try values.require(
      dice.values.allSatisfy(isHand)
        && LiarsDiceRules.tableSizes.contains { Set(Player.table(of: $0)) == Set(dice.keys) },
      .dice)
    try values.require((bid == nil) == (bidder == nil), .bidder)
    let named = [turn] + [bidder, reveal?.loser].compactMap { $0 } + ready
    try values.require(
      named.allSatisfy { dice[$0] != nil } && (reveal != nil || dice[turn]?.isEmpty == false), .turn
    )
  }
}

extension LiarsDiceRules.PlayerView {
  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    myDice = try values.decode([Int].self, forKey: .myDice)
    diceCounts = try values.decode([Player: Int].self, forKey: .diceCounts)
    bid = try values.decodeIfPresent(LiarsDiceRules.Bid.self, forKey: .bid)
    bidder = try values.decodeIfPresent(Player.self, forKey: .bidder)
    turn = try values.decode(Player.self, forKey: .turn)
    round = try values.decode(Int.self, forKey: .round)
    reveal = try values.decodeIfPresent(LiarsDiceRules.Reveal.self, forKey: .reveal)
    isReady = try values.decode(Bool.self, forKey: .isReady)
    try values.require(isHand(myDice), .myDice)
    try values.require(
      diceCounts.values.allSatisfy((0...LiarsDiceRules.startingDice).contains), .diceCounts)
  }
}
