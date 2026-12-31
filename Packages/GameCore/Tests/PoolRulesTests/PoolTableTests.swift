import Foundation
import GameCore
import Testing

@testable import PoolRules

/// A table with only these balls.
func balls(_ places: [Int: Vector]) -> PoolTable.Balls {
  .init((0..<16).map { places[$0] })
}

/// The shot that sends the cue ball from one place towards another.
func aim(from start: Vector, at end: Vector, power: Double) -> PoolTable.Shot {
  .init(angle: atan2(end.y - start.y, end.x - start.x), power: power)
}

private let up = -Double.pi / 2

@Test("S22-01: a straight hit passes the speed on, and a cut sends the balls apart")
func collisions() throws {
  // Straight up the table: the cue ball nearly stops, and the other one goes on.
  let straight = PoolTable.run(
    .init(angle: up, power: 0.3), on: balls([0: Vector(0.5, 1.5), 3: Vector(0.5, 1.2)]))
  #expect(straight.firstHit == 3 && straight.pocketed.isEmpty)
  let (cue, hit) = (try #require(straight.balls[0]), try #require(straight.balls[3]))
  #expect(abs(cue.x - 0.5) < 0.001 && abs(hit.x - 0.5) < 0.001)
  #expect(cue.y > 1.2 && cue.y < 1.26 && hit.y < 1.1)

  // Hitting the left side sends the ball to the right, and the cue ball to the left.
  let cut = PoolTable.run(
    .init(angle: up, power: 0.3), on: balls([0: Vector(0.47, 1.5), 3: Vector(0.5, 1.2)]))
  let (left, right) = (try #require(cut.balls[0]), try #require(cut.balls[3]))
  #expect(left.x < 0.47 && right.x > 0.5 && right.y < 1.2)

  // More power goes further.
  let distances = [0.0, 0.1, 0.2, 0.3].map { power in
    1.9
      - (PoolTable.run(.init(angle: up, power: power), on: balls([0: Vector(0.3, 1.9)])).balls[0]?.y
        ?? 0)
  }
  #expect(distances == distances.sorted() && distances[0] > 0.01 && distances[3] < 1.8)
}

@Test("S22-01: balls bounce off the cushions, slower and nearly at the same angle")
func cushions() throws {
  let run = PoolTable.run(
    .init(angle: -3 * .pi / 4, power: 0.45), on: balls([0: Vector(0.3, 0.7)]))
  #expect(run.pocketed.isEmpty && run.firstHit == nil)
  // Without another ball, a cushion does not make the shot legal.
  #expect(!run.hasTouchedCushion)
  let end = try #require(run.balls[0])
  #expect(end.x > PoolTable.radius)

  // Just before and after the first bounce, off each side of the table.
  for (angle, isSide) in [(0.6, true), (.pi - 0.6, true), (1.2, false), (-1.2, false)] {
    var places: [Vector] = []
    _ = PoolTable.run(.init(angle: angle, power: 0.6), on: balls([0: Vector(0.5, 0.6)])) {
      if let place = $0[0] { places.append(place) }
    }
    func along(_ speed: Vector) -> Double { isSide ? speed.x : speed.y }
    func aside(_ speed: Vector) -> Double { isSide ? speed.y : speed.x }
    let speeds = zip(places.dropFirst(), places).map { $0 - $1 }
    let bounce = try #require(speeds.indices.first { along(speeds[$0]) * along(speeds[0]) < 0 })
    let (before, after) = (speeds[bounce - 2], speeds[bounce + 1])
    #expect((0.7...0.8).contains(-along(after) / along(before)), "\(angle)")
    #expect((0.93...1).contains(aside(after) / aside(before)), "\(angle)")
  }

  let hit = PoolTable.run(
    .init(angle: up, power: 0.5), on: balls([0: Vector(0.5, 0.5), 2: Vector(0.5, 0.3)]))
  #expect(hit.firstHit == 2 && hit.hasTouchedCushion)
  let soft = PoolTable.run(
    .init(angle: up, power: 0.05), on: balls([0: Vector(0.5, 1.06), 2: Vector(0.5, 1.0)]))
  #expect(soft.firstHit == 2 && !soft.hasTouchedCushion)
}

@Test("S22-01: every pocket takes a ball, but not one that rolls past the middle")
func pockets() {
  #expect(PoolTable.pockets.count == 6)
  for pocket in PoolTable.pockets {
    let start = Vector(0.5, 1)
    let run = PoolTable.run(aim(from: start, at: pocket.centre, power: 0.6), on: balls([0: start]))
    #expect(run.pocketed == [0] && run.balls[0] == nil, "\(pocket)")
  }
  // Along the left cushion into the corner, past the pocket in the middle.
  let run = PoolTable.run(
    .init(angle: up, power: 0.8), on: balls([0: Vector(PoolTable.radius, 1.5)]))
  #expect(run.pocketed == [0])
  let short = PoolTable.run(
    .init(angle: up, power: 0.32), on: balls([0: Vector(PoolTable.radius, 1.5)]))
  let end = short.balls[0]?.y ?? 2
  #expect(short.pocketed.isEmpty && end > 0.1 && end < 0.95, "\(end)")
}

@Test("S22-02: in 3,000 random shots, all balls stay on the table without lying in each other")
func randomShots() throws {
  var generator = SplitMix64(seed: 22)
  var longest = 0.0
  for seed in 0..<300 {
    var state = PoolRules.initial(seed: UInt64(seed), firstPlayer: .host)
    #expect(PoolRules.isPossible(state))
    for number in 0..<10 {
      let shot = PoolTable.Shot(
        angle: number == 0 ? up + generator.error(0.05) : generator.fraction() * 7,
        power: number == 0 ? 1 : generator.fraction())
      var frames = 0
      let before = state.balls
      let run = PoolTable.run(shot, on: before) { _ in frames += 1 }
      longest = max(longest, run.seconds)
      #expect(abs(Double(frames) - run.seconds * 60) < 3)
      // Nothing gets lost, and the same shot gives the same result.
      #expect(Set(run.balls.numbers + run.pocketed) == Set(before.numbers))
      #expect(run.balls.numbers.count + run.pocketed.count == before.numbers.count)
      #expect(PoolTable.run(shot, on: before).balls == run.balls)
      for first in run.balls.numbers {
        let place = try #require(run.balls[first])
        #expect(PoolTable.isOnTable(place), "\(first) at \(place)")
        for second in run.balls.numbers where second > first {
          let distance = (place - (try #require(run.balls[second]))).size
          #expect(distance > 2 * PoolTable.radius - 0.002, "\(first) and \(second): \(distance)")
        }
      }
      state.balls = run.balls
      if state.balls[0] == nil {
        state.balls[0] = state.balls.freePlace(near: PoolTable.headSpot, for: 0)
      }
    }
  }
  #expect(longest < 12, "\(longest) seconds")
}

@Test("S22-01: the aiming line ends where the cue ball touches something first")
func aiming() throws {
  let table = balls([0: Vector(0.5, 1.5), 3: Vector(0.51, 1.0), 4: Vector(0.5, 0.6)])
  let contact = PoolTable.firstContact(from: Vector(0.5, 1.5), angle: up, on: table)
  #expect(contact.ball == 3)
  #expect(abs((contact.place - (try #require(table[3]))).size - 2 * PoolTable.radius) < 0.000_1)
  let wall = PoolTable.firstContact(from: Vector(0.5, 1.5), angle: 0, on: table)
  #expect(wall.ball == nil && abs(wall.place.x - (1 - PoolTable.radius)) < 0.000_1)

  // The ball that is hit goes where the line shows, also after a hard shot.
  for power in [0.2, 0.6, 1] {
    for offset in stride(from: -0.045, through: 0.045, by: 0.005) {
      let (start, ball) = (Vector(0.5, 1.6), Vector(0.5 + offset, 1.2))
      let table = balls([0: start, 5: ball])
      let place = PoolTable.firstContact(from: start, angle: up, on: table).place
      var moved: Vector?
      _ = PoolTable.run(.init(angle: up, power: power), on: table) {
        if moved == nil, let now = $0[5], (now - ball).size > 0.01 { moved = now - ball }
      }
      let (shown, real) = (ball - place, try #require(moved))
      let turn = atan2(real.y, real.x) - atan2(shown.y, shown.x)
      #expect(abs(turn) < 0.005, "power \(power), offset \(offset): \(turn)")
    }
  }

  // The line and the shot agree.
  var generator = SplitMix64(seed: 3)
  for seed in 0..<200 {
    let table = PoolRules.initial(seed: UInt64(seed), firstPlayer: .host).balls
    let angle = up + generator.error(1.2)
    let contact = PoolTable.firstContact(from: PoolTable.headSpot, angle: angle, on: table)
    // Not if it only just touches: the balls move in small steps.
    let way = Vector(cos(angle), sin(angle))
    if let ball = contact.ball, let place = table[ball],
      ((place - contact.place) * way).sum() > 0.4 * PoolTable.radius
    {
      #expect(PoolTable.run(.init(angle: angle, power: 1), on: table).firstHit == ball)
    }
  }
}
