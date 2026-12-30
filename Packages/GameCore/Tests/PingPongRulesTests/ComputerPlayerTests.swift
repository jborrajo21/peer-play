import GameCore
import Testing

@testable import PingPongRules

/// A whole match between two computers. Returns the points of both and the number of hits.
private func match(
  _ first: Difficulty, _ second: Difficulty, seed: UInt64
) -> (score: PingPongScore, hits: Int) {
  var tables = [PingPongTable(), PingPongTable()]
  var players = [
    ComputerPingPongPlayer(difficulty: first, seed: seed),
    ComputerPingPongPlayer(difficulty: second, seed: seed &+ 1_000_000),
  ]
  var score = PingPongScore(firstServer: seed.isMultiple(of: 2) ? .host : .guest)
  var hits = 0
  let frame = 0.01
  tables[score.server == .host ? 0 : 1].serve()
  for _ in 0..<100_000 where score.winner == nil {
    for me in 0...1 where score.winner == nil {
      let before = tables[me].bat
      let target = players[me].target(on: tables[me], after: frame)
      let event = tables[me].advance(by: frame, batTo: target)
      #expect(
        PingPongTable.distance(tables[me].bat, before) <= players[me].speed * frame * 1.5 + 0.001)
      switch event {
      case .hit(let flight):
        hits += 1
        tables[1 - me].receive(flight.turned, hits: tables[me].hits)
      case .missed:
        score.add(to: me == 0 ? .guest : .host)
        for index in tables.indices { tables[index].ball = nil }
        if score.winner == nil { tables[score.server == .host ? 0 : 1].serve() }
      case nil: break
      }
    }
  }
  return (score, hits)
}

@Test("S15-03: the computer serves, returns and sometimes misses, and harder levels win more")
func levels() {
  for (better, worse) in [(Difficulty.medium, Difficulty.easy), (.hard, .medium)] {
    let results = (0..<20).map { match(better, worse, seed: $0) }
    #expect(results.allSatisfy { $0.score.winner != nil })
    #expect(results.filter { $0.score.winner == .host }.count >= 16)
    // Even the better one loses points.
    #expect(results.contains { $0.score.of(.guest) > 0 })
    #expect(results.allSatisfy { $0.hits > 20 })
  }
}
