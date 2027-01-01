import Foundation
import GameCore
import Testing

@testable import PoolRules

private typealias Rules = PoolRules

/// A position after the break, in which the host has the solids unless the table is open.
private func position(
  _ places: [Int: Vector], solids: Player? = .host, turn: Player = .host,
  placing: Rules.Placing = .none
) -> Rules.State {
  var state = Rules.initial(seed: 0, firstPlayer: turn)
  let first = Rules.Record(
    number: 1, player: turn, balls: state.balls, shot: .init(angle: 0, power: 1), pocketed: [],
    foul: nil)
  (state.balls, state.solids, state.placing) = (balls(places), solids, placing)
  (state.isBreak, state.last) = (false, first)
  return state
}

/// Shoots from the cue ball towards a place, and lets the balls come to rest.
private func shoot(
  _ state: inout Rules.State, at end: Vector, power: Double = 0.5, cueBall: Vector? = nil
) throws {
  let start = try #require(cueBall ?? state.balls[0])
  try Rules.apply(
    .shoot(aim(from: start, at: end, power: power), cueBall: cueBall), by: state.turn, to: &state)
  #expect(Rules.outcome(of: state) == nil && Rules.view(of: state, for: .host).isRolling)
  while state.rolling > 0 { _ = Rules.advance(&state, by: .milliseconds(100)) { 0 } }
}

private func expectRefused(_ move: Rules.Move, by player: Player, in state: Rules.State) {
  var copy = state
  #expect(throws: MoveError.self) { try Rules.apply(move, by: player, to: &copy) }
  #expect(copy == state)
}

/// Far from everything.
private let away: [Int: Vector] = [
  2: Vector(0.9, 1.7), 10: Vector(0.1, 1.7), 8: Vector(0.5, 1.95),
]
private let corner = Vector(0.03, 0.03)

@Test("S22-03: the rack has the 8 in the middle and both groups in the corners at the back")
func rack() {
  var racks: Set<String> = []
  for seed in 0..<100 {
    let state = Rules.initial(seed: UInt64(seed), firstPlayer: .guest)
    let table = state.balls
    #expect(Rules.isPossible(state) && table.numbers == Array(0...15))
    let back = (1...15).sorted { table[$0]!.y < table[$1]!.y }.prefix(5)
      .sorted { table[$0]!.x < table[$1]!.x }
    #expect(Rules.Group(of: back[0]) != Rules.Group(of: back[4]))
    let middle = (table[back[0]]!.x + table[back[4]]!.x) / 2
    #expect(abs(table[8]!.x - middle) < 0.001 && !back.contains(8))
    racks.insert(back.description)
  }
  #expect(racks.count > 50)
}

@Test("S22-03: the first ball pocketed after the break decides the groups, and its player goes on")
func groups() throws {
  var open = position(
    away.merging([0: Vector(0.3, 0.3), 12: Vector(0.15, 0.15)]) { $1 }, solids: nil)
  #expect(Rules.view(of: open, for: .host).targets == [2, 10, 12])
  try shoot(&open, at: corner)
  #expect(open.last?.pocketed.first == 12 && open.last?.foul == nil)
  #expect(open.solids == .guest && open.turn == .host)
  let view = Rules.view(of: open, for: .guest)
  #expect(view.group(of: .host) == .stripes && view.left(of: .host) == [10])
  #expect(view.group(of: .guest) == .solids && view.left(of: .guest) == [2])

  // Missing passes the turn on, and leaves the table open.
  var miss = position(
    away.merging([0: Vector(0.5, 0.5), 12: Vector(0.5, 0.3)]) { $1 }, solids: nil)
  try shoot(&miss, at: Vector(0.5, 0))
  #expect(miss.last?.foul == nil && miss.solids == nil && miss.turn == .guest)
  #expect(miss.placing == .none)

  // Only a ball of the other group: it stays down, and the turn passes on.
  var wrong = position(
    away.merging([0: Vector(0.32, 0.32), 1: Vector(0.25, 0.25), 12: Vector(0.1, 0.1)]) { $1 })
  try shoot(&wrong, at: corner, power: 0.35)
  #expect(
    wrong.last?.foul == nil && wrong.last?.pocketed == [12], "\(String(describing: wrong.last))")
  #expect(wrong.turn == .guest)
}

