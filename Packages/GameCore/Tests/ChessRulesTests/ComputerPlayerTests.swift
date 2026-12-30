import GameCore
import Testing

@testable import ChessRules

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
  var state = ChessRules.initial(seed: generator.next(), firstPlayer: starts)
  try! ChessRules.apply(.chooseTime(.untimed), by: .host, to: &state)
  for _ in 0..<700 {
    if let outcome = ChessRules.outcome(of: state) {
      return outcome == .win(.host) ? 1 : outcome == .draw ? 0.5 : 0
    }
    var hasMoved = ChessRules.advance(&state, by: .zero) { generator.next() }
    for (player, level) in [(Player.host, first), (.guest, second)]
    where ChessRules.outcome(of: state) == nil {
      let view = ChessRules.view(of: state, for: player)
      guard
        let move = ChessRules.computerMove(
          in: view, for: player, difficulty: level, using: &generator)
      else { continue }
      do { try ChessRules.apply(move, by: player, to: &state) } catch {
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

@Test("S15-01 S15-02: in Chess, the computer only makes allowed moves, and harder levels win more")
func levels() async {
  let games = 6
  let medium = await points(.medium, .easy, games: games)
  let hard = await points(.hard, .medium, games: games)
  #expect(medium / Double(games) > 0.9, "medium against easy: \(medium)")
  #expect(hard / Double(games) > 0.8, "hard against medium: \(hard)")
}

@Test("S15-01: the computer takes a draw only when it is behind, and never offers one")
func draws() throws {
  var generator = SplitMix64(seed: 1)
  var state = ChessRules.initial(seed: 0, firstPlayer: .host)
  try ChessRules.apply(.chooseTime(.untimed), by: .host, to: &state)
  func answer() -> ChessRules.Move? {
    ChessRules.computerMove(
      in: ChessRules.view(of: state, for: .guest), for: .guest, difficulty: .hard,
      using: &generator)
  }
  #expect(answer() == nil)
  try ChessRules.apply(.offerDraw, by: .host, to: &state)
  #expect(answer() == nil)

  // After losing its queen, also on the other player's turn.
  state = ChessRules.initial(seed: 0, firstPlayer: .host)
  try ChessRules.apply(.chooseTime(.untimed), by: .host, to: &state)
  for (player, name) in [
    (Player.host, "e4"), (.guest, "d5"), (.host, "exd5"), (.guest, "Qxd5"), (.host, "Nc3"),
    (.guest, "Qd3"), (.host, "Bxd3"),
  ] {
    let move = try #require(
      state.position.legalMoves().first { state.position.name(of: $0) == name })
    try ChessRules.apply(.move(move), by: player, to: &state)
  }
  try ChessRules.apply(.offerDraw, by: .host, to: &state)
  #expect(answer() == .acceptDraw)
}

@Test("S15-01: going back to an earlier position counts as a draw")
func repetition() throws {
  // Black's knight can go back to where the game began.
  var before = Position.start
  before.turn = .black
  let away = ChessMove(from: Square(row: 7, column: 6), to: Square(row: 5, column: 5))
  var now = before
  now.perform(away)
  now.turn = .black
  before.turn = .white
  let back = ChessMove(from: away.to, to: away.from)
  let score = Engine(now, after: [before]).scores(depth: 1).first { $0.move == back }?.score
  #expect(score == 0)
  #expect(Engine(now).scores(depth: 1).first { $0.move == back }?.score != 0)
}
