import GameCore
import Testing

@testable import CrazyEightsRules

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
  var state = CrazyEightsRules.initial(seed: generator.next(), firstPlayer: starts)
  for _ in 0..<5000 {
    if let outcome = CrazyEightsRules.outcome(of: state) {
      return outcome == .win(.host) ? 1 : outcome == .draw ? 0.5 : 0
    }
    var hasMoved = CrazyEightsRules.advance(&state, by: .zero) { generator.next() }
    for (player, level) in [(Player.host, first), (.guest, second)]
    where CrazyEightsRules.outcome(of: state) == nil {
      let view = CrazyEightsRules.view(of: state, for: player)
      guard
        let move = CrazyEightsRules.computerMove(
          in: view, for: player, difficulty: level, using: &generator)
      else { continue }
      do { try CrazyEightsRules.apply(move, by: player, to: &state) } catch {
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
  "S15-01 S15-02: in CrazyEights, the computer only makes allowed moves, and harder levels win more"
)
func levels() async {
  let games = 4000
  let medium = await points(.medium, .easy, games: games)
  let hard = await points(.hard, .medium, games: games)
  #expect(medium / Double(games) > 0.7, "medium against easy: \(medium)")
  #expect(hard / Double(games) > 0.52, "hard against medium: \(hard)")
}
