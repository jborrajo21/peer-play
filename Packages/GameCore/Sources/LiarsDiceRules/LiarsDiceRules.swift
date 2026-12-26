import GameCore

public enum LiarsDiceRules: GameRules {
  public static let startingDice = 5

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

  /// What a call showed. Both hands are public from then on.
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
    var turn: Player
    var round = 1
    /// Set when a round has ended, until both players are ready for the next.
    var reveal: Reveal?
    var ready: Set<Player> = []
  }

  public enum Move: Codable, Equatable, Sendable {
    case bid(Bid)
    case callLiar
    /// Rolls for the next round, once both players have asked.
    case nextRound
  }

  public struct PlayerView: Codable, Equatable, Sendable {
    public let myDice: [Int]
    public let opponentDiceCount: Int
    public let bid: Bid?
    public let turn: Player
    public let round: Int
    public let reveal: Reveal?
    public let isReady: Bool
    public let opponentIsReady: Bool

    public var totalDice: Int { myDice.count + opponentDiceCount }
  }

  public static func initial(seed: UInt64, firstPlayer: Player) -> State {
    var state = State(generator: SplitMix64(seed: seed), dice: [:], turn: firstPlayer)
    state.roll(counts: [.host: startingDice, .guest: startingDice])
    return state
  }

  public static func isLegal(_ bid: Bid, after current: Bid?, totalDice: Int) -> Bool {
    (1...6).contains(bid.face) && (1...max(1, totalDice)).contains(bid.count)
      && (current.map(bid.beats) ?? true)
  }

  public static func apply(_ move: Move, by player: Player, to state: inout State) throws {
    guard outcome(of: state) == nil else { throw MoveError.gameOver }
    if case .nextRound = move {
      guard let reveal = state.reveal, !state.ready.contains(player) else {
        throw MoveError.notAllowed
      }
      state.ready.insert(player)
      if state.ready.count == 2 { state.startRound(after: reveal) }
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
      state.turn = player.other
    case .callLiar:
      guard let bid = state.bid else { throw MoveError.notAllowed }
      let actual = state.dice.values.joined().filter { $0 == bid.face }.count
      state.reveal = Reveal(
        bid: bid, bidder: player.other, hands: state.dice, actualCount: actual,
        loser: actual >= bid.count ? player : player.other)
    case .nextRound: break
    }
  }

  public static func view(of state: State, for player: Player) -> PlayerView {
    PlayerView(
      myDice: state.dice[player] ?? [],
      opponentDiceCount: state.dice[player.other]?.count ?? 0,
      bid: state.bid, turn: state.turn, round: state.round, reveal: state.reveal,
      isReady: state.ready.contains(player), opponentIsReady: state.ready.contains(player.other))
  }

  /// The match ends as soon as a player's last die is lost.
  public static func outcome(of state: State) -> Outcome? {
    guard let reveal = state.reveal, (reveal.hands[reveal.loser]?.count ?? 0) <= 1 else {
      return nil
    }
    return .win(reveal.loser.other)
  }
}

extension LiarsDiceRules.State {
  var totalDice: Int { dice.values.reduce(0) { $0 + $1.count } }

  mutating func roll(counts: [Player: Int]) {
    // In a fixed order, because dictionary order changes between launches.
    for player in Player.allCases {
      dice[player] = (0..<(counts[player] ?? 0)).map { _ in generator.next(below: 6) + 1 }.sorted()
    }
  }

  mutating func startRound(after reveal: LiarsDiceRules.Reveal) {
    var counts = dice.mapValues(\.count)
    counts[reveal.loser, default: 1] -= 1
    self.reveal = nil
    ready = []
    bid = nil
    round &+= 1
    turn = reveal.loser
    roll(counts: counts)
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
    try values.require((1...2 * LiarsDiceRules.startingDice).contains(count), .count)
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
    turn = try values.decode(Player.self, forKey: .turn)
    round = try values.decode(Int.self, forKey: .round)
    reveal = try values.decodeIfPresent(LiarsDiceRules.Reveal.self, forKey: .reveal)
    ready = try values.decode(Set<Player>.self, forKey: .ready)
    try values.require(dice.values.allSatisfy(isHand), .dice)
  }
}

extension LiarsDiceRules.PlayerView {
  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    myDice = try values.decode([Int].self, forKey: .myDice)
    opponentDiceCount = try values.decode(Int.self, forKey: .opponentDiceCount)
    bid = try values.decodeIfPresent(LiarsDiceRules.Bid.self, forKey: .bid)
    turn = try values.decode(Player.self, forKey: .turn)
    round = try values.decode(Int.self, forKey: .round)
    reveal = try values.decodeIfPresent(LiarsDiceRules.Reveal.self, forKey: .reveal)
    isReady = try values.decode(Bool.self, forKey: .isReady)
    opponentIsReady = try values.decode(Bool.self, forKey: .opponentIsReady)
    try values.require(isHand(myDice), .myDice)
    try values.require(
      (0...LiarsDiceRules.startingDice).contains(opponentDiceCount), .opponentDiceCount)
  }
}
