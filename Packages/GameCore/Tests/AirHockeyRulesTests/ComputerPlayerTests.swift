import GameCore
import Testing

@testable import AirHockeyRules

/// A whole match between two computers whose tables touch, as over a perfect connection.
/// Returns the goals of both, and the longest time that one of them kept the puck.
private func match(
  _ first: Difficulty, _ second: Difficulty, seed: UInt64
) -> (goals: [Int], longest: Double) {
  var tables = [HockeyTable(), HockeyTable()]
  var players = [
    ComputerHockeyPlayer(difficulty: first, seed: seed),
    ComputerHockeyPlayer(difficulty: second, seed: seed &+ 1_000_000),
  ]
  var goals = [0, 0]
  var (kept, longest) = (0.0, 0.0)
  tables[Int(seed % 2)].puck = .init(position: HockeyTable.centre)
  let frame = 0.01
  for _ in 0..<60_000 where goals.max()! < 7 {
    kept += frame
    longest = max(longest, kept)
    for me in 0...1 {
      let far = tables[1 - me].puck.map { Vector(1 - $0.position.x, -$0.position.y) }
      let before = tables[me].paddle
      let target = players[me].target(on: tables[me], farPuck: far, after: frame)
      let event = tables[me].advance(by: frame, paddleTo: target)
      let way = HockeyTable.length(tables[me].paddle - before)
      // A puck between the paddle and a wall can push the paddle back a little.
      #expect(way <= players[me].speed * frame * 1.5 + 0.03)
      switch event {
      case .crossed(let x, let velocity):
        tables[1 - me].receive(
          Handoff(id: 1, x: 1 - x, vx: -velocity.x, vy: -velocity.y))
        kept = 0
      case .goal:
        goals[1 - me] += 1
        tables[me].puck = .init(position: HockeyTable.centre)
        kept = 0
      case nil: break
      }
    }
  }
  return (goals, longest)
}

@Test("S15-03: the computer always sends the puck back soon, and harder levels score more")
func levels() {
  for (better, worse) in [(Difficulty.medium, Difficulty.easy), (.hard, .medium)] {
    let results = (0..<20).map { match(better, worse, seed: $0) }
    let goals = results.reduce(into: [0, 0]) { sum, result in
      for index in 0...1 { sum[index] += result.goals[index] }
    }
    #expect(goals[0] > 2 * goals[1], "\(better) \(goals[0]), \(worse) \(goals[1])")
    #expect(goals[0] >= 60)
    #expect(results.allSatisfy { $0.longest < 10 })
  }
}
