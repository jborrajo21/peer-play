import Foundation
import GameCore
import Testing

@testable import BlackjackRules

private typealias Rules = BlackjackRules

/// Like "Ah 10s 3c".
private func cards(_ text: String) -> [Card] {
  text.split(separator: " ").map { name in
    let suit = Suit.allCases.first { $0.rawValue.first == name.last }!
    let rank: Rank =
      switch name.dropLast() {
      case "A": .ace
      case "K": .king
      case "Q": .queen
      case "J": .jack
      case let number: Rank(rawValue: Int(number)!)!
      }
    return Card(rank, of: suit)
  }
}

/// A round just dealt, with chosen cards. Those in `next` are drawn after that, in order.
private func round(
  host: String, guest: String, next: String = "", scores: (Int, Int) = (0, 0)
) -> Rules.State {
  var state = Rules.initial(seed: 0, firstPlayer: .host)
  state.scores = [.host: scores.0, .guest: scores.1]
  let (h, g) = (cards(host), cards(guest))
  let first = [h[0], g[0], h[1], g[1]] + cards(next)
  state.deal(Card.deck.filter { !first.contains($0) } + first.reversed())
  return state
}

private func play(_ moves: [(Player, Rules.Move)], on state: inout Rules.State) throws {
  for (player, move) in moves { try Rules.apply(move, by: player, to: &state) }
}

private func expectRefused(_ move: Rules.Move, by player: Player, in state: Rules.State) {
  var copy = state
  #expect(throws: MoveError.self) { try Rules.apply(move, by: player, to: &copy) }
  #expect(copy == state)
}

private func encoded(_ value: some Encodable) throws -> Data {
  let encoder = JSONEncoder()
  encoder.outputFormatting = .sortedKeys
  return try encoder.encode(value)
}

@Test(
  "S17-01: hands are worth what they should be",
  arguments: [
    ("Ah Kd", 21, true, true), ("Ah As", 12, true, false), ("Ah As 9c", 21, true, false),
    ("Ah 5c 10d", 16, false, false), ("Ah 6c", 17, true, false), ("Kh Qd 2c", 22, false, false),
    ("7h 7d 7c", 21, false, false), ("Ah As Ad Ac 7h", 21, true, false),
    ("Jh Qd Ac", 21, false, false), ("9h 10d", 19, false, false),
  ])
func totals(hand: String, total: Int, isSoft: Bool, isBlackjack: Bool) {
  let value = HandTotal(cards(hand))
  #expect(value.total == total && value.isSoft == isSoft && value.isBlackjack == isBlackjack)
  #expect(value.isBust == (total > 21))
}

@Test(
  "S17-02: the right player wins the right number of points",
  arguments: [
    // host, guest, next cards, moves of host and guest, winner, points
    ("10h 9h", "10d 8d", "", "s", "s", Player.host, 1),
    ("10h 8h", "10d 8s", "", "s", "s", nil, 0),
    ("10h 6h", "10d 7d", "10c", "h", "s", .guest, 1),
    ("10h 6h", "10d 6d", "10c 10s", "h", "h", nil, 0),
    ("Ah Kh", "10d 9d", "", "s", "s", .host, 2),
    ("Ah Kh", "Ad Kd", "", "s", "s", nil, 0),
    // A blackjack beats 21 with three cards.
    ("Ah Kh", "7d 7s", "7c", "s", "h", .host, 2),
    ("6h 5h", "10d 9d", "10c", "d", "s", .host, 2),
    ("6h 5h", "10d 9d", "2c", "d", "s", .guest, 2),
    // Both doubled.
    ("6h 5h", "6d 5d", "10c 9c", "d", "d", .host, 3),
    // Doubling gives the winner with a blackjack one more too.
    ("6h 5h", "Ad Kd", "10c", "d", "s", .guest, 3),
  ] as [(String, String, String, String, String, Player?, Int)])
func results(
  host: String, guest: String, next: String, hostMove: String, guestMove: String,
  winner: Player?, points: Int
) throws {
  let moves: [String: Rules.Move] = ["s": .stand, "h": .hit, "d": .double]
  var state = round(host: host, guest: guest, next: next)
  try play([(.host, moves[hostMove]!)], on: &state)
  try play([(.guest, moves[guestMove]!)], on: &state)
  for player in Player.allCases where !state.done.contains(player) {
    try play([(player, .stand)], on: &state)
  }
  let result = try #require(state.result)
  #expect(result.winner == winner && result.points == points)
  #expect(result.hands == state.cards)
  for player in Player.allCases {
    #expect(state.scores[player] == (player == winner ? points : 0))
  }
  #expect(Rules.isPossible(state))
}

@Test("S17-02: moves that are not allowed are refused")
func refused() throws {
  var state = Rules.initial(seed: 0, firstPlayer: .host)
  for move in [Rules.Move.hit, .stand, .double, .nextRound] {
    expectRefused(move, by: .host, in: state)
  }
  state = round(host: "2h 3h", guest: "Ad Kd", next: "4h 10h 9h")
  expectRefused(.nextRound, by: .host, in: state)
  // Nothing can be better than 21.
  expectRefused(.hit, by: .guest, in: state)
  expectRefused(.double, by: .guest, in: state)
  try play([(.host, .hit)], on: &state)
  expectRefused(.double, by: .host, in: state)
  try play([(.host, .hit), (.host, .stand)], on: &state)
  expectRefused(.hit, by: .host, in: state)
  expectRefused(.stand, by: .host, in: state)
  try play([(.guest, .stand)], on: &state)
  expectRefused(.stand, by: .guest, in: state)
  try play([(.guest, .nextRound)], on: &state)
  expectRefused(.nextRound, by: .guest, in: state)
}

