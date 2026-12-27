import GameCore
import Testing

@testable import ChessRules

private func board(_ pieces: String, turn: Side = .white) -> Position {
  var position = Position(board: Board(), turn: turn, castling: [])
  for text in pieces.split(separator: " ") {
    let letter = String(text.prefix(1))
    let bytes = Array(text.utf8)
    let kind = Kind.allCases.first { $0.letter == letter.uppercased() } ?? .pawn
    position[Square(row: Int(bytes[2]) - 49, column: Int(bytes[1]) - 97)] = Piece(
      side: letter == letter.uppercased() ? .white : .black, kind: kind)
  }
  return position
}

private func name(_ move: ChessMove) -> String { move.from.name + move.to.name }

@Test("S14-04: the engine's move counts are right")
func engineCounts() {
  let start = Engine(.start)
  #expect((1...4).map { start.countPositions(depth: $0) } == [20, 400, 8_902, 197_281])
  // Full of castling, en passant and promotions; also counted in S5-02.
  var special = board(
    "ra8 ke8 rh8 pa7 pc7 pd7 qe7 pf7 bg7 ba6 nb6 pe6 nf6 pg6 Pd5 Ne5 pb4 Pe4 Nc3 Qf3 ph3 "
      + "Pa2 Pb2 Pc2 Bd2 Be2 Pf2 Pg2 Ph2 Ra1 Ke1 Rh1")
  special.castling = Position.start.castling
  let engine = Engine(special)
  #expect((1...3).map { engine.countPositions(depth: $0) } == [48, 2_039, 97_862])
}

@Test("S14-04: the engine knows the same moves as the game, in 200 random games")
func engineMoves() {
  var generator = SplitMix64(seed: 1404)
  let engine = Engine(.start)
  var (promotions, passing) = (0, 0)
  for _ in 0..<200 {
    var position = Position.start
    for _ in 0..<150 {
      let moves = position.legalMoves()
      engine.set(position)
      let known = engine.legalChessMoves()
      #expect(known.count == moves.count && Set(known) == Set(moves))
      if moves.isEmpty { break }
      let move = moves[generator.next(below: moves.count)]
      if move.promotion != nil { promotions += 1 }
      if move.to == position.enPassant, position[move.from]?.kind == .pawn { passing += 1 }
      position.perform(move)
    }
  }
  #expect(promotions > 50 && passing > 5)
}

@Test(
  "S14-05: the engine finds the winning move, for both sides",
  arguments: [
    // Checkmate in one move, and in two (three half-moves), which more than one move gives.
    ("Kg1 Ra1 kg8 pf7 pg7 ph7", "a1a8", 1),
    ("Kg1 Ra6 Rb5 kh8", nil, 3),
    ("Kd6 Qa1 kd8", "a1a8", 1),
    ("Kf6 Rb1 kh8", nil, 3),
    // Taking a queen that nothing defends, and a fork of king and queen.
    ("Kg1 Bb2 Pf2 Pg2 Ph2 kg8 qe5 pf7 pg7", "b2e5", nil),
    ("Kg1 Nd5 Pf2 kg8 qc3 ph7", "d5c3", nil),
    ("Kg1 Ne5 Pf2 Ph2 Pg2 kh8 qd8 pg7 ph7", "e5f7", nil),
    // A pawn that cannot be stopped.
    ("Kb1 Pg6 kc8", "g6g7", nil),
  ] as [(String, String?, Int?)])