@Test("S22-04: each foul is noticed, and gives the other player the cue ball")
func fouls() throws {
  let cases: [(Rules.Foul, [Int: Vector], Vector, Double)] = [
    (.cueBallPocketed, [0: Vector(0.3, 0.3), 1: Vector(0.7, 1.1)], corner, 0.5),
    (.nothingHit, [0: Vector(0.5, 0.5), 1: Vector(0.7, 1.1)], Vector(0.5, 0.3), 0.1),
    (.wrongBallFirst, [0: Vector(0.5, 0.5), 9: Vector(0.5, 0.3)], Vector(0.5, 0), 0.5),
    (.wrongBallFirst, [0: Vector(0.5, 1.5)], Vector(0.5, 2), 0.5),  // the 8 too early
    (.noCushion, [0: Vector(0.5, 1.07), 1: Vector(0.5, 1)], Vector(0.5, 0), 0.05),
  ]
  for (foul, places, goal, power) in cases {
    var state = position(away.merging(places) { $1 })
    try shoot(&state, at: goal, power: power)
    #expect(state.last?.foul == foul)
    #expect(state.turn == .guest && state.placing == .anywhere && state.winner == nil)
    #expect(state.balls[0] != nil && Rules.isPossible(state))

    // The other player may put the cue ball anywhere, but not on another ball.
    let shot = PoolTable.Shot(angle: 0, power: 0.2)
    for place in [
      // In or at a pocket.
      Vector(0.04, 0.04), Vector(0.97, 1.97), Vector(PoolTable.radius, 1),
      away[2]!, Vector(0.9 + PoolTable.radius, 1.7), Vector(0, 1), Vector(.nan, 1), Vector(0.5, 3),
    ] {
      expectRefused(.shoot(shot, cueBall: place), by: .guest, in: state)
    }
    try shoot(&state, at: Vector(1, 0.8), power: 0.2, cueBall: Vector(0.6, 0.8))
    #expect(state.last?.balls[0] == Vector(0.6, 0.8))
  }
}

@Test("S22-04: moves out of turn, during a shot or without the right to place are refused")
func refused() throws {
  let shot = PoolTable.Shot(angle: 1, power: 0.5)
  var state = Rules.initial(seed: 4, firstPlayer: .host)
  expectRefused(.shoot(shot, cueBall: nil), by: .guest, in: state)
  // Before the break, only behind the line.
  expectRefused(.shoot(shot, cueBall: Vector(0.5, 1.4)), by: .host, in: state)
  for angle in [Double.nan, .infinity, 1_000] {
    expectRefused(.shoot(.init(angle: angle, power: 1), cueBall: nil), by: .host, in: state)
  }
  for power in [Double.nan, -0.1, 1.1] {
    expectRefused(.shoot(.init(angle: 0, power: power), cueBall: nil), by: .host, in: state)
  }
  try Rules.apply(
    .shoot(.init(angle: -.pi / 2, power: 1), cueBall: Vector(0.45, 1.6)), by: .host, to: &state)
  for player in Player.pair {  // still rolling
    expectRefused(.shoot(shot, cueBall: nil), by: player, in: state)
  }
  #expect(!Rules.advance(&state, by: .milliseconds(100)) { 0 })
  #expect(Rules.advance(&state, by: .seconds(30)) { 0 } && state.rolling == 0)
  #expect(!Rules.advance(&state, by: .seconds(30)) { 0 })
  let normal = position(away.merging([0: Vector(0.5, 0.5)]) { $1 })
  expectRefused(.shoot(shot, cueBall: Vector(0.4, 0.4)), by: .host, in: normal)
}