@Test("S17-02: the first with seven points wins, and then nothing more happens")
func ending() throws {
  var state = round(host: "10h 9h", guest: "10d 8d", scores: (6, 6))
  try play([(.guest, .stand)], on: &state)
  #expect(Rules.outcome(of: state) == nil)
  try play([(.host, .stand)], on: &state)
  #expect(Rules.outcome(of: state) == .win(.host))
  expectRefused(.nextRound, by: .host, in: state)
  #expect(!Rules.advance(&state, by: .zero) { 1 })
  #expect(Rules.isPossible(state))
}

@Test("S17-03: 10,000 random matches finish, always with one whole deck")
func randomMatches() throws {
  var wins: [Player: Int] = [:]
  for seed in 0..<10_000 {
    var generator = SplitMix64(seed: UInt64(seed))
    var state = Rules.initial(
      seed: generator.next(), firstPlayer: seed.isMultiple(of: 2) ? .host : .guest)
    var steps = 0
    while Rules.outcome(of: state) == nil {
      steps += 1
      try #require(steps < 5_000)
      _ = Rules.advance(&state, by: .zero) { generator.next() }
      let player: Player = generator.next(below: 2) == 0 ? .host : .guest
      let moves: [Rules.Move] = [.hit, .stand, .double, .nextRound]
      let before = state
      do {
        try Rules.apply(moves[generator.next(below: 4)], by: player, to: &state)
      } catch {
        #expect(state == before)
      }
      // Checking every step of every match takes too long.
      if seed.isMultiple(of: 50) || state.result != nil { #expect(Rules.isPossible(state)) }
    }
    if case .win(let player) = Rules.outcome(of: state) { wins[player, default: 0] += 1 }
  }
  #expect(wins.values.reduce(0, +) == 10_000 && wins.values.allSatisfy { $0 > 4_700 })
}

@Test("S17-04: until both are done, a player learns only the first card of the other one")
func leaks() throws {
  var (open, finished) = (0, 0)
  for seed in 0..<3_000 {
    var generator = SplitMix64(seed: UInt64(seed))
    var state = Rules.initial(seed: generator.next(), firstPlayer: .guest)
    _ = Rules.advance(&state, by: .zero) { generator.next() }
    for _ in 0..<generator.next(below: 7) where state.result == nil {
      let player: Player = generator.next(below: 2) == 0 ? .host : .guest
      try? Rules.apply(
        [.hit, .hit, .stand, .double][generator.next(below: 4)], by: player, to: &state)
    }
    // Deal everything again that the guest has not seen, and also another number of cards.
    var changed = state
    let isShown = state.result != nil
    let theirs = state.cards[.host]!
    var hidden = state.deck + (isShown ? [] : theirs.dropFirst())
    generator.shuffle(&hidden)
    if !isShown {
      let count = 1 + generator.next(below: 4)
      changed.cards[.host] = [theirs[0]] + hidden.prefix(count)
      hidden.removeFirst(count)
      changed.doubled.formSymmetricDifference([.host])
    }
    changed.deck = hidden
    #expect(changed != state)
    let view = Rules.view(of: state, for: .guest)
    #expect(try encoded(view) == encoded(Rules.view(of: changed, for: .guest)))
    #expect((view.result != nil) == isShown)
    if isShown { finished += 1 } else { open += 1 }
  }
  #expect(open > 500 && finished > 500)
}

@Test("S17-04: each round takes one fresh seed, which is neither kept nor sent")
func seeds() throws {
  var used: [UInt64] = []
  var generator = SplitMix64(seed: 88)
  let matchSeed: UInt64 = 1_234_567_890_123_456_789
  var state = Rules.initial(seed: matchSeed, firstPlayer: .host)
  var deals = Set<[Card]>()
  for round in 1...20 {
    let dealt = Rules.advance(&state, by: .zero) {
      used.append(generator.next())
      return used.last!
    }
    #expect(dealt && used.count == round)
    #expect(!Rules.advance(&state, by: .seconds(5)) { 0 })
    deals.insert(state.deck)
    for value in try [encoded(state), encoded(Rules.view(of: state, for: .guest))] {
      let text = String(decoding: value, as: UTF8.self)
      #expect(([matchSeed] + used).allSatisfy { !text.contains("\($0)") })
      #expect(!text.localizedCaseInsensitiveContains("seed"))
    }
    state.scores = [.host: 0, .guest: 0]
    for player in Player.allCases { try Rules.apply(.stand, by: player, to: &state) }
    for player in Player.allCases { try Rules.apply(.nextRound, by: player, to: &state) }
  }
  #expect(Set(used).count == 20 && deals.count == 20)
}

@Test func damagedSavesAreNotPossible() throws {
  var state = Rules.initial(seed: 1, firstPlayer: .host)
  #expect(Rules.isPossible(state))
  // Nobody could ask for the first round.
  var stuck = state
  stuck.ready = [.host]
  #expect(!Rules.isPossible(stuck))
  #expect(Rules.advance(&state, by: .zero) { 1 })
  #expect(Rules.isPossible(state))
  let damages: [(inout Rules.State) -> Void] = [
    { $0.scores[.host] = .max }, { $0.scores[.guest] = -1 }, { $0.scores = [:] },
    { $0.scores = [.host: 7, .guest: 7] }, { $0.round = .max }, { $0.deck = [] },
    { $0.cards[.guest] = [] }, { $0.deck[0] = $0.deck[1] }, { $0.done = [.host, .guest] },
    { $0.ready = [.host, .guest] },
  ]
  for damage in damages {
    var copy = state
    damage(&copy)
    #expect(!Rules.isPossible(copy))
  }
}
