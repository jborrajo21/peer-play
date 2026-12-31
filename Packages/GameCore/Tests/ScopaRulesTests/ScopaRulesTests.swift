import Foundation
import GameCore
import Testing

@testable import ScopaRules

private typealias Rules = ScopaRules

/// Like "7c 10s": a value from 1 to 10, and coins, cups (u), swords or clubs (b).
private func cards(_ text: String) -> [Card] {
  text.split(separator: " ").map { name in
    let suit: Suit =
      switch name.last {
      case "c": .diamonds
      case "u": .hearts
      case "s": .spades
      default: .clubs
      }
    return Card.italianDeck.first { $0.suit == suit && $0.scopaValue == Int(name.dropLast()) }!
  }
}

/// A round with chosen cards. The host plays next, and has taken all other cards but `deck`.
private func round(
  host: String, guest: String, table: String, deck: String = "", scores: (Int, Int) = (0, 0)
) -> Rules.State {
  var state = Rules.initial(seed: 0, firstPlayer: .host)
  state.deal(Card.italianDeck)
  state.scores = [.host: scores.0, .guest: scores.1]
  state.hands = [.host: cards(host), .guest: cards(guest)]
  state.table = cards(table)
  state.deck = cards(deck)
  let used = Set(state.table + state.deck + state.hands.values.flatMap { $0 })
  state.taken = [.host: Card.italianDeck.filter { !used.contains($0) }, .guest: []]
  return state
}

private func expectRefused(_ move: Rules.Move, by player: Player, in state: Rules.State) {
  var copy = state
  #expect(throws: MoveError.self) { try Rules.apply(move, by: player, to: &copy) }
  #expect(copy == state)
}

@Test("S18-01: the deck has 40 cards, ten values in each suit")
func deck() {
  #expect(Card.italianDeck.count == 40 && Set(Card.italianDeck).count == 40)
  for suit in Suit.allCases {
    let values = Card.italianDeck.filter { $0.suit == suit }.map(\.scopaValue)
    #expect(values.sorted() == Array(1...10))
  }
}

@Test(
  "S18-01: a card takes one of the same value, or else any sum",
  arguments: [
    ("7u", "7c", ["7c"]),
    // With an equal card on the table, a sum is not allowed.
    ("7u", "7c 3s 4s", ["7c"]),
    ("7u", "7c 7s 3s", ["7c", "7s"]),
    ("7u", "3s 4s 1b", ["3s 4s"]),
    ("7u", "3s 4s 1b 6b 5c 2c", ["3s 4s", "1b 6b", "5c 2c", "4s 1b 2c"]),
    ("10u", "1c 2c 3c 4c", ["1c 2c 3c 4c"]),
    ("1u", "2c 3c", []), ("5u", "6c 10c", []), ("9u", "", []),
  ])
func captures(card: String, table: String, expected: [String]) {
  let options = Rules.captures(with: cards(card)[0], from: cards(table))
  #expect(options.count == expected.count)
  #expect(Set(options.map(Set.init)) == Set(expected.map { Set(cards($0)) }))
}

@Test("S18-02: taking is compulsory, and other moves are refused")
func refused() throws {
  let state = round(host: "7u 2u", guest: "5u 6u", table: "3s 4s 10s")
  let seven = cards("7u")[0]
  expectRefused(.play(seven, taking: []), by: .host, in: state)
  expectRefused(.play(seven, taking: cards("3s")), by: .host, in: state)
  expectRefused(.play(seven, taking: cards("3s 4s 10s")), by: .host, in: state)
  expectRefused(.play(seven, taking: cards("3s 4s 4s")), by: .host, in: state)
  expectRefused(.play(cards("2u")[0], taking: cards("3s")), by: .host, in: state)
  expectRefused(.play(cards("5u")[0], taking: []), by: .host, in: state)
  expectRefused(.play(cards("5u")[0], taking: []), by: .guest, in: state)
  expectRefused(.nextRound, by: .host, in: state)
  for move in [Rules.Move.nextRound, .play(seven, taking: [])] {
    expectRefused(move, by: .host, in: Rules.initial(seed: 0, firstPlayer: .host))
  }

  // The order does not matter.
  var next = state
  try Rules.apply(.play(seven, taking: cards("4s 3s")), by: .host, to: &next)
  #expect(next.table == cards("10s") && next.turn == .guest && next.lastTaker == .host)
  #expect(next.lastPlay?.isScopa == false)
  #expect(Set(cards("7u 3s 4s")).isSubset(of: next.taken[.host]!))
  try Rules.apply(.play(cards("5u")[0], taking: []), by: .guest, to: &next)
  #expect(next.table == cards("10s 5u") && next.lastTaker == .host)
}

