import GameCore
import Testing

@testable import ConnectFourRules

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
  var state = ConnectFourRules.initial(seed: generator.next(), firstPlayer: starts)
  for _ in 0..<20000 {
    if let outcome = ConnectFourRules.outcome(of: state) {
      return outcome == .win(.host) ? 1 : outcome == .draw ? 0.5 : 0
    }
    var hasMoved = ConnectFourRules.advance(&state, by: .zero) { generator.next() }
    for (player, level) in [(Player.host, first), (.guest, second)]
    where ConnectFourRules.outcome(of: state) == nil {
      let view = ConnectFourRules.view(of: state, for: player)
      guard
        let move = ConnectFourRules.computerMove(
          in: view, for: player, difficulty: level, using: &generator)
      else { continue }
      do { try ConnectFourRules.apply(move, by: player, to: &state) } catch {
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

@Test("S19-04: the computer only makes allowed moves, and harder levels win more")
func levels() async {
  let games = 100
  let medium = await points(.medium, .easy, games: games)
  let hard = await points(.hard, .medium, games: games)
  #expect(medium / Double(games) > 0.7, "medium against easy: \(medium)")
  #expect(hard / Double(games) > 0.8, "hard against medium: \(hard)")
}

@Test("S19-04: medium and hard win at once if they can, and otherwise stop the other player")
func lookingAhead() throws {
  for difficulty in [Difficulty.medium, .hard] {
    for seed in 0..<10 {
      func answer(to columns: [Int]) throws -> Int? {
        var state = ConnectFourRules.initial(seed: 0, firstPlayer: .host)
        for column in columns {
          try ConnectFourRules.apply(.init(column: column), by: state.turn, to: &state)
        }
        var generator = SplitMix64(seed: UInt64(seed))
        return ConnectFourRules.computerMove(
          in: ConnectFourRules.view(of: state, for: state.turn), for: state.turn,
          difficulty: difficulty, using: &generator)?.column
      }
      // Both have three in a column. The one to move wins.
      #expect(try answer(to: [0, 6, 0, 6, 0, 6]) == 0)
      // Only the other player has three.
      #expect(try answer(to: [0, 6, 0, 6, 0]) == 0)
      // Two in the middle of an empty row become three with both ends open.
      #expect([1, 4].contains(try answer(to: [2, 2, 3]) ?? -1))
      // The game is over.
      #expect(try answer(to: [0, 6, 0, 6, 0, 6, 0]) == nil)
    }
  }
}

@Test("S19-04: the computer never looks at more positions than allowed")
func limit() {
  let grid = ConnectFourRules.initial(seed: 0, firstPlayer: .host).grid
  var search = ConnectFourSearch(limit: 5_000)
  let best = search.best(
    of: grid.openColumns, in: ConnectFourPosition(grid, turn: .host), depth: 42)
  #expect((0..<7).contains(best))
  #expect((1...5_001).contains(search.count))
}