func winningMoves(pieces: String, best: String?, mateIn: Int?) throws {
  let position = board(pieces)
  // The same with the colours swapped and the board turned around.
  var mirrored = Position(board: Board(), turn: .black, castling: [])
  for square in Square.all {
    mirrored[Square(row: 7 - square.row, column: square.column)] = position[square].map {
      Piece(side: $0.side.other, kind: $0.kind)
    }
  }
  for position in [position, mirrored] {
    let first = try #require(position.legalMoves().first)
    let answer = try #require(Engine(position).compare(first, limit: 200_000))
    #expect(answer.bestScore >= answer.playedScore)
    #expect(answer.bestScore > 300)
    if let mateIn { #expect(answer.bestScore == Engine.mate - mateIn, "\(pieces)") }
    guard let best else { continue }
    let expected =
      position.turn == .white
      ? best
      : String(
        best.enumerated().map { index, letter in
          index.isMultiple(of: 2) ? letter : Character("\(9 - letter.wholeNumberValue!)")
        })
    #expect(name(answer.best) == expected, "\(pieces)")
  }
}

@Test("S14-05: the engine looks at a limited number of positions")
func engineLimit() throws {
  let engine = Engine(.start)
  let quiet = ChessMove(from: Square(row: 1, column: 0), to: Square(row: 2, column: 0))
  _ = try #require(engine.compare(quiet, limit: 20_000))
  #expect(engine.count > 5_000)
  // One look for the best move and one for the played one.
  #expect(engine.count <= 2 * 20_000 + 2)
  let illegal = ChessMove(from: Square(row: 1, column: 0), to: Square(row: 5, column: 0))
  #expect(engine.compare(illegal, limit: 20_000) == nil)
}

@Test("S14-10: the only good move is told from moves that are as good as others")
func onlyMoves() throws {
  // Only taking the queen keeps white from losing, and nothing looks better.
  let engine = Engine(board("Kg1 Bb2 Pf2 Pg2 Ph2 kg8 qe5 pf7 pg7"))
  let take = ChessMove(from: Square(row: 1, column: 1), to: Square(row: 4, column: 4))
  let glance = try #require(engine.glance(at: take))
  #expect(glance.score == glance.bestScore && glance.score > 0)
  let other = try #require(engine.bestScore(without: take, depth: 4, limit: 200_000))
  #expect(other < -300)
  #expect(engine.bestScore(without: take, depth: 20, limit: 100) == nil)

  // Either rook gives checkmate in two.
  let rooks = Engine(board("Kg1 Ra6 Rb5 kh8"))
  let first = ChessMove(from: Square(row: 4, column: 1), to: Square(row: 6, column: 1))
  #expect(rooks.bestScore(without: first, depth: 4, limit: 200_000) == Engine.mate - 3)

  // There is no other move, and an illegal one has no score.
  let forced = Engine(board("Kh1 qf2 kd3"))
  #expect(forced.legalChessMoves().isEmpty)
  #expect(forced.glance(at: take) == nil)
  let cornered = Engine(board("Ka1 rb8 kh8"))
  let only = try #require(cornered.legalChessMoves().first)
  #expect(cornered.legalChessMoves().count == 1)
  #expect(cornered.bestScore(without: only, depth: 4, limit: 200_000) == nil)
}

@Test("S14-05: the engine knows stalemate and perpetual check as draws")
func engineDraws() throws {
  // Checkmate was possible, but this queen move leaves black without one.
  let stalemate = ChessMove(from: Square(row: 2, column: 6), to: Square(row: 5, column: 6))
  let answer = try #require(
    Engine(board("Kf6 Qg3 kh8")).compare(stalemate, limit: 200_000))
  #expect(answer.playedScore == 0 && answer.bestScore > 29_000)

  // A queen and a rook behind, white can still give check for ever.
  let perpetual = Engine(board("Kh1 Qe8 Pg2 Ph2 kh7 pg7 qb2 ra2"))
  let check = ChessMove(from: Square(row: 7, column: 4), to: Square(row: 4, column: 7))
  let draw = try #require(perpetual.compare(check, limit: 200_000))
  #expect(draw.best == check && draw.bestScore == 0)
}

@Test("S14-05: checkmate comes one half-move closer with every best move")
func mateDistance() throws {
  var position = board("Kg1 Ra1 Rb3 kd6")
  let engine = Engine(position)
  var distances: [Int] = []
  while let first = position.legalMoves().first {
    engine.set(position)
    let answer = try #require(engine.compare(first, limit: 200_000))
    if abs(answer.bestScore) > 29_000 { distances.append(Engine.mate - abs(answer.bestScore)) }
    position.perform(answer.best)
    try #require(distances.count < 40)
  }
  #expect(distances.count >= 5)
  #expect(distances == Array((1...max(1, distances.count)).reversed()))
}

@Test("S14-10: a move that still leaves the player behind is never brilliant or great")
func neverWhileBehind() throws {
  let engine = Engine(board("Kh1 Qe8 Pg2 Ph2 kh7 pg7 qb2 ra2"))
  let check = ChessMove(from: Square(row: 7, column: 4), to: Square(row: 4, column: 7))
  func label(_ score: Int) -> GameReview.Quality? {
    let answer = Engine.Answer(bestScore: score, playedScore: score, best: check, depth: 5)
    return GameReview.rare(check, answer, for: .white, engine)
  }
  #expect(label(0) != nil)
  #expect(label(-20) == nil)
}
