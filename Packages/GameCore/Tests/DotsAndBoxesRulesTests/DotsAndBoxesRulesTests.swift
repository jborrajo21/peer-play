import Foundation
import GameCore
import Testing

@testable import DotsAndBoxesRules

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
  #expect(Line.all.count == 60 && Set(Line.all).count == 60)
  #expect(Line.all.count(where: \.isHorizontal) == 30)
  #expect(Line.horizontal(row: 0, column: 0).boxes == [0])
  #expect(Line.horizontal(row: 1, column: 0).boxes == [0, 5])
  #expect(Line.horizontal(row: 5, column: 4).boxes == [24])
  #expect(Line.vertical(row: 0, column: 5).boxes == [4])
  #expect(Line.vertical(row: 2, column: 3).boxes == [12, 13])
  // Every box has four sides, and the lines at the edge belong to one box only.
  #expect(Line.all.reduce(0) { $0 + $1.boxes.count } == 100)
  for line in Line.all {
    let same =
      line.isHorizontal
      ? Line.horizontal(row: line.row, column: line.column)
      : .vertical(row: line.row, column: line.column)
    #expect(same == line)
    let isAtEdge =
      line.isHorizontal ? [0, 5].contains(line.row) : [0, 5].contains(line.column)
    #expect(line.boxes.count == (isAtEdge ? 1 : 2))
    for box in line.boxes { #expect(Rules.sides[box].contains(line)) }
  }
}

@Test("S20-02: the fourth side gives the box and another turn, and other moves are refused")
func boxes() throws {
  var state = Rules.initial(seed: 0, firstPlayer: .host)
  try draw(Array(Rules.sides[0].dropLast()), in: &state)
  #expect(state.turn == .guest && state.owners == .init())
  expectRefused(Rules.sides[0][3], by: .host, in: state)  // out of turn
  expectRefused(Rules.sides[0][0], by: .guest, in: state)  // already drawn
  try draw([Rules.sides[0][3]], in: &state)
  #expect(state.owners[0] == .guest && state.turn == .guest)
  let view = Rules.view(of: state, for: .host)
  #expect(view.score(of: .guest) == 1 && view.score(of: .host) == 0)
  #expect(view == Rules.view(of: state, for: .guest))

  // One line can finish two boxes, for a single turn more.
  var double = Rules.initial(seed: 0, firstPlayer: .host)
  let middle = Line.vertical(row: 0, column: 1)
  let others = Set(Rules.sides[0] + Rules.sides[1]).subtracting([middle])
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
    var lines = Line.all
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
  try draw(Rules.sides[7], in: &state)
  let data = try JSONEncoder().encode(state)
  #expect(try JSONDecoder().decode(Rules.State.self, from: data) == state)
  #expect(Rules.isPossible(state))
  for text in ["-1", "60", "\"a\""] {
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
