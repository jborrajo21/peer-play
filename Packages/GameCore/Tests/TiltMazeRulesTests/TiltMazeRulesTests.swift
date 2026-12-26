import Foundation
import GameCore
import Testing

@testable import TiltMazeRules

private typealias Cell = MazeHalf.Cell

/// Where a marble can be, and which keys have been collected.
private struct Place: Hashable {
  var player: Player
  var cell: Cell
  var keys: Set<Player> = []
}

/// The fewest crossings to the exit, or nil if it cannot be reached. Written without using
/// anything from the generator, and never picks up a key in `ignoring`.
private func crossingsToExit(_ level: MazeLevel, ignoring: Set<Player> = []) -> Int? {
  func collecting(_ place: Place) -> Place {
    var place = place
    if place.cell == level.half(of: place.player).key, !ignoring.contains(place.player) {
      place.keys.insert(place.player)
    }
    return place
  }
  var seen = Set<Place>()
  var current = [collecting(Place(player: level.firstPlayer, cell: level.start))]
  var crossings = 0
  while !current.isEmpty {
    var next: [Place] = []
    while let place = current.popLast() {
      guard seen.insert(place).inserted else { continue }
      if place.player != level.firstPlayer, place.cell == level.exit { return crossings }
      let half = level.half(of: place.player)
      let isGateOpen = place.keys.contains(place.player.other)
      for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
        let cell = Cell(place.cell.column + dx, place.cell.row + dy)
        let passage = MazeHalf.Passage(
          cell: dx + dy > 0 ? place.cell : cell, isDown: dy != 0)
        if half.passages.contains(passage) || (isGateOpen && half.gate == passage) {
          current.append(collecting(Place(player: place.player, cell: cell, keys: place.keys)))
        }
      }
      if place.cell.row == 0, level.openings(for: place.player).contains(place.cell.column) {
        let cell = Cell(5 - place.cell.column, 0)
        next.append(collecting(Place(player: place.player.other, cell: cell, keys: place.keys)))
      }
    }
    current = next
    crossings += 1
  }
  return nil
}

/// The walls of a level as text, for comparing with stored ones.
private func drawing(_ level: MazeLevel) -> String {
  func draw(_ player: Player) -> String {
    let half = level.half(of: player)
    let edge = (0..<6).map { level.openings(for: player).contains($0) ? "+  " : "+--" }
    let rows = (0..<9).map { row -> String in
      let cells = (0..<6).map { column -> String in
        let cell = Cell(column, row)
        let right = MazeHalf.Passage(cell: cell, isDown: false)
        let isStart = player == level.firstPlayer && cell == level.start
        let isExit = player != level.firstPlayer && cell == level.exit
        let mark = cell == half.key ? "k" : isStart ? "s" : isExit ? "x" : " "
        let side = half.passages.contains(right) ? " " : half.gate == right ? "g" : "|"
        return "\(mark) \(side)"
      }
      let below = (0..<6).map { column -> String in
        let down = MazeHalf.Passage(cell: Cell(column, row), isDown: true)
        return half.passages.contains(down) ? "+  " : half.gate == down ? "+gg" : "+--"
      }
      return "|" + cells.joined() + "\n" + below.joined() + "+"
    }
    return ([edge.joined() + "+"] + rows).joined(separator: "\n")
  }
  return draw(level.firstPlayer) + "\n\n" + draw(level.firstPlayer.other)
}

@Test("S10-01, S10-02: 1,000 levels can be solved, only with both keys and two crossings")
func levels() {
  var different = Set<String>()
  for seed in 0..<1_000 {
    let level = MazeLevel(seed: UInt64(seed), firstPlayer: seed.isMultiple(of: 2) ? .host : .guest)
    guard let crossings = crossingsToExit(level) else {
      Issue.record("seed \(seed) cannot be solved:\n\(drawing(level))")
      return
    }
    #expect(crossings >= 2, "seed \(seed)")
    for player in Player.allCases {
      #expect(crossingsToExit(level, ignoring: [player]) == nil, "seed \(seed), \(player)")
    }
    different.insert(drawing(level))
  }
  #expect(different.count == 1_000)
}

@Test("S10-03: fixed seeds give the stored levels")
func golden() {
  #expect(MazeLevel.generatorVersion == 1)
  #expect(drawing(MazeLevel(seed: 1, firstPlayer: .host)) == goldenLevel)
  // The others are compared by a checksum (FNV-1a).
  let checksums = (2...9).map { seed in
    drawing(MazeLevel(seed: seed, firstPlayer: .guest)).utf8
      .reduce(UInt64(0xCBF2_9CE4_8422_2325)) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
  }
  #expect(checksums == goldenChecksums)
}

