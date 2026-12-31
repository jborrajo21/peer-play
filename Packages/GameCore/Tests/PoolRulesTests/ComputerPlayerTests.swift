import Foundation
import GameCore
import Testing

@testable import PoolRules

/// Plays whole games between two levels. Returns how many the first one won. Every move has to
/// be allowed.
private func wins(_ first: Difficulty, _ second: Difficulty, games: Int) async -> Double {
  await withTaskGroup(of: Double.self) { group in
    for game in 0..<games { group.addTask { play(first, second, seed: UInt64(game)) } }
    return await group.reduce(0, +)
  }
}

private func play(_ first: Difficulty, _ second: Difficulty, seed: UInt64) -> Double {
  var generator = SplitMix64(seed: seed)
  var state = PoolRules.initial(
    seed: generator.next(), firstPlayer: seed.isMultiple(of: 2) ? .host : .guest)
  for _ in 0..<500 {
    if let outcome = PoolRules.outcome(of: state) { return outcome == .win(.host) ? 1 : 0 }
    let player = state.turn
    let view = PoolRules.view(of: state, for: player)
    #expect(
      PoolRules.computerMove(
        in: view, for: player.other, difficulty: .easy, using: &generator) == nil)
    guard
      let move = PoolRules.computerMove(
        in: view, for: player, difficulty: player == .host ? first : second, using: &generator)
    else {
      Issue.record("Nobody shot")
      return 0
    }
    do { try PoolRules.apply(move, by: player, to: &state) } catch {
      Issue.record("\(move) is not allowed: \(error)")
      return 0
    }
    let rolling = PoolRules.view(of: state, for: state.turn)
    #expect(
      PoolRules.computerMove(
        in: rolling, for: state.turn, difficulty: .easy, using: &generator) == nil)
    _ = PoolRules.advance(&state, by: .seconds(60)) { 0 }
  }
  Issue.record("The game did not end")
  return 0
}

@Test("S22-07: the computer only makes allowed moves, and harder levels win more")
func levels() async {
  let games = 40
  let medium = await wins(.medium, .easy, games: games)
  let hard = await wins(.hard, .medium, games: games)
  #expect(medium / Double(games) > 0.7, "medium against easy: \(medium)")
  #expect(hard / Double(games) > 0.7, "hard against medium: \(hard)")
}

@Test("S22-07: the computer decides quickly")
func speed() {
  var generator = SplitMix64(seed: 1)
  var state = PoolRules.initial(seed: 3, firstPlayer: .host)
  let clock = ContinuousClock()
  var times: [Duration] = []
  for _ in 0..<12 where PoolRules.outcome(of: state) == nil {
    let view = PoolRules.view(of: state, for: state.turn)
    var move: PoolRules.Move?
    times.append(
      clock.measure {
        move = PoolRules.computerMove(
          in: view, for: view.turn, difficulty: .hard, using: &generator)
      })
    if let move { try? PoolRules.apply(move, by: view.turn, to: &state) }
    _ = PoolRules.advance(&state, by: .seconds(60)) { 0 }
  }
  #expect(times.max()! < .seconds(2))
}
