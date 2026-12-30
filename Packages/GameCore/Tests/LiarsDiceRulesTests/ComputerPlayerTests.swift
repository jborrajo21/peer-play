import GameCore
import Testing

@testable import LiarsDiceRules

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
  var state = LiarsDiceRules.initial(seed: generator.next(), firstPlayer: starts)
  for _ in 0..<1000 {
    if let outcome = LiarsDiceRules.outcome(of: state) {
      return outcome == .win(.host) ? 1 : outcome == .draw ? 0.5 : 0
    }
    var hasMoved = LiarsDiceRules.advance(&state, by: .zero) { generator.next() }
    for (player, level) in [(Player.host, first), (.guest, second)]
    where LiarsDiceRules.outcome(of: state) == nil {
      let view = LiarsDiceRules.view(of: state, for: player)
      guard
        let move = LiarsDiceRules.computerMove(
          in: view, for: player, difficulty: level, using: &generator)
      else { continue }
      do { try LiarsDiceRules.apply(move, by: player, to: &state) } catch {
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

@Test(
  "S15-01 S15-02: in LiarsDice, the computer only makes allowed moves, and harder levels win more")
func levels() async {
  let games = 1000
  let medium = await points(.medium, .easy, games: games)
  let hard = await points(.hard, .medium, games: games)
  #expect(medium / Double(games) > 0.9, "medium against easy: \(medium)")
  #expect(hard / Double(games) > 0.6, "hard against medium: \(hard)")
}

@Test("S15-01: the computer knows how likely a bid is")
func chances() {
  #expect(LiarsDiceRules.chance(of: 0, dice: 5) == 1)
  #expect(LiarsDiceRules.chance(of: 3, dice: 2) == 0)
  #expect(abs(LiarsDiceRules.chance(of: 1, dice: 2) - 11.0 / 36) < 1e-9)
}
