import GameCore
import Testing

@testable import ScopaRules

private func card(_ rank: Rank, _ suit: Suit = .clubs) -> Card { Card(rank, of: suit) }

private func view(hand: [Card], table: [Card]) -> ScopaRules.PlayerView {
  var state = ScopaRules.initial(seed: 0, firstPlayer: .host)
  state.deal(Card.italianDeck)
  state.hands[.host] = hand
  state.table = table
  return ScopaRules.view(of: state, for: .host)
}

@Test("S18-10: a card takes what is tapped, once that is allowed")
func choosing() {
  let seven = card(.seven, .hearts)
  let table = [card(.three), card(.four), card(.five), card(.two), card(.king)]
  let view = view(hand: [seven, card(.ace, .hearts)], table: table)
  var choice = ScopaChoice()
  #expect(choice.tapHand(seven, in: view) == nil && choice.card == seven)
  // Neither the king nor the table itself does anything.
  #expect(choice.tapTable(card(.king), in: view) == nil && choice.taking.isEmpty)
  #expect(choice.tapTable(nil, in: view) == nil && choice.card == seven)
  #expect(choice.tapTable(card(.three), in: view) == nil && choice.taking == [card(.three)])
  // Three and five are too much, so this starts again with the five.
  #expect(choice.tapTable(card(.five), in: view) == nil && choice.taking == [card(.five)])
  #expect(
    choice.tapTable(card(.two), in: view) == .play(seven, taking: [card(.five), card(.two)]))
  #expect(choice == ScopaChoice())
}

@Test("S18-10: the table can come first, and taps can be taken back")
func tableFirst() {
  let seven = card(.seven, .hearts)
  let view = view(hand: [seven, card(.jack, .hearts)], table: [card(.three), card(.four)])
  var choice = ScopaChoice()
  #expect(choice.tapTable(card(.four), in: view) == nil && choice.taking == [card(.four)])
  #expect(choice.tapTable(card(.four), in: view) == nil && choice.taking.isEmpty)
  #expect(choice.tapTable(card(.four), in: view) == nil)
  #expect(choice.tapTable(card(.three), in: view) == nil && choice.taking.count == 2)
  // The jack takes nothing, so what was chosen is given up.
  #expect(choice.tapHand(card(.jack, .hearts), in: view) == nil && choice.taking.isEmpty)
  #expect(choice.tapHand(card(.jack, .hearts), in: view) == nil && choice == ScopaChoice())
  #expect(choice.tapTable(card(.four), in: view) == nil)
  #expect(choice.tapTable(card(.three), in: view) == nil)
  #expect(
    choice.tapHand(seven, in: view) == .play(seven, taking: [card(.four), card(.three)]))
}

@Test("S18-10: a card that takes nothing is put on the table with a tap on it")
func putting() {
  let jack = card(.jack, .hearts)
  for table in [[card(.three)], []] {
    let view = view(hand: [jack], table: table)
    var choice = ScopaChoice()
    #expect(choice.tapTable(nil, in: view) == nil)
    #expect(choice.tapHand(jack, in: view) == nil)
    #expect(choice.tapTable(table.first, in: view) == .play(jack, taking: []))
  }
}

@Test("S18-10: 200,000 random taps only ever make allowed moves, and can make every one")
func randomTaps() throws {
  var generator = SplitMix64(seed: 18)
  var state = ScopaRules.initial(seed: 1, firstPlayer: .host)
  var choice = ScopaChoice()
  var moves = 0
  for _ in 0..<200_000 {
    if ScopaRules.outcome(of: state) != nil {
      state = ScopaRules.initial(seed: 1, firstPlayer: .host)
    }
    _ = ScopaRules.advance(&state, by: .zero) { generator.next() }
    if state.result != nil {
      for player in Player.allCases { try ScopaRules.apply(.nextRound, by: player, to: &state) }
      continue
    }
    let view = ScopaRules.view(of: state, for: state.turn)
    for case .play(let card, let taking) in view.plays where moves.isMultiple(of: 50) {
      var direct = ScopaChoice()
      var move = direct.tapHand(card, in: view)
      for next in taking { move = direct.tapTable(next, in: view) }
      if taking.isEmpty { move = direct.tapTable(nil, in: view) }
      #expect(move == .play(card, taking: taking))
    }
    let move =
      generator.next(below: 2) == 0
      ? choice.tapHand(generator.pick(view.myHand)!, in: view)
      : choice.tapTable(generator.pick(view.table), in: view)
    if let move {
      try ScopaRules.apply(move, by: state.turn, to: &state)
      moves += 1
      #expect(choice == ScopaChoice())
    }
  }
  #expect(moves > 20_000)
}