@Test("S22-04: a cue ball next to a pocket may stay there, and somebody can always play")
func odd() throws {
  let place = Vector(0.055, 0.035)
  var state = position([0: place, 2: Vector(0.5, 0.5), 8: Vector(0.5, 1.5)], placing: .anywhere)
  #expect(PoolTable.isAtPocket(place))
  try shoot(&state, at: Vector(0.5, 0.5), cueBall: place)
  #expect(state.last?.balls[0] == place)

  // Everything but the 8 went in on the break and with fouls.
  let empty = position([0: Vector(0.5, 1.5), 8: Vector(0.5, 0.5)], solids: nil)
  let view = Rules.view(of: empty, for: .host)
  #expect(view.targets == [8])
  var generator = SplitMix64(seed: 1)
  #expect(
    Rules.computerMove(in: view, for: .host, difficulty: .easy, using: &generator) != nil)
}

@Test("S22-05: the 8 wins after all others, and loses too early or with a foul")
func theEight() throws {
  let last: [Int: Vector] = [0: Vector(0.3, 0.3), 8: Vector(0.15, 0.15), 10: Vector(0.1, 1.7)]
  var won = position(last)
  #expect(Rules.view(of: won, for: .host).targets == [8])
  // Softly, so that the cue ball does not follow.
  try shoot(&won, at: corner, power: 0.2)
  #expect(won.last?.pocketed == [8] && Rules.outcome(of: won) == .win(.host))
  #expect(Rules.isPossible(won))
  expectRefused(.shoot(.init(angle: 0, power: 1), cueBall: nil), by: won.turn, in: won)

  // The host still has the 2.
  var early = position(last.merging([2: Vector(0.9, 1.7)]) { $1 })
  try shoot(&early, at: corner, power: 0.2)
  #expect(Rules.outcome(of: early) == .win(.guest))

  // The last own ball and the 8 in one shot are too early as well.
  var both = position([
    0: Vector(0.32, 0.32), 1: Vector(0.25, 0.25), 8: Vector(0.1, 0.1), 10: Vector(0.1, 1.7),
  ])
  try shoot(&both, at: corner, power: 0.35)
  #expect(both.last?.pocketed.contains(8) == true && Rules.outcome(of: both) == .win(.guest))

  // Both the 8 and the cue ball. That takes a lucky shot, so look for one.
  var scratched = false
  var generator = SplitMix64(seed: 8)
  for _ in 0..<20_000 where !scratched {
    let start = Vector(0.1 + 0.8 * generator.fraction(), 0.1 + 0.8 * generator.fraction())
    var state = position([0: start, 8: Vector(0.12, 0.1), 10: Vector(0.1, 1.7)])
    guard state.balls.isFree(start) else { continue }
    let goal = Vector(0.12 + generator.error(0.05), 0.1 + generator.error(0.05))
    let shot = aim(from: start, at: goal, power: 0.6)
    guard Set(PoolTable.run(shot, on: state.balls).pocketed) == [0, 8] else { continue }
    scratched = true
    try shoot(&state, at: goal, power: 0.6)
    #expect(state.last?.foul == .cueBallPocketed)
    #expect(Rules.outcome(of: state) == .win(.guest) && Rules.isPossible(state))
  }
  #expect(scratched)
}

