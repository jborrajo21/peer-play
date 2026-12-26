import Foundation
import GameCore
import Testing

@testable import BattleshipsRules

private typealias Rules = BattleshipsRules

/// One ship per row, from the left edge.
private let rows = zip(Fleet.lengths, 0...).map { length, y in
  Ship(origin: Cell(x: 0, y: y), length: length, isVertical: false)
}

private func started(first: Player = .host) throws -> Rules.State {
  var state = Rules.initial(seed: 0, firstPlayer: first)
  try Rules.apply(.placeFleet(rows), by: .guest, to: &state)
  try Rules.apply(.placeFleet(rows), by: .host, to: &state)
  return state
}

private func encoded(_ view: Rules.PlayerView) throws -> Data {
  let encoder = JSONEncoder()
  encoder.outputFormatting = .sortedKeys
  return try encoder.encode(view)
}

private func expectRefused(_ move: Rules.Move, by player: Player, in state: Rules.State) {
  var copy = state
  #expect(throws: MoveError.self) { try Rules.apply(move, by: player, to: &copy) }
  #expect(copy == state)
}

@Test("S3-01: invalid fleets are refused")
func placement() throws {
  let empty = Rules.initial(seed: 0, firstPlayer: .host)
  func changed(_ index: Int, to ship: Ship) -> [Ship] {
    var fleet = rows
    fleet[index] = ship
    return fleet
  }
  let invalid = [
    changed(1, to: Ship(origin: Cell(x: 0, y: 0), length: 4, isVertical: true)),  // overlaps
    changed(0, to: Ship(origin: Cell(x: 6, y: 0), length: 5, isVertical: false)),  // right edge
    changed(0, to: Ship(origin: Cell(x: 9, y: 6), length: 5, isVertical: true)),  // bottom edge
    changed(0, to: Ship(origin: Cell(x: -1, y: 9), length: 5, isVertical: false)),
    changed(0, to: Ship(origin: Cell(x: .max, y: 9), length: 5, isVertical: false)),
    Array(rows.dropLast()),  // missing
    rows + [Ship(origin: Cell(x: 0, y: 9), length: 2, isVertical: false)],  // extra
    changed(0, to: Ship(origin: Cell(x: 0, y: 9), length: 4, isVertical: false)),  // wrong size
    changed(0, to: Ship(origin: Cell(x: 0, y: 9), length: -5, isVertical: false)),
    [],
  ]
  for fleet in invalid { expectRefused(.placeFleet(fleet), by: .host, in: empty) }

  var state = empty
  try Rules.apply(.placeFleet(rows), by: .host, to: &state)
  expectRefused(.placeFleet(rows), by: .host, in: state)  // only once
}

@Test("S3-02: shots out of turn, repeated, off the board or too early are refused")
func badShots() throws {
  var early = Rules.initial(seed: 0, firstPlayer: .host)
  expectRefused(.fire(Cell(x: 0, y: 0)), by: .host, in: early)
  try Rules.apply(.placeFleet(rows), by: .host, to: &early)
  expectRefused(.fire(Cell(x: 0, y: 0)), by: .host, in: early)

  var state = try started()
  expectRefused(.fire(Cell(x: 0, y: 0)), by: .guest, in: state)
  for cell in [Cell(x: 10, y: 0), Cell(x: 0, y: 10), Cell(x: -1, y: 0), Cell(x: 0, y: -1)] {
    expectRefused(.fire(cell), by: .host, in: state)
  }
  try Rules.apply(.fire(Cell(x: 0, y: 0)), by: .host, to: &state)
  expectRefused(.fire(Cell(x: 0, y: 0)), by: .host, in: state)
}

@Test("S3-03: hit, miss, sunk and the winner are reported correctly")
func results() throws {
  var state = try started()
  func fire(_ x: Int, _ y: Int) throws -> Rules.ShotResult? {
    try Rules.apply(.fire(Cell(x: x, y: y)), by: .host, to: &state)
    return Rules.view(of: state, for: .host).myShots.last?.result
  }
  #expect(try fire(0, 4) == .hit)
  #expect(try fire(1, 4) == .sunk)
  var view = Rules.view(of: state, for: .host)
  #expect(view.myShots.map(\.result) == [.sunk, .sunk])
  #expect(view.sunkShips == [rows[4]])
  #expect(Rules.view(of: state, for: .guest).opponentShots == view.myShots)

  for ship in rows.prefix(4) {
    for cell in ship.cells {
      #expect(Rules.outcome(of: state) == nil)
      #expect(Rules.view(of: state, for: .host).revealedFleet == nil)
      _ = try fire(cell.x, cell.y)
    }
  }
  #expect(Rules.outcome(of: state) == .win(.host))
  view = Rules.view(of: state, for: .guest)
  #expect(view.revealedFleet == rows)
  expectRefused(.fire(Cell(x: 9, y: 9)), by: .host, in: state)

  var missed = try started()
  try Rules.apply(.fire(Cell(x: 9, y: 9)), by: .host, to: &missed)
  #expect(Rules.view(of: missed, for: .host).myShots.last?.result == .miss)
}

@Test("S3-09: a hit or a sinking gives another shot, and a miss passes the turn")
func turns() throws {
  var state = try started()
  try Rules.apply(.fire(Cell(x: 0, y: 4)), by: .host, to: &state)
  #expect(state.turn == .host)
  try Rules.apply(.fire(Cell(x: 1, y: 4)), by: .host, to: &state)  // sinks it
  #expect(state.turn == .host)
  try Rules.apply(.fire(Cell(x: 9, y: 9)), by: .host, to: &state)
  #expect(state.turn == .guest)
}

