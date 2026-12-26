import GameCore
import Testing

@testable import CheckersRules

private typealias Rules = CheckersRules
private typealias Piece = CheckersRules.Piece

private func s(_ row: Int, _ column: Int) -> Square { Square(row: row, column: column) }
private func move(_ path: Square...) -> Rules.Move { Rules.Move(path: path) }

private func position(
  host: [Square] = [], hostKings: [Square] = [], guest: [Square] = [], guestKings: [Square] = [],
  turn: Player = .host, quietMoves: Int = 0
) -> Rules.State {
  var state = Rules.State(
    board: Array(repeating: nil, count: 64), turn: turn, quietMoves: quietMoves)
  for square in host { state[square] = Piece(owner: .host) }
  for square in hostKings { state[square] = Piece(owner: .host, isKing: true) }
  for square in guest { state[square] = Piece(owner: .guest) }
  for square in guestKings { state[square] = Piece(owner: .guest, isKing: true) }
  return state
}

private func expectRefused(_ move: Rules.Move, by player: Player, in state: Rules.State) {
  var copy = state
  #expect(throws: MoveError.self) { try Rules.apply(move, by: player, to: &copy) }
  #expect(copy == state)
}

private func countPositions(_ state: Rules.State, depth: Int) -> Int {
  guard depth > 0 else { return 1 }
  return Rules.legalMoves(in: state).reduce(0) { total, move in
    var next = state
    Rules.perform(move, on: &next)
    return total + countPositions(next, depth: depth - 1)
  }
}

@Test("S4-01: move counts from the start are right", arguments: Player.allCases)
func moveCounts(first: Player) {
  let start = Rules.initial(seed: 0, firstPlayer: first)
  #expect((1...5).map { countPositions(start, depth: $0) } == [7, 49, 302, 1_469, 7_361])
}

@Test("S4-02: captures are mandatory and must be completed")
func mandatoryCaptures() throws {
  // (2,2) can jump twice; (0,6) could make a quiet move.
  let state = position(host: [s(2, 2), s(0, 6)], guest: [s(3, 3), s(5, 5), s(7, 1)])
  expectRefused(move(s(0, 6), s(1, 5)), by: .host, in: state)
  expectRefused(move(s(2, 2), s(3, 1)), by: .host, in: state)
  expectRefused(move(s(2, 2), s(4, 4)), by: .host, in: state)  // stops early
  #expect(Rules.legalMoves(in: state) == [move(s(2, 2), s(4, 4), s(6, 6))])

  var after = state
  try Rules.apply(move(s(2, 2), s(4, 4), s(6, 6)), by: .host, to: &after)
  #expect(after[s(3, 3)] == nil && after[s(5, 5)] == nil)
  #expect(after[s(6, 6)] == Piece(owner: .host))
  #expect(after.turn == .guest)

  // Any legal capture may be chosen, even a shorter one.
  let choice = position(host: [s(2, 2), s(2, 6)], guest: [s(3, 3), s(5, 5), s(3, 7), s(3, 5)])
  #expect(Rules.legalMoves(in: choice).contains(move(s(2, 6), s(4, 4), s(6, 6))))
  #expect(Rules.legalMoves(in: choice).contains(move(s(2, 2), s(4, 4), s(6, 6))))

  // Damaged or hostile paths are refused rather than crashing.
  for path in [[], [s(2, 2)], [s(99, 99), s(-1, 4)], [s(2, 2), s(2, 2)]] {
    expectRefused(Rules.Move(path: path), by: .host, in: state)
  }
  expectRefused(move(s(5, 5), s(4, 6)), by: .guest, in: state)  // out of turn
}

@Test("S4-03: a man capturing into the last row is crowned and stops")
func crowning() throws {
  // After reaching (7,3), a king could go on over (6,4).
  var state = position(host: [s(5, 1)], guest: [s(6, 2), s(6, 4), s(1, 1)])
  #expect(Rules.legalMoves(in: state) == [move(s(5, 1), s(7, 3))])
  expectRefused(move(s(5, 1), s(7, 3), s(5, 5)), by: .host, in: state)
  try Rules.apply(move(s(5, 1), s(7, 3)), by: .host, to: &state)
  #expect(state[s(7, 3)] == Piece(owner: .host, isKing: true))
  #expect(state.turn == .guest)

  // An existing king passes through the last row and carries on.
  let king = position(hostKings: [s(5, 1)], guest: [s(6, 2), s(6, 4)])
  #expect(Rules.legalMoves(in: king) == [move(s(5, 1), s(7, 3), s(5, 5))])

  // Men only move forwards; the guest's go down the board.
  let men = position(host: [s(4, 4)], guest: [s(1, 1)], turn: .guest)
  #expect(Set(Rules.legalMoves(in: men)) == [move(s(1, 1), s(0, 0)), move(s(1, 1), s(0, 2))])
}

@Test func aKingCanCaptureInACircle() throws {
  var state = position(
    hostKings: [s(1, 3)], guest: [s(2, 2), s(4, 2), s(4, 4), s(2, 4), s(7, 7)])
  let circle = move(s(1, 3), s(3, 1), s(5, 3), s(3, 5), s(1, 3))
  #expect(Rules.legalMoves(in: state).contains(circle))
  try Rules.apply(circle, by: .host, to: &state)
  #expect(state[s(1, 3)] == Piece(owner: .host, isKing: true))
  #expect(state.board.compactMap { $0 }.count == 2)
}

@Test("S4-04: wins and draws end the game")
func endings() throws {
  var last = position(host: [s(2, 2)], guest: [s(3, 3)])
  #expect(Rules.outcome(of: last) == nil)
  try Rules.apply(move(s(2, 2), s(4, 4)), by: .host, to: &last)
  #expect(Rules.outcome(of: last) == .win(.host))
  #expect(Rules.view(of: last, for: .guest).legalMoves.isEmpty)
  expectRefused(move(s(4, 4), s(5, 5)), by: .guest, in: last)

  // The guest still has a piece, but it is blocked.
  var blocked = position(host: [s(0, 0), s(1, 1), s(0, 4)], guest: [s(2, 0)])
  blocked[s(0, 2)] = Piece(owner: .host)
  try Rules.apply(move(s(0, 4), s(1, 5)), by: .host, to: &blocked)
  #expect(Rules.outcome(of: blocked) == .win(.host))

  var quiet = position(
    host: [s(2, 0)], hostKings: [s(0, 0)], guestKings: [s(7, 7)], quietMoves: 78)
  try Rules.apply(move(s(0, 0), s(1, 1)), by: .host, to: &quiet)
  #expect(quiet.quietMoves == 79 && Rules.outcome(of: quiet) == nil)
  var reset = quiet
  try Rules.apply(move(s(7, 7), s(6, 6)), by: .guest, to: &quiet)
  #expect(Rules.outcome(of: quiet) == .draw)

  // A man moving starts the count again.
  reset.turn = .host
  try Rules.apply(move(s(2, 0), s(3, 1)), by: .host, to: &reset)
  #expect(reset.quietMoves == 0)
}

@Test func randomGamesFinishAndNeverGainPieces() throws {
  for seed in 0..<500 {
    var generator = SplitMix64(seed: UInt64(seed))
    var state = Rules.initial(seed: 0, firstPlayer: .host)
    var pieces = 24
    while Rules.outcome(of: state) == nil {
      let moves = Rules.legalMoves(in: state)
      try Rules.apply(moves[generator.next(below: moves.count)], by: state.turn, to: &state)
      let left = state.board.compactMap { $0 }.count
      #expect(left <= pieces)
      pieces = left
    }
  }
}