@Test("S18-02: clearing the table is a scopa, except with the last card")
func scopas() throws {
  var state = round(host: "7u", guest: "5u", table: "3s 4s")
  try Rules.apply(.play(cards("7u")[0], taking: cards("3s 4s")), by: .host, to: &state)
  #expect(state.scopas == [.host: 1, .guest: 0] && state.lastPlay?.isScopa == true)
  try Rules.apply(.play(cards("5u")[0], taking: []), by: .guest, to: &state)
  // The host took last, and gets the five that was left.
  #expect(state.result?[.host]?.cards == 40 && state.table.isEmpty)

  state = round(host: "2u", guest: "5u", table: "3s")
  try Rules.apply(.play(cards("2u")[0], taking: []), by: .host, to: &state)
  try Rules.apply(.play(cards("5u")[0], taking: cards("3s 2u")), by: .guest, to: &state)
  #expect(state.scopas == [.host: 0, .guest: 0] && state.lastPlay?.isScopa == false)
  #expect(state.result?[.guest]?.cards == 3 && Rules.isPossible(state))
}

@Test("S18-02: new hands are dealt when both are empty")
func newHands() throws {
  var state = round(host: "2u", guest: "5u", table: "10s", deck: "1c 2c 3c 4c 5c 6c")
  try Rules.apply(.play(cards("2u")[0], taking: []), by: .host, to: &state)
  #expect(state.hands[.host] == [])
  try Rules.apply(.play(cards("5u")[0], taking: []), by: .guest, to: &state)
  #expect(state.turn == .host && state.deck.isEmpty && state.result == nil)
  #expect(state.hands.values.allSatisfy { $0.count == 3 } && Rules.isPossible(state))
}

@Test("S18-11: the cards of the primiera are the best one of each suit, if there is one")
func primieraCards() {
  for seed in 0..<500 {
    var generator = SplitMix64(seed: UInt64(seed))
    var deck = Card.italianDeck
    generator.shuffle(&deck)
    let taken = Array(deck.prefix(generator.next(below: 41)))
    let best = Rules.primieraCards(in: taken)
    #expect(Set(best.keys) == Set(taken.map(\.suit)))
    for (suit, card) in best {
      #expect(card.suit == suit && taken.contains(card))
      #expect(
        taken.allSatisfy { $0.suit != suit || $0.primieraValue <= card.primieraValue })
    }
    let sum = best.values.map(\.primieraValue).reduce(0, +)
    #expect(Rules.Count(taken, scopas: 0).primiera == (best.count == 4 ? sum : 0))
  }
}

@Test("S18-03: cards, coins, the settebello, the primiera and scopas give the right points")
func counting() {
  func count(_ text: String, _ scopas: Int = 0) -> Rules.Count {
    .init(cards(text), scopas: scopas)
  }
  // 21 + 18 + 16 + 15, whatever else there is.
  #expect(count("7c 6u 1s 5b 2b 10c").primiera == 70)
  #expect(count("4c 3u 2s 10b").primiera == 49)
  // Nothing without all four suits.
  #expect(count("7c 7u 7s").primiera == 0)

  let left = count("7c 7u 7s 7b", 2)
  let right = count("1c 2c 1u 1s 1b")
  #expect(left.hasSettebello && !right.hasSettebello && left.coins == 1 && right.coins == 2)
  #expect(left.points(against: right) == 4)
  #expect(right.points(against: left) == 2)
  // Nobody gets a point for the same.
  let (one, other) = (count("6c 6u 6s 6b"), count("6c 6u 6s 6b"))
  #expect(one.points(against: other) == 0)
}

@Test("S18-03: eleven points win after a round, and a tie goes on")
func ending() throws {
  /// The host takes nearly everything: four points, or three without the settebello.
  func finished(_ scores: (Int, Int), guestHasSettebello: Bool = false) throws -> Rules.State {
    var state = round(host: "2u", guest: "5u", table: "10s", scores: scores)
    if guestHasSettebello {
      state.taken[.host]!.removeAll { $0 == .settebello }
      state.taken[.guest] = [.settebello]
    }
    try Rules.apply(.play(cards("2u")[0], taking: []), by: .host, to: &state)
    #expect(Rules.outcome(of: state) == nil)
    try Rules.apply(.play(cards("5u")[0], taking: []), by: .guest, to: &state)
    return state
  }
  var state = try finished((7, 10))
  #expect(state.scores == [.host: 11, .guest: 10])
  #expect(Rules.outcome(of: state) == .win(.host) && Rules.isPossible(state))
  expectRefused(.nextRound, by: .host, in: state)
  #expect(!Rules.advance(&state, by: .zero) { 1 })

  #expect(try Rules.outcome(of: finished((7, 10), guestHasSettebello: true)) == .win(.guest))
  #expect(try Rules.outcome(of: finished((6, 9))) == nil)
  var tie = try finished((8, 10), guestHasSettebello: true)
  #expect(Rules.outcome(of: tie) == nil)
  for player in Player.allCases { try Rules.apply(.nextRound, by: player, to: &tie) }
  expectRefused(.nextRound, by: .host, in: tie)
  #expect(Rules.advance(&tie, by: .zero) { 1 })
  // The players take turns to start.
  #expect(tie.turn == .guest && tie.result == nil && tie.lastPlay == nil)
  #expect(Rules.isPossible(tie))
}

