import GameCore
import Testing

@testable import DominoesRules

private func view(
  hand: [DominoesRules.Tile], row: [DominoesRules.Tile]
) -> DominoesRules.PlayerView {
  var state = DominoesRules.initial(seed: 0, firstPlayer: .host)
  state.deal(DominoesRules.Tile.all)
  state.hands[.host] = hand
  for tile in row { state.row.add(tile, at: .right) }
  return DominoesRules.view(of: state, for: .host)
}

@Test("S21-08: a domino with one place is played at once, and one with two waits for an end")
func choosing() {
  func t(_ a: Int, _ b: Int) -> DominoesRules.Tile { .init(a, b) }
  let two = view(hand: [t(1, 4), t(1, 6), t(4, 5), t(2, 2)], row: [t(1, 3), t(3, 4)])
  var choice = DominoesChoice()
  #expect(choice.tapTable(.left, in: two) == nil)
  #expect(choice.tapHand(t(1, 6), in: two) == .play(t(1, 6), at: .left))
  #expect(choice.tapHand(t(4, 5), in: two) == .play(t(4, 5), at: .right))
  #expect(choice.tapHand(t(2, 2), in: two) == nil && choice.tile == nil)
  #expect(choice.tapHand(t(0, 1), in: two) == nil && choice.tile == nil)  // not in the hand
  #expect(choice.tapHand(t(1, 4), in: two) == nil && choice.tile == t(1, 4))
  // One that fits nowhere changes nothing, and a second tap takes it back.
  #expect(choice.tapHand(t(2, 2), in: two) == nil && choice.tile == t(1, 4))
  #expect(choice.tapHand(t(1, 4), in: two) == nil && choice.tile == nil)
  _ = choice.tapHand(t(1, 4), in: two)
  #expect(choice.tapTable(.left, in: two) == .play(t(1, 4), at: .left) && choice.tile == nil)

  // The first domino, and one for two equal ends, need no question.
  #expect(choice.tapHand(t(2, 2), in: view(hand: [t(2, 2)], row: [])) == .play(t(2, 2), at: .right))
  let same = view(hand: [t(1, 6)], row: [t(1, 3), t(3, 1)])
  #expect(same.row.ends(for: t(1, 6)).count == 2)
  #expect(choice.tapHand(t(1, 6), in: same) != nil && choice.tile == nil)
}

@Test("S21-08: random taps only ever give allowed moves, and can give all of them")
func randomTaps() throws {
  var generator = SplitMix64(seed: 8)
  for seed in 0..<300 {
    var state = DominoesRules.initial(seed: 0, firstPlayer: .host)
    _ = DominoesRules.advance(&state, by: .zero) { UInt64(seed) }
    while state.result == nil {
      let player = state.turn
      let view = DominoesRules.view(of: state, for: player)
      guard !view.plays.isEmpty else {
        try DominoesRules.apply(view.pileCount > 0 ? .draw : .pass, by: player, to: &state)
        continue
      }
      for play in view.plays {
        guard case .play(let tile, let end) = play else { continue }
        var choice = DominoesChoice()
        let move = choice.tapHand(tile, in: view) ?? choice.tapTable(end, in: view)
        // Equal ends give the same row, seen from the other side.
        if view.row.number(at: .left) != view.row.number(at: .right) { #expect(move == play) }
        #expect(move != nil)
      }
      var choice = DominoesChoice()
      var move: DominoesRules.Move?
      while move == nil {
        move =
          generator.chance(0.7)
          ? choice.tapHand(generator.pick(DominoesRules.Tile.all)!, in: view)
          : choice.tapTable(generator.pick(DominoesRules.End.allCases)!, in: view)
      }
      try DominoesRules.apply(try #require(move), by: player, to: &state)
    }
  }
}
