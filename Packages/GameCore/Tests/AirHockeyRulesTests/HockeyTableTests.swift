import GameCore
import Testing

@testable import AirHockeyRules

private typealias Table = HockeyTable
private let contact = Table.puckRadius + Table.paddleRadius

extension SplitMix64 {
  fileprivate mutating func number(_ range: ClosedRange<Double>) -> Double {
    let part = Double(next(below: 1_000_001)) / 1_000_000
    return range.lowerBound + part * (range.upperBound - range.lowerBound)
  }

  fileprivate mutating func puck() -> Vector {
    Vector(
      number(Table.puckRadius...1 - Table.puckRadius), number(0...Table.depth - Table.puckRadius))
  }
}

/// How close the line between two points comes to zero.
private func closest(_ start: Vector, _ end: Vector) -> Double {
  let way = end - start
  let square = (way * way).sum()
  let part = square == 0 ? 0 : min(max(-(start * way).sum() / square, 0), 1)
  return Table.length(start + way * part)
}

@Test("S9-04: 10,000 collisions at full speed never pass through a paddle or wall")
func noTunnelling() {
  var generator = SplitMix64(seed: 94)
  var (collisions, goals, crossings) = (0, 0, 0)
  while collisions < 10_000 {
    var table = Table()
    // Bring the paddle somewhere first, then send the puck at it from elsewhere.
    _ = table.advance(by: 0.25, paddleTo: generator.puck())
    _ = table.advance(by: 0.25, paddleTo: generator.puck())
    var start = generator.puck()
    while Table.length(start - table.paddle) < contact + 0.01 { start = generator.puck() }
    let aim = table.paddle + Vector(generator.number(-0.1...0.1), generator.number(-0.1...0.1))
    let way = aim - start
    table.puck = .init(
      position: start, velocity: way * (Table.maximumPuckSpeed / max(Table.length(way), 0.001)))
    let hits = table.hits

    for step in 0..<240 {
      let before = table
      // The paddle charges at the puck, and later anywhere.
      let target =
        step < 120
        ? before.puck!.position + (before.puck!.position - before.paddle) * 5
        : generator.puck()
      let event = table.advance(by: Table.step * 1.000_001, paddleTo: target)
      if let event {
        if event == .goal { goals += 1 } else { crossings += 1 }
        let x = before.puck!.position.x
        if event == .goal { #expect(abs(x - 0.5) < Table.goalWidth / 2 + 0.05) }
        break
      }
      let (old, new) = (before.puck!.position, table.puck!.position)
      let onTable =
        new.x >= Table.puckRadius && new.x <= 1 - Table.puckRadius && new.y >= 0
        && new.y <= Table.depth - Table.puckRadius
      let isApart = Table.length(new - table.paddle) >= contact - 1e-9
      let wentAround = closest(old - before.paddle, new - table.paddle) > contact * 0.6
      let isSlowEnough =
        Table.length(table.puck!.velocity) <= Table.maximumPuckSpeed + 1e-9
        && Table.length(table.paddle - before.paddle) <= 2 * contact
      if !(onTable && isApart && wentAround && isSlowEnough) {
        Issue.record("from \(before) to \(table)")
        return
      }
    }
    if table.hits > hits { collisions += 1 }
  }
  #expect(goals > 50 && crossings > 50)
}

@Test func thePuckBouncesScoresAndCrosses() {
  func run(_ position: Vector, _ velocity: Vector) -> Table.Event? {
    var table = Table()
    _ = table.advance(by: 0.25, paddleTo: Vector(0.9, Table.depth))
    table.puck = .init(position: position, velocity: velocity)
    for _ in 0..<20 {
      if let event = table.advance(by: 0.1, paddleTo: Vector(0.9, Table.depth)) { return event }
    }
    return nil
  }
  #expect(run(Vector(0.5, 0.5), Vector(0, 2)) == .goal)
  // Beside the goal it comes back, and leaves over the shared edge.
  guard case .crossed(let x, let velocity)? = run(Vector(0.2, 0.5), Vector(0, 2)) else {
    Issue.record("did not cross")
    return
  }
  #expect(abs(x - 0.2) < 0.001 && velocity.y < -1 && abs(velocity.x) < 0.001)
}

@Test func aPuckArrivesWhereItLeft() {
  var table = Table()
  table.receive(Handoff(id: 1, x: 0.25, vx: 0.5, vy: -2).mirrored)
  #expect(table.puck == .init(position: Vector(0.75, 0), velocity: Vector(-0.5, 2)))
  // Impossible values are limited.
  table.receive(Handoff(id: 1, x: 0, vx: 1e9, vy: -1))
  #expect(table.puck?.position == Vector(Table.puckRadius, 0))
  #expect(abs((table.puck?.velocity.x ?? 0) - Table.maximumPuckSpeed) < 1e-9)
}

@Test func aSqueezedPuckStopsThePaddle() {
  var table = Table()
  table.puck = .init(position: Vector(0.1, Table.depth - Table.puckRadius))
  for _ in 0..<10 { _ = table.advance(by: 0.1, paddleTo: Vector(0.1, Table.depth)) }
  if let puck = table.puck {
    #expect(Table.length(puck.position - table.paddle) >= contact - 1e-9)
  }
}

@Test func theSamePushGivesTheSameSpeedWheneverTheFramesFall() {
  var speeds: [Double] = []
  for (frames, touches) in [(60.0, 60.0), (120, 120), (120, 60)] {
    let (frame, touch) = (1 / frames, 1 / touches)
    for number in 0..<20 {
      var table = Table()
      for _ in 0..<10 { _ = table.advance(by: 0.1, paddleTo: Vector(0.5, 0.7)) }
      table.puck = .init(position: Vector(0.5, 0.4))
      var time = (Double(number) + 0.4) / 20 * touch
      while time < 1, table.hits == 0 {
        time += frame
        let seen = (time / touch).rounded(.down) * touch
        _ = table.advance(by: frame, paddleTo: Vector(0.5, 0.7 - seen))
      }
      speeds.append(-(table.puck?.velocity.y ?? 0))
    }
  }
  // 1.8 times the paddle's speed of 1.
  #expect(speeds.allSatisfy { abs($0 - 1.8) < 0.01 }, "\(speeds)")
}
