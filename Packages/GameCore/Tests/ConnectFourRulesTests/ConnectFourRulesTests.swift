import Foundation
import GameCore
import Testing

@testable import ConnectFourRules

private typealias Rules = ConnectFourRules
private typealias Place = ConnectFourRules.Place

/// Plays the columns in turn, starting with the host.
private func game(_ columns: [Int]) throws -> Rules.State {
  var state = Rules.initial(seed: 0, firstPlayer: .host)
  for column in columns {
    try Rules.apply(.init(column: column), by: state.turn, to: &state)
  }
  return state
}

private func expectRefused(_ column: Int, by player: Player, in state: Rules.State) {
  var copy = state
  #expect(throws: MoveError.self) { try Rules.apply(.init(column: column), by: player, to: &copy) }
  #expect(copy == state)
}

@Test("S19-01: discs land on top of each other, and other moves are refused")
func dropping() throws {
  let state = try game([3, 3, 0, 3])
  let view = Rules.view(of: state, for: .guest)
  #expect(view.grid.columns == [[.host], [], [], [.host, .guest, .guest], [], [], []])
  #expect(view.last == Place(column: 3, row: 2) && view.turn == .host)
  #expect(view == Rules.view(of: state, for: .host))

  expectRefused(1, by: .guest, in: state)  // out of turn
  for column in [-1, 7, .max, .min] { expectRefused(column, by: .host, in: state) }
  let full = try game([2, 2, 2, 2, 2, 2])
  #expect(full.grid.openColumns == [0, 1, 3, 4, 5, 6])
  expectRefused(2, by: .host, in: full)
}

@Test("S19-02: four in a row wins in every direction, and a full grid is a draw")
func endings() throws {
  let wins: [([Int], [Place])] = [
    ([0, 0, 1, 1, 2, 2, 3], (0..<4).map { Place(column: $0, row: 0) }),
    ([5, 0, 5, 0, 5, 0, 5], (0..<4).map { Place(column: 5, row: $0) }),
    ([0, 1, 1, 2, 2, 3, 2, 3, 3, 6, 3], (0..<4).map { Place(column: $0, row: $0) }),
    ([6, 5, 5, 4, 4, 3, 4, 3, 3, 0, 3], (0..<4).map { Place(column: 6 - $0, row: $0) }),
  ]
  for (columns, line) in wins {
    let before = try game(Array(columns.dropLast()))
    #expect(Rules.outcome(of: before) == nil)
    #expect(Rules.view(of: before, for: .host).winningLine.isEmpty)
    let state = try game(columns)
    #expect(Rules.outcome(of: state) == .win(.host), "\(columns)")
    #expect(Set(Rules.view(of: state, for: .guest).winningLine) == Set(line))
    #expect(Rules.isPossible(state))
    expectRefused(6, by: .guest, in: state)
  }

  // The top of one column and the bottom of the next are not in a row.
  let apart = try game([0, 1, 1, 2, 0, 0, 0, 6, 0, 6, 0])
  #expect(Rules.outcome(of: apart) == nil)

  // Two lines at once, with the disc in the middle of both.
  let double = try game([0, 0, 1, 1, 2, 2, 6, 6, 5, 5, 4, 4, 3])
  #expect(Rules.view(of: double, for: .host).winningLine.count == 7)

  // Columns in this order fill the grid without four in a row.
  let columns = [0, 1, 0, 1, 1, 0, 1, 0, 0, 1, 0, 1]
  var all = columns + columns.map { $0 + 2 } + columns.map { $0 + 4 }
  all += Array(repeating: 6, count: 6)
  let draw = try game(all)
  #expect(draw.grid.isFull && Rules.outcome(of: draw) == .draw)
}

/// Every line of four, looked up one by one.
private func hasFour(_ grid: Rules.Grid, _ player: Player) -> Bool {
  (0..<7).contains { column in
    (0..<6).contains { row in
      [(1, 0), (0, 1), (1, 1), (1, -1)].contains { right, up in
        (0..<4).allSatisfy {
          grid[Place(column: column + $0 * right, row: row + $0 * up)] == player
        }
      }
    }
  }
}

@Test("S19-03: 10,000 random seeded games finish, and the winner is always the one with four")
func randomGames() throws {
  var results: [Outcome] = []
  for seed in 0..<10_000 {
    var generator = SplitMix64(seed: UInt64(seed))
    var state = Rules.initial(seed: 0, firstPlayer: seed.isMultiple(of: 2) ? .host : .guest)
    while Rules.outcome(of: state) == nil {
      #expect(!hasFour(state.grid, .host) && !hasFour(state.grid, .guest))
      #expect(Rules.isPossible(state))
      let column = generator.pick(state.grid.openColumns) ?? -1
      try Rules.apply(.init(column: column), by: state.turn, to: &state)
      let position = ConnectFourPosition(state.grid, turn: state.turn)
      #expect(position.isLost == hasFour(state.grid, state.turn.other))
    }
    let outcome = try #require(Rules.outcome(of: state))
    for player in Player.allCases {
      #expect(hasFour(state.grid, player) == (outcome == .win(player)))
    }
    if outcome == .draw { #expect(state.grid.isFull) }
    results.append(outcome)
  }
  #expect(results.contains(.draw) && results.contains(.win(.guest)))
}

@Test("S19-01: damaged grids are refused, and saved ones survive")
func damaged() throws {
  let state = try game([3, 3, 0, 3, 4])
  let data = try JSONEncoder().encode(state)
  #expect(try JSONDecoder().decode(Rules.State.self, from: data) == state)
  for columns in [
    "[]", "[[],[],[],[],[],[]]",
    "[[],[],[],[],[],[],[\"host\",\"host\",\"host\",\"host\",\"host\",\"host\",\"host\"]]",
  ] {
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode(Rules.Grid.self, from: Data(columns.utf8))
    }
  }

  // A view from the other phone, with a place that is not in the grid.
  let view = String(
    decoding: try JSONEncoder().encode(Rules.view(of: state, for: .guest)), as: UTF8.self)
  #expect(try JSONDecoder().decode(Rules.PlayerView.self, from: Data(view.utf8)).last != nil)
  for column in ["9223372036854775807", "-1", "7"] {
    let wrong = view.replacing("\"column\":4", with: "\"column\":\(column)")
    #expect(wrong != view)
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode(Rules.PlayerView.self, from: Data(wrong.utf8))
    }
  }

  #expect(Rules.isPossible(Rules.initial(seed: 0, firstPlayer: .guest)))
  var wrong = state
  wrong.last = nil
  #expect(!Rules.isPossible(wrong))
  wrong.last = Place(column: 99, row: -4)
  #expect(!Rules.isPossible(wrong) && Rules.outcome(of: wrong) == nil)
  wrong.last = Place(column: 3, row: 0)
  #expect(!Rules.isPossible(wrong))
  wrong = state
  wrong.turn = .host
  #expect(!Rules.isPossible(wrong))

  // Four in a row that the last disc has nothing to do with.
  wrong = try game([0, 6, 0, 6, 0, 5])
  _ = wrong.grid.drop(.host, in: 0)
  _ = wrong.grid.drop(.guest, in: 3)
  wrong.last = Place(column: 3, row: 0)
  #expect(!Rules.isPossible(wrong))
}
