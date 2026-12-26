import GameCore
import Testing

@testable import ChessRules

private func newGame() throws -> ChessRules.State {
  var state = ChessRules.initial(seed: 1, firstPlayer: .host)
  try ChessRules.apply(.chooseTime(.untimed), by: .host, to: &state)
  return state
}

private func play(_ moves: String, in state: inout ChessRules.State) throws {
  for name in moves.split(separator: " ") {
    let view = ChessRules.view(of: state, for: state.playerToMove)
    let move = try #require(view.legalMoves.first { $0.from.name + $0.to.name == name })
    try ChessRules.apply(.move(move), by: state.playerToMove, to: &state)
  }
}

@Test("S12-12: every move that can become legal can be planned, in 200 random games")
func everyReplyCanBePlanned() throws {
  var generator = SplitMix64(seed: 1212)
  var (replies, castles, promotions) = (0, 0, 0)
  for game in 0..<200 {
    var state = try newGame()
    for turn in 0..<120 where state.ending == nil {
      let (mover, planner) = (state.playerToMove, state.playerToMove.other)
      let view = ChessRules.view(of: state, for: planner)
      let planned = view.premoves(for: planner)
      let squares = Set(planned.map { [$0.from, $0.to] })
      let side: Side = planner == state.white ? .white : .black
      #expect(squares.count == planned.count)
      #expect(planned.allSatisfy { view.board[$0.from]?.side == side && $0.from != $0.to })
      // Nobody plans during their own turn.
      #expect(view.premoves(for: mover).isEmpty)

      let moves = view.legalMoves
      // Looking at every position would take a minute.
      for move in moves where (game + turn).isMultiple(of: 6) {
        var next = state.position
        next.perform(move)
        for reply in next.legalMoves() {
          replies += 1
          if !squares.contains([reply.from, reply.to]) {
            Issue.record(
              "\(reply.from.name)\(reply.to.name) after \(move.from.name)\(move.to.name)")
            return
          }
          if reply.promotion != nil { promotions += 1 }
          if next[reply.from]?.kind == .king, abs(reply.from.column - reply.to.column) == 2 {
            castles += 1
          }
        }
      }
      let move = moves[generator.next(below: moves.count)]
      try ChessRules.apply(.move(move), by: mover, to: &state)
    }
  }
  #expect(replies > 100_000 && castles > 100 && promotions > 100)
}

@Test("S12-12: a planned move is played only if it is legal after the opponent's move")
func plannedMoves() throws {
  func answer(_ planned: String, after moves: String) throws -> String? {
    var state = try newGame()
    let names = moves.split(separator: " ")
    try play(names.dropLast().joined(separator: " "), in: &state)
    let planner = state.playerToMove.other
    let before = ChessRules.view(of: state, for: planner)
    let premove = try #require(
      before.premoves(for: planner).first { $0.from.name + $0.to.name == planned })
    #expect(before.move(for: premove, by: planner) == nil)
    try play(String(names.last!), in: &state)
    let move = ChessRules.view(of: state, for: planner).move(for: premove, by: planner)
    if let move { try ChessRules.apply(.move(move), by: planner, to: &state) }
    return move.map { $0.from.name + $0.to.name + ($0.promotion.map { " \($0.rawValue)" } ?? "") }
  }
  #expect(try answer("e4d5", after: "e2e4 d7d5") == "e4d5")
  #expect(try answer("e4d5", after: "e2e4 e7e5") == nil)
  // Taking back a piece that is still there while planning.
  #expect(try answer("e2f3", after: "g1f3 b7b6 g2g3 c8b7 f1h3 b7f3") == "e2f3")
  #expect(try answer("e2f3", after: "g1f3 b7b6 g2g3 c8b7 f1h3 h7h6") == nil)
  // En passant, castling, check and promotion.
  #expect(try answer("e5d6", after: "e2e4 a7a6 e4e5 d7d5") == "e5d6")
  #expect(try answer("e5d6", after: "e2e4 a7a6 e4e5 d7d6") == "e5d6")
  #expect(try answer("e5d6", after: "e2e4 a7a6 e4e5 a6a5") == nil)
  #expect(try answer("e1g1", after: "g1f3 a7a6 g2g3 b7b6 f1g2 c7c6") == "e1g1")
  #expect(
    try answer("e1g1", after: "g1f3 a7a6 g2g3 b7b6 f1g2 c7c6 h1f1 d7d6 f1h1 e7e6") == nil)
  #expect(try answer("a2a3", after: "e2e4 e7e5 f2f3 d8h4") == nil)
  #expect(try answer("a7b8", after: "a2a4 b7b5 a4b5 a7a6 b5a6 h7h6 a6a7 h6h5") == "a7b8 queen")
}

@Test("S12-12: what no move of the opponent can make legal cannot be planned")
func impossiblePlans() throws {
  var state = try newGame()
  try play("e2e4", in: &state)
  let view = ChessRules.view(of: state, for: .host)
  let planned = Set(view.premoves(for: .host).map { $0.from.name + $0.to.name })
  // Behind an own piece, sideways, too far, or with a piece that is not theirs.
  for name in ["a1a3", "c1e3", "e4d4", "e4e6", "a2a5", "b1b3", "e1g1", "e1e3", "e7e5", "d3d4"] {
    #expect(!planned.contains(name), "\(name)")
  }
  // Also taking back on squares of own pieces.
  for name in ["e4e5", "e4d5", "f1a6", "d1h5", "g1f3", "a1a2", "a2b3", "e1e2"] {
    #expect(planned.contains(name), "\(name)")
  }
  #expect(planned.count < 60)
}
