import GameCore
import Testing

@testable import PingPongRules

private typealias Table = PingPongTable

extension SplitMix64 {
  fileprivate mutating func number(_ range: ClosedRange<Double>) -> Double {
    let part = Double(next(below: 1_000_001)) / 1_000_000
    return range.lowerBound + part * (range.upperBound - range.lowerBound)
  }

  fileprivate mutating func place() -> Vector { Vector(number(0...1), number(0...Table.depth)) }
}

@Test("S13-01: every return lands on the other half, and no ball passes through a bat")
func rallies() {
  var generator = SplitMix64(seed: 131)
  var (returns, misses, longest) = (0, 0, 0)
  for rally in 0..<10_000 {
    var tables = [Table(), Table()]
    var active = rally % 2
    tables[active].serve()
    var steps = 0
    let skill = generator.number(0.3...1)
    var aim = generator.number(-0.08...0.08)
    while steps < 100_000 {
      steps += 1
      let before = tables[active]
      var target = generator.place()
      if generator.number(0...1) < skill, let ball = before.ballPosition {
        // Behind the ball while it comes, and then into it.
        var isComing = false
        if case .incoming(let flight, let time)? = before.ball {
          isComing = time < flight.timeToLanding
        }
        target = Vector(ball.x + aim, isComing ? 0.75 : ball.y)
        if case .resting(false)? = before.ball { target = Vector(0.5, 0.8) }
      }
      let event = tables[active].advance(by: Table.step * 1.000_001, batTo: target)
      let after = tables[active]
      let batSpeed = Table.length(after.bat - before.bat) / Table.step
      if batSpeed > Table.maximumBatSpeed + 1e-6 { Issue.record("the bat jumped") }
      switch event {
      case .hit(let flight):
        returns += 1
        let seen = flight.turned
        let isRight =
          seen.isPossible && flight.landing.y < 0 && flight.landing.y >= -Table.tableDepth
          && flight.landing.x >= Table.margin && flight.landing.x <= 1 - Table.margin
        if !isRight {
          Issue.record("landed at \(flight)")
          return
        }
        active = 1 - active
        aim = generator.number(-0.08...0.08)
        tables[active].receive(seen, hits: after.hits)
        longest = max(longest, after.hits)
      case .missed: misses += 1
      case nil:
        // Whatever came close enough to touch the bat was hit.
        guard case .incoming(let flight, let time)? = after.ball else { break }
        let last = time - Table.step
        guard last >= flight.timeToLanding else { break }
        let gap = Table.closest(
          flight.position(at: last) - before.bat, flight.position(at: time) - after.bat)
        if gap <= Table.batRadius + Table.ballRadius {
          Issue.record("went through")
          return
        }
      }
      if event == .missed || tables[active].hits > 60 { break }
    }
    if steps >= 100_000 {
      Issue.record("rally \(rally) never ended")
      return
    }
  }
  #expect(returns > 20_000 && misses > 3_000 && longest > 20)
}

@Test func whereItLandsDependsOnTheHit() {
  /// The bat goes from behind the resting ball straight to `target`.
  func serve(from start: Vector, to target: Vector) -> Flight? {
    var table = Table()
    for _ in 0..<10 { _ = table.advance(by: 0.1, batTo: start) }
    table.serve()
    for _ in 0..<100 {
      if case .hit(let flight)? = table.advance(by: 0.01, batTo: target) { return flight }
    }
    return nil
  }
  let straight = serve(from: Vector(0.5, 0.79), to: Vector(0.5, 0.4))!
  let left = serve(from: Vector(0.56, 0.79), to: Vector(0.56, 0.4))!
  let right = serve(from: Vector(0.44, 0.79), to: Vector(0.44, 0.4))!
  #expect(abs(straight.landing.x - 0.5) < 0.01)
  #expect(left.landing.x < 0.4 && right.landing.x > 0.6)
  #expect(straight.start == Table.servingPlace)
  // The other player sees it coming, turned around.
  #expect(straight.turned.landing.y > 0 && straight.turned.start.y < 0)
  #expect(left.turned.landing.x > 0.6 && left.turned.turned.speed == left.speed)
  #expect(left.position(at: left.timeToLanding) == left.landing)
  #expect(abs(left.height(at: left.timeToLanding)) < 1e-9)
}

@Test func aBatOnTheBallMustLeaveItBeforeServing() {
  var table = Table()
  for _ in 0..<10 { _ = table.advance(by: 0.1, batTo: Table.servingPlace) }
  table.serve()
  for _ in 0..<50 { #expect(table.advance(by: 0.1, batTo: Table.servingPlace) == nil) }
  for _ in 0..<10 { #expect(table.advance(by: 0.1, batTo: Vector(0.5, 0.8)) == nil) }
  var event: Table.Event?
  for _ in 0..<10 where event == nil {
    event = table.advance(by: 0.1, batTo: Table.servingPlace)
  }
  guard case .hit? = event else {
    Issue.record("not served")
    return
  }
}

@Test("S13-02: serves change after two points and from 10-10 after one; two ahead wins")
func scoring() {
  for first in Player.allCases {
    var score = PingPongScore(firstServer: first)
    var servers: [Player] = []
    for point in 0..<20 {
      servers.append(score.server)
      #expect(score.winner == nil && score.isPossible)
      score.add(to: point.isMultiple(of: 2) ? .host : .guest)
    }
    let expected = (0..<20).map { $0 / 2 % 2 == 0 ? first : first.other }
    #expect(servers == expected)
    #expect(score.of(.host) == 10 && score.of(.guest) == 10)

    // From here one serve each, until somebody is two ahead.
    servers = []
    for point in 0..<6 {
      servers.append(score.server)
      score.add(to: point.isMultiple(of: 2) ? .guest : .host)
      #expect(score.winner == nil && score.isPossible)
    }
    #expect(servers == [first, first.other, first, first.other, first, first.other])
    score.add(to: .guest)
    #expect(score.winner == nil)
    score.add(to: .guest)
    #expect(score.winner == .guest && score.points == [.host: 13, .guest: 15] && score.isPossible)
    score.add(to: .host)
    #expect(score.of(.host) == 13)

    var clear = PingPongScore(firstServer: first)
    for _ in 0..<9 { clear.add(to: .guest) }
    for _ in 0..<10 { clear.add(to: .host) }
    #expect(clear.winner == nil)
    clear.add(to: .host)
    #expect(clear.winner == .host)
  }
}
