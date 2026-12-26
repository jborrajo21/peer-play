import Foundation
import GameCore
import Testing

@testable import CrazyEightsRules

private typealias Rules = CrazyEightsRules

private func state(
  host: [Card], guest: [Card], top: Card, suit: Suit? = nil, drawPile: [Card] = [],
  below: [Card] = []
) -> Rules.State {
  Rules.State(
    generator: SplitMix64(seed: 3), hands: [.host: host, .guest: guest], drawPile: drawPile,
    discards: below + [top], suit: suit ?? top.suit, turn: .host)
}

private func encoded(_ view: Rules.PlayerView) throws -> Data {
  let encoder = JSONEncoder()
  encoder.outputFormatting = .sortedKeys
  return try encoder.encode(view)
}

private func expectRefused(_ move: Rules.Move, by player: Player, in state: Rules.State) {
  var copy = state
  #expect(throws: MoveError.self) { try Rules.apply(move, by: player, to: &copy) }
  #expect(copy == state)
}

private func cards(in state: Rules.State) -> [Card] {
  state.hands.values.flatMap { $0 } + state.drawPile + state.discards
}

/// Any allowed move, including drawing when a card could be played.
private func randomMove(in state: Rules.State, _ generator: inout SplitMix64) -> Rules.Move {
  let view = Rules.view(of: state, for: state.turn)
  var moves: [Rules.Move] = view.myHand
    .filter { Rules.isPlayable($0, on: view.topCard, suit: view.suit) }
    .map { card in
      .play(
        card, suit: card.rank == .eight ? Suit.allCases[generator.next(below: 4)] : nil)
    }
  if view.canDraw { moves.append(.draw) }
  if view.canPass { moves.append(.pass) }
  return moves[generator.next(below: moves.count)]
}

@Test("S7-01: every card is legal or not against every top card and suit")
func legality() throws {
  let spare = Card(.two, of: .clubs)
  var legal = 0
  for top in Card.deck {
    // Only an eight can leave another suit to follow.
    for suit in top.rank == .eight ? Suit.allCases : [top.suit] {
      for card in Card.deck where card != top {
        let state = state(host: [card, spare], guest: [spare], top: top, suit: suit)
        let move = Rules.Move.play(card, suit: card.rank == .eight ? .hearts : nil)
        if card.rank == .eight || card.suit == suit || card.rank == top.rank {
          var copy = state
          try Rules.apply(move, by: .host, to: &copy)
          #expect(copy.discards.last == card && copy.turn == .guest)
          legal += 1
        } else {
          expectRefused(move, by: .host, in: state)
        }
      }
    }
  }
  // 48 plain tops allow 12 of their suit, 3 of their rank and the other 3 eights. With an eight
  // on top, its own suit allows 12 more cards and the 3 eights; another suit has one card more,
  // but that card is an eight already counted.
  #expect(legal == 48 * 18 + 4 * 4 * 15)
}

@Test("S7-02: an eight needs a suit, and other cards refuse one")
func eights() throws {
  let eight = Card(.eight, of: .clubs)
  let heart = Card(.five, of: .hearts)
  var state = state(host: [eight, heart], guest: [heart, eight], top: Card(.two, of: .hearts))
  expectRefused(.play(eight, suit: nil), by: .host, in: state)
  expectRefused(.play(heart, suit: .spades), by: .host, in: state)
  try Rules.apply(.play(eight, suit: .spades), by: .host, to: &state)
  #expect(state.suit == .spades)
  expectRefused(.play(heart, suit: nil), by: .guest, in: state)
  expectRefused(.play(Card(.ace, of: .spades), suit: nil), by: .guest, in: state)  // not held
}