@Test("S10-04: holding still does nothing at any pitch, and 10 degrees move the marble")
func tilt() {
  func gravity(pitch: Double, roll: Double) -> SIMD3<Double> {
    let (p, r) = (pitch * .pi / 180, roll * .pi / 180)
    return SIMD3(sin(r), -sin(p) * cos(r), -cos(p) * cos(r))
  }
  for pitch in stride(from: 0.0, through: 80, by: 5) {
    for roll in [-20.0, 0, 15] {
      let tilt = Tilt(calibratedAt: gravity(pitch: pitch, roll: roll))
      func push(_ up: Double, _ right: Double) -> SIMD2<Double> {
        tilt.acceleration(for: gravity(pitch: pitch + up, roll: roll + right))
      }
      #expect(push(0, 0) == .zero && push(0.5, -0.5) == .zero)
      let (right, left, towards, away) = (push(0, 10), push(0, -10), push(10, 0), push(-10, 0))
      #expect(right.x > 0.5 && right.y == 0)
      #expect(left.x < -0.5 && left.y == 0)
      #expect(towards.y > 0.5 && towards.x == 0)
      #expect(away.y < -0.5 && away.x == 0)
      #expect(abs(push(170, 0).y) <= Tilt.maximumAcceleration)

      // The marble really moves that way.
      var board = MarbleBoard(level: MazeLevel(seed: 1, firstPlayer: .host), player: .host)
      let start = MarbleBoard.centre(of: Cell(3, 4))
      board.marble = .init(position: start)
      _ = board.advance(by: 0.2, acceleration: right)
      #expect(board.marble!.position.x > start.x && board.marble!.position.y == start.y)
    }
  }
}

@Test("S10-06: the marble never passes through a wall in 10,000 steps at full tilt")
func walls() {
  var generator = SplitMix64(seed: 106)
  var bounces = 0
  for seed in 0..<20 {
    let level = MazeLevel(seed: UInt64(seed), firstPlayer: .host)
    for player in Player.allCases {
      var board = MarbleBoard(level: level, player: player)
      board.setGate(open: seed.isMultiple(of: 2))
      board.hasKey = false
      func cell(_ position: Vector) -> Cell {
        Cell(
          Int((position.x / MarbleBoard.cellSize).rounded(.down)),
          Int((position.y / MarbleBoard.cellSize).rounded(.down)))
      }
      board.marble = .init(position: MarbleBoard.centre(of: Cell(3, 4)))
      var push = Vector.zero
      for step in 0..<10_000 {
        if step.isMultiple(of: 40) {
          let angle = Double(generator.next(below: 360)) * .pi / 180
          push = Vector(cos(angle), sin(angle)) * Tilt.maximumAcceleration * 2.squareRoot()
        }
        let before = board.marble!
        let event = board.advance(by: MarbleBoard.step * 1.000_001, acceleration: push)
        if case .crossed(let x, _) = event {
          #expect(board.openings.contains(Int(x / MarbleBoard.cellSize)))
        }
        guard event == nil, let marble = board.marble else {
          board.marble = .init(position: MarbleBoard.centre(of: Cell(3, 4)))
          continue
        }
        let (old, new) = (cell(before.position), cell(marble.position))
        let isInside = (0..<6).contains(new.column) && (0..<9).contains(new.row)
        let passage = MazeHalf.Passage(
          cell: new.column < old.column || new.row < old.row ? new : old,
          isDown: new.row != old.row)
        let mayPass =
          old == new || board.half.passages.contains(passage)
          || (board.isGateOpen && board.half.gate == passage)
        let depth = board.walls.map { wall in
          MarbleBoard.length(
            marble.position
              - marble.position.clamped(lowerBound: wall.low, upperBound: wall.high))
        }.min()!
        if !isInside || !mayPass || depth < MarbleBoard.marbleRadius - 0.002 {
          Issue.record("level \(seed), step \(step): \(before) to \(marble)")
          return
        }
        if (marble.velocity * before.velocity).sum() < 0 { bounces += 1 }
      }
    }
  }
  #expect(bounces > 1_000)
}

@Test func keysGatesAndTheExitReportThemselves() {
  let level = MazeLevel(seed: 3, firstPlayer: .host)
  var board = MarbleBoard(level: level, player: .guest)
  board.marble = .init(position: MarbleBoard.centre(of: board.half.key))
  #expect(board.advance(by: 0.01, acceleration: .zero) == .foundKey)
  #expect(board.advance(by: 0.01, acceleration: .zero) == nil)
  let count = board.walls.count
  board.setGate(open: true)
  #expect(board.walls.count == count - 1)
  board.marble = .init(position: MarbleBoard.centre(of: level.exit))
  #expect(board.advance(by: 0.01, acceleration: .zero) == .foundExit)
  #expect(board.marble == nil)
}
