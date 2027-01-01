import Foundation
import GameCore
import Testing

@testable import DotsAndBoxesRules

private let grid = DotsAndBoxesRules.Grid.small

private typealias Rules = DotsAndBoxesRules
private typealias Line = DotsAndBoxesRules.Line

private func expectRefused(_ line: Line, by player: Player, in state: Rules.State) {
  var copy = state
  #expect(throws: MoveError.self) { try Rules.apply(.init(line: line), by: player, to: &copy) }
  #expect(copy == state)
}

/// Whoever's turn it is draws these lines.
private func draw(_ lines: [Line], in state: inout Rules.State) throws {
  for line in lines { try Rules.apply(.init(line: line), by: state.turn, to: &state) }
}

@Test("S20-01: 60 lines surround 25 boxes, and each line is a side of the right ones")
func lines() {
  #expect(grid.lines.count == 60 && Set(grid.lines).count == 60)
  #expect(grid.lines.count(where: grid.isHorizontal) == 30)
  #expect(grid.boxes(of: grid.horizontal(row: 0, column: 0)) == [0])
  #expect(grid.boxes(of: grid.horizontal(row: 1, column: 0)) == [0, 5])
  #expect(grid.boxes(of: grid.horizontal(row: 5, column: 4)) == [24])
  #expect(grid.boxes(of: grid.vertical(row: 0, column: 5)) == [4])
  #expect(grid.boxes(of: grid.vertical(row: 2, column: 3)) == [12, 13])
  // Every box has four sides, and the lines at the edge belong to one box only.
  #expect(grid.lines.reduce(0) { $0 + grid.boxes(of: $1).count } == 100)
  for line in grid.lines {
    let (row, column) = grid.start(of: line)
    let isHorizontal = grid.isHorizontal(line)
    let same =
      isHorizontal
      ? grid.horizontal(row: row, column: column) : grid.vertical(row: row, column: column)
    #expect(same == line)
    let isAtEdge = [0, 5].contains(isHorizontal ? row : column)
    #expect(grid.boxes(of: line).count == (isAtEdge ? 1 : 2))
    for box in grid.boxes(of: line) { #expect(grid.sides[box].contains(line)) }
  }
}

@Test("S20-02: the fourth side gives the box and another turn, and other moves are refused")
func boxes() throws {
  var state = Rules.initial(seed: 0, firstPlayer: .host)
  try draw(Array(grid.sides[0].dropLast()), in: &state)
  #expect(state.turn == .guest && state.owners == .init())
  expectRefused(grid.sides[0][3], by: .host, in: state)  // out of turn
  expectRefused(grid.sides[0][0], by: .guest, in: state)  // already drawn
  try draw([grid.sides[0][3]], in: &state)
  #expect(state.owners[0] == .guest && state.turn == .guest)
  let view = Rules.view(of: state, for: .host)
  #expect(view.score(of: .guest) == 1 && view.score(of: .host) == 0)
  #expect(view == Rules.view(of: state, for: .guest))

  // One line can finish two boxes, for a single turn more.
  var double = Rules.initial(seed: 0, firstPlayer: .host)
  let middle = grid.vertical(row: 0, column: 1)
  let others = Set(grid.sides[0] + grid.sides[1]).subtracting([middle])
  #expect(others.count == 6)
  try draw(others.sorted { $0.index < $1.index }, in: &double)
  #expect(double.turn == .host)
  try draw([middle], in: &double)
  #expect(double.owners[0] == .host && double.owners[1] == .host && double.turn == .host)
}

@Test("S20-03: 10,000 random seeded games end with every box taken and the right winner")
func randomGames() throws {
  var winners: Set<Player> = []
  for seed in 0..<10_000 {
    var generator = SplitMix64(seed: UInt64(seed))
    var state = Rules.initial(seed: 0, firstPlayer: .host)
    var lines = grid.lines
    generator.shuffle(&lines)
    for line in lines {
      #expect(Rules.outcome(of: state) == nil && Rules.isPossible(state))
      let (player, before) = (state.turn, state.owners.players.compactMap(\.self).count)
      try Rules.apply(.init(line: line), by: player, to: &state)
      let hasTaken = state.owners.players.compactMap(\.self).count > before
      #expect(state.turn == (hasTaken ? player : player.other))
    }
    let view = Rules.view(of: state, for: .host)
    let (host, guest) = (view.score(of: .host), view.score(of: .guest))
    #expect(host + guest == 25)
    let winner = host > guest ? Player.host : .guest
    #expect(Rules.outcome(of: state) == .win(winner))
    expectRefused(lines[0], by: state.turn, in: state)
    winners.insert(winner)
  }
  #expect(winners.count == 2)
}

@Test("S20-01: damaged lines and saved games are refused")
func damaged() throws {
  var state = Rules.initial(seed: 0, firstPlayer: .guest)
  try draw(grid.sides[7], in: &state)
  let data = try JSONEncoder().encode(state)
  #expect(try JSONDecoder().decode(Rules.State.self, from: data) == state)
  #expect(Rules.isPossible(state))
  // It exists only on the larger grid.
  expectRefused(DotsAndBoxesRules.Grid.large.lines[60], by: state.turn, in: state)
  for text in ["-1", "84", "\"a\""] {
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode(Line.self, from: Data(text.utf8))
    }
  }

  var wrong = state
  wrong.owners[7] = nil
  #expect(!Rules.isPossible(wrong))
  wrong = state
  wrong.owners[8] = .host
  #expect(!Rules.isPossible(wrong))
  // The other player's turn, or box.
  wrong = state
  wrong.turn = wrong.turn.other
  #expect(!Rules.isPossible(wrong))
  wrong = state
  wrong.owners[7] = wrong.owners[7]?.other
  #expect(!Rules.isPossible(wrong))
  wrong = state
  wrong.owners.players.removeLast()
  let short = try JSONEncoder().encode(Rules.view(of: wrong, for: .host))
  #expect(throws: DecodingError.self) {
    try JSONDecoder().decode(Rules.PlayerView.self, from: short)
  }
  wrong = state
  wrong.lines.append(wrong.lines[0])
  #expect(!Rules.isPossible(wrong))
}