/// Every place where a ship of this length fits on the board.
private func placements(of length: Int) -> [Ship] {
  Cell.all.flatMap { cell in
    [true, false].map { Ship(origin: cell, length: length, isVertical: $0) }
  }.filter { $0.cells.allSatisfy(\.isOnBoard) }
}

@Test("S3-04: leak test, the guest's view depends only on what its shots revealed")
func leaks() throws {
  var compared = 0
  var positionsWithSeveralSunk = 0
  var movedHitShips = 0
  for seed in 0..<1_000 {
    var generator = SplitMix64(seed: UInt64(seed))
    var state = Rules.initial(seed: 0, firstPlayer: .guest)
    let fleet = Fleet.random(using: &generator)
    try Rules.apply(.placeFleet(fleet), by: .host, to: &state)
    try Rules.apply(.placeFleet(Fleet.random(using: &generator)), by: .guest, to: &state)

    // The guest knows where to aim half of the time, so that ships are hit and sunk.
    let targets = Set(fleet.flatMap(\.cells))
    for _ in 0..<generator.next(below: 50) where Rules.outcome(of: state) == nil {
      let player = state.turn
      var cells = Cell.all.filter { !state.shots[player]!.contains($0) }
      generator.shuffle(&cells)
      let aimed = player == .guest && generator.next(below: 2) == 0
      let cell = (aimed ? cells.first(where: targets.contains) : nil) ?? cells[0]
      try Rules.apply(.fire(cell), by: player, to: &state)
    }
    guard Rules.outcome(of: state) == nil else { continue }
    let view = try encoded(Rules.view(of: state, for: .guest))

    // Other fleets that would have answered every shot in the same way: the sunk ships stay,
    // and the rest go anywhere that explains the same hits and misses without sinking.
    let shots = Set(state.shots[.guest]!)
    let sunk = fleet.filter { shots.isSuperset(of: $0.cells) }
    let afloat = fleet.filter { !shots.isSuperset(of: $0.cells) }
    let openHits = shots.intersection(afloat.flatMap(\.cells))
    let misses = shots.subtracting(targets)
    if sunk.count > 1 { positionsWithSeveralSunk += 1 }
    let choices = afloat.map { ship in
      placements(of: ship.length).filter {
        misses.isDisjoint(with: $0.cells) && !shots.isSuperset(of: $0.cells)
      }
    }
    for _ in 0..<60 {
      var other = sunk + choices.map { $0[generator.next(below: $0.count)] }
      guard Fleet.isValid(other),
        shots.intersection(other.dropFirst(sunk.count).flatMap(\.cells)) == openHits
      else { continue }
      if !openHits.isEmpty { movedHitShips += 1 }
      generator.shuffle(&other)
      var changed = state
      changed.fleets[.host] = other
      #expect(try encoded(Rules.view(of: changed, for: .guest)) == view)
      compared += 1
    }
    // The order in which ships were placed is not public either.
    var reordered = state
    reordered.fleets[.host] = fleet.reversed()
    #expect(try encoded(Rules.view(of: reordered, for: .guest)) == view)
  }
  // The test means little unless it covered the interesting cases.
  #expect(compared >= 1_000)
  #expect(positionsWithSeveralSunk >= 100)
  #expect(movedHitShips >= 100)
}

@Test func damagedShipsDoNotCrash() {
  for value in [Int.max, .min, -1] {
    let ship = Ship(origin: Cell(x: value, y: value), length: value, isVertical: false)
    #expect(ship.cells.count <= Cell.boardSize)
    #expect(Ship(origin: ship.origin, length: 5, isVertical: true).cells.count == 5)
  }
}

@Test(arguments: Player.allCases) func theFirstPlayerFiresFirst(first: Player) throws {
  let state = try started(first: first)
  #expect(Rules.view(of: state, for: .host).turn == first)
  expectRefused(.fire(Cell(x: 0, y: 0)), by: first.other, in: state)
}

@Test("S3-05: 1,000 random games all finish with one winner")
func randomGames() throws {
  var wins = [Player.host: 0, .guest: 0]
  for seed in 0..<1_000 {
    var generator = SplitMix64(seed: UInt64(seed))
    var state = Rules.initial(seed: 0, firstPlayer: seed.isMultiple(of: 2) ? .host : .guest)
    var cells = [Player.host: Cell.all, .guest: Cell.all]
    for player in Player.allCases {
      try Rules.apply(.placeFleet(Fleet.random(using: &generator)), by: player, to: &state)
      generator.shuffle(&cells[player]!)
    }
    var shots = 0
    while Rules.outcome(of: state) == nil {
      let player = state.turn
      try Rules.apply(.fire(cells[player]!.removeLast()), by: player, to: &state)
      shots += 1
      try #require(shots <= 200)
    }
    guard case .win(let winner) = Rules.outcome(of: state) else { continue }
    wins[winner]! += 1
    // Exactly one fleet is completely sunk.
    #expect(Rules.view(of: state, for: winner).sunkShips.count == 5)
    #expect(Rules.view(of: state, for: winner.other).sunkShips.count < 5)
  }
  #expect(wins[.host]! + wins[.guest]! == 1_000)
  #expect(wins.values.allSatisfy { $0 > 300 })
}
