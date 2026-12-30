import GameCore
import Testing

@testable import PokerRules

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
  var state = PokerRules.initial(seed: generator.next(), firstPlayer: starts)
  for _ in 0..<20000 {
    if let outcome = PokerRules.outcome(of: state) {
      return outcome == .win(.host) ? 1 : outcome == .draw ? 0.5 : 0
    }
    var hasMoved = PokerRules.advance(&state, by: .zero) { generator.next() }
    for (player, level) in [(Player.host, first), (.guest, second)]
    where PokerRules.outcome(of: state) == nil {
      let view = PokerRules.view(of: state, for: player)
      guard
        let move = PokerRules.computerMove(
          in: view, for: player, difficulty: level, using: &generator)
      else { continue }
      do { try PokerRules.apply(move, by: player, to: &state) } catch {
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

@Test("S15-01 S15-02: in Poker, the computer only makes allowed moves, and harder levels win more")
func levels() async {
  let games = 400
  let medium = await points(.medium, .easy, games: games)
  let hard = await points(.hard, .medium, games: games)
  #expect(medium / Double(games) > 0.75, "medium against easy: \(medium)")
  #expect(hard / Double(games) > 0.6, "hard against medium: \(hard)")
}

@Test("S15-01: the computer knows how good its cards are")
func chances() {
  var state = PokerRules.initial(seed: 0, firstPlayer: .host)
  _ = PokerRules.advance(&state, by: .zero) { 1 }
  func chance(_ cards: [Card], board: [Card] = [], against strongest: Double = 0) -> Double {
    state.cards[.host] = cards
    state.board = board
    var generator = SplitMix64(seed: 5)
    let view = PokerRules.view(of: state, for: .host)
    return PokerRules.chanceToWin(view, against: strongest, using: &generator)
  }
  // Known chances against a random hand.
  let aces = [Card(.ace, of: .spades), Card(.ace, of: .hearts)]
  let worst = [Card(.seven, of: .spades), Card(.two, of: .hearts)]
  #expect(abs(chance(aces) - 0.85) < 0.06)
  #expect(abs(chance(worst) - 0.35) < 0.08)
  #expect(chance(worst, against: 0.6) < chance(worst))
  let royal = [Card(.king, of: .spades), .init(.queen, of: .spades), .init(.jack, of: .spades)]
  #expect(chance(aces, board: royal + [Card(.ten, of: .spades)]) == 1)
}
