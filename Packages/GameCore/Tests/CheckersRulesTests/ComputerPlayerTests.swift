import GameCore
import Testing

@testable import CheckersRules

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
  var state = CheckersRules.initial(seed: generator.next(), firstPlayer: starts)
  for _ in 0..<400 {
    if let outcome = CheckersRules.outcome(of: state) {
      return outcome == .win(.host) ? 1 : outcome == .draw ? 0.5 : 0
    }
    var hasMoved = CheckersRules.advance(&state, by: .zero) { generator.next() }
    for (player, level) in [(Player.host, first), (.guest, second)]
    where CheckersRules.outcome(of: state) == nil {
      let view = CheckersRules.view(of: state, for: player)
      guard
        let move = CheckersRules.computerMove(
          in: view, for: player, difficulty: level, using: &generator)
      else { continue }
      do { try CheckersRules.apply(move, by: player, to: &state) } catch {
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
  "S15-01 S15-02: in Checkers, the computer only makes allowed moves, and harder levels win more")
func levels() async {
  let games = 16
  let medium = await points(.medium, .easy, games: games)
  let hard = await points(.hard, .medium, games: games)
  #expect(medium / Double(games) > 0.9, "medium against easy: \(medium)")
  #expect(hard / Double(games) > 0.7, "hard against medium: \(hard)")
}

@Test("S15-02: the computer looks ahead, and never at more positions than allowed")
func lookingAhead() {
  var state = CheckersRules.initial(seed: 0, firstPlayer: .host)
  var first = CheckersSearch(limit: 5_000)
  #expect(first.best(of: CheckersRules.legalMoves(in: state), in: state, depth: 20) != nil)
  let count = first.count
  #expect((1...5_001).contains(count))

  // Moving to (3, 3) gives a man away for nothing, and moving to (3, 1) does not.
  state.board = Board { square in
    switch (square.row, square.column) {
    case (2, 2): .init(owner: .host)
    case (4, 4), (7, 7): .init(owner: .guest)
    default: nil
    }
  }
  let moves = CheckersRules.legalMoves(in: state)
  #expect(moves.count == 2)
  let best = search(CheckersSearch(limit: 5_000), moves, state)
  #expect(best?.path.last == Square(row: 3, column: 1))
}

private func search(
  _ search: CheckersSearch, _ moves: [CheckersRules.Move], _ state: CheckersRules.State
) -> CheckersRules.Move? {
  var search = search
  return search.best(of: moves, in: state, depth: 4)
}
