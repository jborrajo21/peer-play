import GameCore
import Testing

@testable import ScopaRules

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
  var state = ScopaRules.initial(seed: generator.next(), firstPlayer: starts)
  for _ in 0..<20000 {
    if let outcome = ScopaRules.outcome(of: state) {
      return outcome == .win(.host) ? 1 : outcome == .draw ? 0.5 : 0
    }
    var hasMoved = ScopaRules.advance(&state, by: .zero) { generator.next() }
    for (player, level) in [(Player.host, first), (.guest, second)]
    where ScopaRules.outcome(of: state) == nil {
      let view = ScopaRules.view(of: state, for: player)
      guard
        let move = ScopaRules.computerMove(
          in: view, for: player, difficulty: level, using: &generator)
      else { continue }
      do { try ScopaRules.apply(move, by: player, to: &state) } catch {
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

@Test("S18-06: the computer only makes allowed moves, and harder levels win more")
func levels() async {
  let games = 10_000
  let medium = await points(.medium, .easy, games: games)
  let hard = await points(.hard, .medium, games: games)
  #expect(medium / Double(games) > 0.65, "medium against easy: \(medium)")
  #expect(hard / Double(games) > 0.6, "hard against medium: \(hard)")
}

@Test("S18-06: hard does not leave a scopa for the other player")
func caution() {
  func card(_ rank: Rank, _ suit: Suit) -> Card { Card(rank, of: suit) }
  var state = ScopaRules.initial(seed: 0, firstPlayer: .host)
  state.deal(Card.italianDeck)
  // After the two, any five clears the table. After the king, nothing does.
  state.table = [card(.three, .clubs)]
  state.hands[.host] = [card(.two, .clubs), card(.king, .clubs)]
  state.taken = [.host: [], .guest: []]
  for seed in 0..<20 {
    var generator = SplitMix64(seed: UInt64(seed))
    let move = ScopaRules.computerMove(
      in: ScopaRules.view(of: state, for: .host), for: .host, difficulty: .hard,
      using: &generator)
    #expect(move == .play(card(.king, .clubs), taking: []))
  }
}