@Test("S7-03: drawing, passing and refilling follow the rules")
func drawing() throws {
  let (a, b, c) = (Card(.two, of: .clubs), Card(.three, of: .clubs), Card(.four, of: .clubs))
  let top = Card(.king, of: .hearts)
  let hand = [Card(.five, of: .spades)]

  var state = state(host: hand, guest: hand, top: top, drawPile: [a, b])
  expectRefused(.pass, by: .host, in: state)
  expectRefused(.draw, by: .guest, in: state)
  try Rules.apply(.draw, by: .host, to: &state)
  #expect(state.hands[.host] == hand + [b] && state.turn == .host)
  expectRefused(.draw, by: .host, in: state)
  try Rules.apply(.pass, by: .host, to: &state)
  #expect(state.turn == .guest && !state.hasDrawn)

  var refill = CrazyEightsRulesTests.state(
    host: hand, guest: hand, top: top, below: [a, b, c])
  expectRefused(.pass, by: .host, in: refill)
  try Rules.apply(.draw, by: .host, to: &refill)
  #expect(refill.discards == [top])
  #expect(Set(refill.drawPile + refill.hands[.host]!) == Set([a, b, c] + hand))

  // The players saw the discards, so without a shuffle they would know every card to come.
  let below = Suit.allCases.flatMap { suit in [Rank.two, .three, .four].map { Card($0, of: suit) } }
  var shuffled = CrazyEightsRulesTests.state(host: hand, guest: hand, top: top, below: below)
  try Rules.apply(.draw, by: .host, to: &shuffled)
  let order = shuffled.drawPile + [shuffled.hands[.host]!.last!]
  #expect(
    Set(order) == Set(below) && order.map(\.rank.rawValue) == [3, 2, 3, 4, 4, 2, 3, 2, 4, 3, 4, 2])

  // A pass after drawing the last card is not a stuck one.
  var lastCard = CrazyEightsRulesTests.state(host: hand, guest: hand, top: top, drawPile: [a])
  try Rules.apply(.draw, by: .host, to: &lastCard)
  try Rules.apply(.pass, by: .host, to: &lastCard)
  let view = Rules.view(of: lastCard, for: .guest)
  #expect(!view.canDraw && view.canPass)
  try Rules.apply(.pass, by: .guest, to: &lastCard)
  #expect(Rules.outcome(of: lastCard) == nil)

  // With nothing left to draw, both players passing ends the match.
  for (guest, outcome) in [(hand + [a], Outcome.win(.host)), (hand, .draw)] {
    var stuck = CrazyEightsRulesTests.state(host: hand, guest: guest, top: top)
    expectRefused(.draw, by: .host, in: stuck)
    try Rules.apply(.pass, by: .host, to: &stuck)
    #expect(Rules.outcome(of: stuck) == nil)
    try Rules.apply(.pass, by: .guest, to: &stuck)
    #expect(Rules.outcome(of: stuck) == outcome)
    expectRefused(.pass, by: .host, in: stuck)
  }

  // Playing in between starts the count again.
  var playing = CrazyEightsRulesTests.state(
    host: hand + [a], guest: [Card(.six, of: .hearts), b, c], top: top)
  try Rules.apply(.pass, by: .host, to: &playing)
  try Rules.apply(.play(Card(.six, of: .hearts), suit: nil), by: .guest, to: &playing)
  #expect(playing.stuckPasses == 0)

  // An empty hand wins at once.
  var last = CrazyEightsRulesTests.state(host: [Card(.six, of: .hearts)], guest: hand, top: top)
  try Rules.apply(.play(Card(.six, of: .hearts), suit: nil), by: .host, to: &last)
  #expect(Rules.outcome(of: last) == .win(.host))
}

@Test("S7-04: 10,000 random games finish with every card accounted for")
func randomGames() throws {
  let deck = Set(Card.deck)
  #expect(deck.count == 52)
  var refills = 0
  for seed in 0..<10_000 {
    var generator = SplitMix64(seed: UInt64(seed))
    var state = Rules.initial(
      seed: generator.next(), firstPlayer: seed.isMultiple(of: 2) ? .host : .guest)
    #expect(state.discards.last?.rank != .eight)
    #expect(state.hands.values.allSatisfy { $0.count == 7 })
    var moves = 0
    while Rules.outcome(of: state) == nil {
      let discards = state.discards.count
      try Rules.apply(randomMove(in: state, &generator), by: state.turn, to: &state)
      if state.discards.count < discards { refills += 1 }
      let all = cards(in: state)
      if all.count != 52 || Set(all) != deck {
        Issue.record("cards were lost or duplicated in game \(seed)")
        return
      }
      moves += 1
      try #require(moves < 10_000)
    }
  }
  #expect(refills > 100)

  // The same seed deals the same cards on every launch.
  #expect(
    Rules.initial(seed: 42, firstPlayer: .host).hands[.host]?.map(\.rank.rawValue)
      == [13, 4, 10, 13, 10, 12, 11])
}

@Test("S7-05: leak test, the guest learns only the host's card count")
func leaks() throws {
  for seed in 0..<1_000 {
    var generator = SplitMix64(seed: UInt64(seed))
    var state = Rules.initial(seed: generator.next(), firstPlayer: .host)
    for _ in 0..<generator.next(below: 60) where Rules.outcome(of: state) == nil {
      try Rules.apply(randomMove(in: state, &generator), by: state.turn, to: &state)
    }
    // Deal every card the guest has not seen again.
    var changed = state
    var hidden = state.hands[.host]! + state.drawPile
    generator.shuffle(&hidden)
    changed.hands[.host] = Array(hidden.prefix(state.hands[.host]!.count))
    changed.drawPile = Array(hidden.dropFirst(state.hands[.host]!.count))
    changed.generator = SplitMix64(seed: generator.next())
    #expect(changed != state)
    #expect(
      try encoded(Rules.view(of: state, for: .guest))
        == encoded(Rules.view(of: changed, for: .guest)))
  }
}