@Test("S18-04: 10,000 random matches finish, always with all 40 cards")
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
      if Rules.advance(&state, by: .zero, freshSeed: { generator.next() }) {
        #expect(state.table.count { $0.rank == .king } < 3)
        #expect(state.table.count == 4 && state.deck.count == 30)
      }
      if state.result != nil {
        for player in Player.allCases { try Rules.apply(.nextRound, by: player, to: &state) }
      } else {
        let view = Rules.view(of: state, for: state.turn)
        let play = generator.pick(view.plays)
        try Rules.apply(#require(play), by: state.turn, to: &state)
      }
      // Checking every step of every match takes too long.
      if seed.isMultiple(of: 50) || state.result != nil { #expect(Rules.isPossible(state)) }
    }
    if case .win(let player) = Rules.outcome(of: state) { wins[player, default: 0] += 1 }
  }
  #expect(wins.values.reduce(0, +) == 10_000 && wins.values.allSatisfy { $0 > 4_700 })
}

@Test("S18-05: the other hand, the undealt cards and the seed stay hidden")
func leaks() throws {
  var checked = 0
  for seed in 0..<3_000 {
    var generator = SplitMix64(seed: UInt64(seed))
    let seeds = [generator.next(), generator.next()]
    var state = Rules.initial(seed: seeds[0], firstPlayer: .guest)
    _ = Rules.advance(&state, by: .zero) { seeds[1] }
    for _ in 0..<generator.next(below: 36) {
      let plays = Rules.view(of: state, for: state.turn).plays
      try Rules.apply(generator.pick(plays)!, by: state.turn, to: &state)
    }
    // Deal everything again that the guest has not seen.
    var changed = state
    let count = state.hands[.host]!.count
    var hidden = state.deck + state.hands[.host]!
    generator.shuffle(&hidden)
    changed.hands[.host] = Array(hidden.prefix(count))
    changed.deck = Array(hidden.dropFirst(count))
    if changed != state { checked += 1 }
    let view = Rules.view(of: state, for: .guest)
    #expect(view == Rules.view(of: changed, for: .guest))
    for value in try [JSONEncoder().encode(state), JSONEncoder().encode(view)] {
      let text = String(decoding: value, as: UTF8.self)
      #expect(seeds.allSatisfy { !text.contains("\($0)") })
    }
  }
  #expect(checked > 2_000)
}

@Test func damagedResultsAreNotPossible() throws {
  var state = round(host: "2u", guest: "5u", table: "10s")
  try Rules.apply(.play(cards("2u")[0], taking: []), by: .host, to: &state)
  try Rules.apply(.play(cards("5u")[0], taking: []), by: .guest, to: &state)
  #expect(Rules.isPossible(state))
  let count = Rules.Count(state.taken[.host]!, scopas: .max)
  #expect(count.points(against: count) == 1 + 18)
  state.result![.host] = count
  #expect(!Rules.isPossible(state))
}

@Test func aTableThatCannotExistTakesNoTime() {
  let table = [Card](repeating: Card(.ace, of: .clubs), count: 5_000)
  #expect(Rules.captures(with: Card(.king, of: .clubs), from: table).isEmpty)
}

@Test func damagedSavesAreNotPossible() throws {
  var state = Rules.initial(seed: 1, firstPlayer: .host)
  #expect(Rules.isPossible(state))
  var stuck = state
  stuck.ready = [.host]
  #expect(!Rules.isPossible(stuck))
  #expect(Rules.advance(&state, by: .zero) { 1 })
  #expect(Rules.isPossible(state))
  let damages: [(inout Rules.State) -> Void] = [
    { $0.scores[.host] = .max }, { $0.scores = [:] }, { $0.scores[.host] = 11 },
    { $0.round = .max }, { $0.round = 0 },
    { $0.deck = [] }, { $0.deck[0] = $0.deck[1] }, { $0.hands[.guest] = [] },
    { $0.scopas = [:] },
    {
      $0.turn = .guest
      $0.hands[.guest]!.removeLast()
    },
    { $0.ready = [.host, .guest] }, { $0.result = [:] },
    {
      $0.table += $0.hands[.host]!
      $0.hands[.host] = []
    },
  ]
  for (index, damage) in damages.enumerated() {
    var copy = state
    damage(&copy)
    #expect(!Rules.isPossible(copy), "\(index)")
  }
}