// MARK: More than two

private let large = DotsAndBoxesRules.Grid.large

@Test("S33-01: three and four play on 36 boxes, whose 84 lines are sides of the right ones")
func largeGrid() {
  #expect(large.lines.count == 84 && large.lineCount == 84 && large.sides.count == 36)
  #expect(large.boxes(of: large.horizontal(row: 1, column: 2)) == [2, 8])
  #expect(large.boxes(of: large.vertical(row: 5, column: 6)) == [35])
  #expect(large.lines.reduce(0) { $0 + large.boxes(of: $1).count } == 144)
  for line in large.lines {
    let (row, column) = large.start(of: line)
    let same =
      large.isHorizontal(line)
      ? large.horizontal(row: row, column: column) : large.vertical(row: row, column: column)
    #expect(same == line)
  }
  #expect(Rules.view(of: Rules.initial(seed: 0, firstPlayer: .host), for: .host).grid.size == 5)
}

@Test("S33-02: turns go round the table, and a box gives another turn")
func table() throws {
  var state = Rules.initial(seed: 0, firstPlayer: .third, players: 4)
  expectRefused(large.lines[0], by: .host, in: state)
  try draw(Array(large.sides[0].dropLast()), in: &state)
  #expect(state.turn == .guest)
  try draw([large.sides[0][3]], in: &state)
  #expect(state.owners[0] == .guest && state.turn == .guest)
  try draw([large.sides[20][0]], in: &state)
  #expect(state.turn == .third && Rules.isPossible(state))
}

@Test("S33-03: 2,000 random games of 3 and 4 end with every box taken and the right winners")
func randomTables() throws {
  var (single, several) = (Set<Player>(), 0)
  for seed in 0..<2_000 {
    var generator = SplitMix64(seed: UInt64(seed))
    let players = Player.table(of: 3 + seed % 2)
    var state = Rules.initial(
      seed: 0, firstPlayer: players[generator.next(below: players.count)], players: players.count)
    var lines = large.lines
    generator.shuffle(&lines)
    for line in lines {
      #expect(Rules.outcome(of: state) == nil)
      if seed < 100 { #expect(Rules.isPossible(state)) }
      let (player, before) = (state.turn, state.owners.players.compactMap(\.self).count)
      try Rules.apply(.init(line: line), by: player, to: &state)
      let hasTaken = state.owners.players.compactMap(\.self).count > before
      #expect(state.turn == (hasTaken ? player : players.next(after: player)))
    }
    let scores = players.map(state.owners.count)
    #expect(scores.reduce(0, +) == 36 && Rules.isPossible(state))
    let best = players.filter { state.owners.count(of: $0) == scores.max() }
    switch Rules.outcome(of: state) {
    case .win(let winner):
      #expect(best == [winner])
      single.insert(winner)
    case .winners(let winners):
      #expect(winners == best && best.count > 1 && best.count < players.count)
      several += 1
    default: #expect(best == players)
    }
  }
  #expect(single.count == 4)
  #expect(several > 20)
}

@Test("S33-03: damaged games of three are refused")
func damagedTables() throws {
  var state = Rules.initial(seed: 0, firstPlayer: .guest, players: 3)
  try draw(large.sides[7], in: &state)
  #expect(Rules.isPossible(state))
  for damage: (inout Rules.State) -> Void in [
    { $0.turn = .fourth }, { $0.players = Player.pair },
    { $0.players = [] }, { $0.owners = .init() }, { $0.owners[7] = .fourth },
  ] {
    var copy = state
    damage(&copy)
    #expect(!Rules.isPossible(copy))
  }
}
