import GameCore
import Testing

@testable import BlackjackRules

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
  var state = BlackjackRules.initial(seed: generator.next(), firstPlayer: starts)
  for _ in 0..<20000 {
    if let outcome = BlackjackRules.outcome(of: state) {
      return outcome == .win(.host) ? 1 : outcome == .draw ? 0.5 : 0
    }
    var hasMoved = BlackjackRules.advance(&state, by: .zero) { generator.next() }
    for (player, level) in [(Player.host, first), (.guest, second)]
    where BlackjackRules.outcome(of: state) == nil {
      let view = BlackjackRules.view(of: state, for: player)
      guard
        let move = BlackjackRules.computerMove(
          in: view, for: player, difficulty: level, using: &generator)
      else { continue }
      do { try BlackjackRules.apply(move, by: player, to: &state) } catch {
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

@Test("S17-05: the computer only makes allowed moves, and harder levels win more")
func levels() async {
  let games = 10_000
  let medium = await points(.medium, .easy, games: games)
  let hard = await points(.hard, .medium, games: games)
  #expect(medium / Double(games) > 0.55, "medium against easy: \(medium)")
  #expect(hard / Double(games) > 0.53, "hard against medium: \(hard)")
}

@Test("S17-05: hard knows the chances")
func chances() throws {
  var state = BlackjackRules.initial(seed: 0, firstPlayer: .host)
  _ = BlackjackRules.advance(&state, by: .zero) { 1 }
  func move(_ cards: [Card], against first: Card) -> BlackjackRules.Move? {
    state.cards = [.host: cards, .guest: [first, Card(.two, of: .clubs)]]
    var generator = SplitMix64(seed: 5)
    return BlackjackRules.computerMove(
      in: BlackjackRules.view(of: state, for: .host), for: .host, difficulty: .hard,
      using: &generator)
  }
  let ten = Card(.ten, of: .spades)
  #expect(move([ten, Card(.king, of: .hearts)], against: ten) == .stand)
  #expect(
    move([Card(.six, of: .hearts), Card(.five, of: .hearts)], against: Card(.six, of: .spades))
      == .double)
  #expect(move([Card(.three, of: .hearts), Card(.two, of: .hearts)], against: ten) == .hit)

  // Every end of the other hand is counted exactly once.
  state.cards = [.host: [ten, Card(.six, of: .hearts)], .guest: [Card(.ace, of: .hearts), ten]]
  let odds = BlackjackRules.Odds(BlackjackRules.view(of: state, for: .host))
  #expect(abs(odds.opponent.reduce(0, +) - 1) < 1e-9)
  // 15 of the 49 unknown cards make a blackjack with the ace.
  #expect(abs(odds.opponent[22] - 15.0 / 49) < 1e-9)
}
