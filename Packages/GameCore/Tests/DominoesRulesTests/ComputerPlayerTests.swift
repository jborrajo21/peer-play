import GameCore
import Testing

@testable import DominoesRules

/// Plays whole games between two levels. Returns how many points the first one made, with half
/// a point for a draw. Every move has to be allowed.
private func points(
  _ first: Difficulty, _ second: Difficulty, games: Int, seed: UInt64 = 1
) async -> Double {
  await withTaskGroup(of: Double.self) { group in
    for game in 0..<games {
      group.addTask { play(first, second, seed: seed &* 1_000 &+ UInt64(game)) }
    }
    return await group.reduce(0, +)
  }
}

private func play(_ first: Difficulty, _ second: Difficulty, seed: UInt64) -> Double {
  var generator = SplitMix64(seed: seed)
  let starts: Player = seed.isMultiple(of: 2) ? .host : .guest
  var state = DominoesRules.initial(seed: generator.next(), firstPlayer: starts)
  for _ in 0..<20000 {
    if let outcome = DominoesRules.outcome(of: state) {
      return outcome == .win(.host) ? 1 : outcome == .draw ? 0.5 : 0
    }
    var hasMoved = DominoesRules.advance(&state, by: .zero) { generator.next() }
    for (player, level) in [(Player.host, first), (.guest, second)]
    where DominoesRules.outcome(of: state) == nil {
      let view = DominoesRules.view(of: state, for: player)
      guard
        let move = DominoesRules.computerMove(
          in: view, for: player, difficulty: level, using: &generator)
      else { continue }
      do { try DominoesRules.apply(move, by: player, to: &state) } catch {
        Issue.record("\(level) played \(move), which is not allowed: \(error)")
        return 0
      }
      hasMoved = true
    }
    guard hasMoved else {
      Issue.record("Nobody moved")
      return 0
    }
  }
  Issue.record("The game did not end")
  return 0
}

@Test("S21-06: the computer only makes allowed moves, and harder levels win more")
func levels() async {
  let medium = await points(.medium, .easy, games: 2_000)
  let hard = await points(.hard, .medium, games: 300)
  #expect(medium / 2_000 > 0.6, "medium against easy: \(medium)")
  #expect(hard / 300 > 0.65, "hard against medium: \(hard)")
}

@Test("S21-06: hard remembers what the other player could not play")
func remembering() throws {
  func tile(_ a: Int, _ b: Int) -> DominoesRules.Tile { .init(a, b) }
  var state = DominoesRules.initial(seed: 0, firstPlayer: .guest)
  state.deal(DominoesRules.Tile.all)
  state.hands = [.host: [tile(1, 2), tile(3, 3), tile(0, 5)], .guest: [tile(4, 4), tile(2, 6)]]
  let known = Set(state.hands.values.flatMap { $0 } + [tile(1, 5)])
  // The next one drawn fits.
  state.pile = DominoesRules.Tile.all.filter { !known.contains($0) && $0 != tile(1, 6) }
  state.pile.append(tile(1, 6))
  state.row.add(tile(1, 5), at: .right)
  state.steps = [.init(player: .host, action: .played(tile(1, 5), at: .right))]
  try DominoesRules.apply(.draw, by: .guest, to: &state)
  try DominoesRules.apply(.play(tile(1, 6), at: .left), by: .guest, to: &state)

  let view = DominoesRules.view(of: state, for: .host)
  let hidden = DominoesRules.Hidden(view, .host)
  #expect(hidden.missing == [1, 5])
  #expect(hidden.unknown.count == state.pile.count + 2)
  var generator = SplitMix64(seed: 1)
  for _ in 0..<100 {
    let sample = hidden.sample(using: &generator)
    #expect(sample.hands[.guest]?.count == 2)
    #expect(sample.hands[.guest]?.contains { $0.has(1) || $0.has(5) } == false)
    #expect(DominoesRules.view(of: sample, for: .host).myHand == view.myHand)
    #expect(Set(sample.pile + sample.hands.values.flatMap { $0 }).count == 27 - 1)
  }
}