@Test("S22-05: on the break, the 8 comes back and nobody gets a group")
func eightOnTheBreak() throws {
  // No real rack, but the first shot of a match all the same.
  var state = Rules.initial(seed: 0, firstPlayer: .host)
  state.balls[8] = nil
  state.balls[1] = nil
  let spot = state.balls.freePlace(near: PoolTable.footSpot, for: 8)
  #expect(state.balls.isFree(spot, for: 8))
  state.balls = balls([0: Vector(0.3, 1.7), 8: Vector(0.15, 1.85), 3: Vector(0.5, 0.5)])
  try shoot(&state, at: Vector(0.03, 1.97), power: 0.3)
  #expect(state.last?.pocketed.contains(8) == true && state.winner == nil)
  let back = try #require(state.balls[8])
  // The 3 lies on its spot, so it goes next to it.
  #expect(back.x == 0.5 && abs(abs(back.y - 0.5) - 2 * PoolTable.radius) < 0.01)
  #expect(state.solids == nil && Rules.isPossible(state))
}

@Test("S22-06: 1,000 random seeded matches finish, always in a possible position")
func randomMatches() async throws {
  try await withThrowingTaskGroup(of: Void.self) { group in
    for seed in 0..<1_000 {
      group.addTask {
        var generator = SplitMix64(seed: UInt64(seed))
        var state = Rules.initial(seed: generator.next(), firstPlayer: .host)
        var shots = 0
        while Rules.outcome(of: state) == nil {
          let place = state.placing == .none ? nil : state.balls[0]
          let shot = PoolTable.Shot(angle: generator.fraction() * 7, power: generator.fraction())
          let player = state.turn
          try Rules.apply(.shoot(shot, cueBall: place), by: player, to: &state)
          _ = Rules.advance(&state, by: .seconds(60)) { 0 }
          shots += 1
          try #require(Rules.isPossible(state), "seed \(seed), shot \(shots)")
          #expect(state.last?.number == shots)
          if state.last?.foul != nil { #expect(state.winner != nil || state.turn == player.other) }
          try #require(shots < 3_000)
        }
        #expect(state.balls[8] == nil)
      }
    }
    try await group.waitForAll()
  }
}

@Test("S22-06: damaged tables, shots and saved games are refused")
func damaged() throws {
  var state = Rules.initial(seed: 1, firstPlayer: .host)
  let start = state
  #expect(try JSONDecoder().decode(Rules.State.self, from: JSONEncoder().encode(state)) == state)
  try shoot(&state, at: PoolTable.footSpot, power: 1)
  #expect(try JSONDecoder().decode(Rules.State.self, from: JSONEncoder().encode(state)) == state)
  #expect(Rules.isPossible(state))

  func refuses<T: Codable>(_ value: T) throws {
    let data = try JSONEncoder().encode(value)
    #expect(throws: DecodingError.self) { try JSONDecoder().decode(T.self, from: data) }
  }
  try refuses(PoolTable.Balls([]))
  try refuses(PoolTable.Balls(Array(repeating: Vector(5, 5), count: 16)))
  try refuses(PoolTable.Shot(angle: 0, power: 7))
  try refuses(PoolTable.Shot(angle: 1e9, power: 0))

  func expectImpossible(_ start: Rules.State, _ change: (inout Rules.State) -> Void) {
    var wrong = start
    change(&wrong)
    #expect(!Rules.isPossible(wrong))
  }
  expectImpossible(start) { $0.balls[0] = nil }
  expectImpossible(start) { $0.balls[0] = Vector(0.5, 1.2) }
  expectImpossible(start) { $0.balls[5] = nil }
  expectImpossible(start) { $0.solids = .host }
  expectImpossible(state) { $0.balls[8] = nil }
  expectImpossible(state) { $0.winner = .host }
  expectImpossible(state) { $0.rolling = .nan }
  expectImpossible(state) { $0.rolling = 1_000 }
  expectImpossible(state) { $0.balls[3] = $0.balls[8] }
  expectImpossible(state) { $0.last = nil }
}

// MARK: Two against two

@Test("S34-01: turns go round the table, and a pair shares its group and the 8")
func pairs() throws {
  func table(
    _ places: [Int: Vector], solids: Player? = .host, turn: Player
  ) -> Rules.State {
    var state = position(places, solids: solids, turn: turn)
    state.players = Player.table(of: 4)
    return state
  }
  let near: [Int: Vector] = [0: Vector(0.3, 0.3), 2: Vector(0.15, 0.15)]

  // The third has the solids with the host, goes on after an own ball, and then it is the fourth.
  var state = table(
    away.merging(near) { $1 }.merging([3: Vector(0.9, 1.5)]) { $1 }, turn: .third)
  let view = Rules.view(of: state, for: .guest)
  #expect(view.targets == [2, 3] && view.group(of: .host) == .solids)
  #expect(view.group(of: .third) == .solids && view.group(of: .fourth) == .stripes)
  try shoot(&state, at: corner, power: 0.2)
  #expect(state.last?.pocketed == [2] && state.turn == .third)
  try shoot(&state, at: Vector(0.9, 1.5), power: 0)
  #expect(state.turn == .fourth && state.last?.foul != nil && state.placing == .anywhere)
  expectRefused(.shoot(.init(angle: 0, power: 1), cueBall: nil), by: .guest, in: state)
  try shoot(&state, at: Vector(0.5, 0.5), power: 0, cueBall: Vector(0.5, 0.8))
  #expect(state.turn == .host)

  // The first ball decides for both.
  var open = table(away.merging(near) { $1 }, solids: nil, turn: .fourth)
  try shoot(&open, at: corner, power: 0.2)
  #expect(open.solids == .guest && open.turn == .fourth && Rules.isPossible(open))

  let last: [Int: Vector] = [0: Vector(0.3, 0.3), 8: Vector(0.15, 0.15), 10: Vector(0.1, 1.7)]
  var won = table(last, turn: .third)
  try shoot(&won, at: corner, power: 0.2)
  #expect(Rules.outcome(of: won) == .winners([.host, .third]) && Rules.isPossible(won))
  // The stripes still have the 10.
  var lost = table(last, turn: .fourth)
  try shoot(&lost, at: corner, power: 0.2)
  #expect(Rules.outcome(of: lost) == .winners([.host, .third]))
}

@Test("S34-02: 300 random matches of four finish, always in a possible position")
func randomPairs() async throws {
  let winners = try await withThrowingTaskGroup(of: Outcome?.self) { group in
    for seed in 0..<300 {
      group.addTask {
        var generator = SplitMix64(seed: UInt64(seed))
        let first = Player.allCases[seed % 4]
        var state = Rules.initial(seed: generator.next(), firstPlayer: first, players: 4)
        #expect(state.turn == first)
        var shots = 0
        while Rules.outcome(of: state) == nil {
          let place = state.placing == .none ? nil : state.balls[0]
          let shot = PoolTable.Shot(angle: generator.fraction() * 7, power: generator.fraction())
          let player = state.turn
          try Rules.apply(.shoot(shot, cueBall: place), by: player, to: &state)
          #expect([player, state.players.next(after: player)].contains(state.turn))
          _ = Rules.advance(&state, by: .seconds(60)) { 0 }
          shots += 1
          try #require(Rules.isPossible(state) && shots < 3_000)
        }
        return Rules.outcome(of: state)
      }
    }
    return try await group.reduce(into: []) { $0.append($1) }
  }
  #expect(winners.count { $0 == .winners([.host, .third]) } > 90)
  #expect(winners.count { $0 == .winners([.guest, .fourth]) } > 90)

  var state = Rules.initial(seed: 1, firstPlayer: .host, players: 4)
  try shoot(&state, at: PoolTable.footSpot, power: 1)
  #expect(Rules.isPossible(state))
  for damage: (inout Rules.State) -> Void in [
    { $0.players = Player.table(of: 3) }, { $0.players = [] }, { $0.solids = .third },
    { ($0.players, $0.turn) = (Player.pair, .fourth) },
  ] {
    var copy = state
    damage(&copy)
    #expect(!Rules.isPossible(copy))
  }
}
