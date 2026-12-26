import Foundation
import GameCore
import Testing

@testable import ChessRules

private typealias Rules = ChessRules

private func square(_ name: some StringProtocol) -> Square {
  let bytes = Array(name.utf8)
  return Square(row: Int(bytes[1]) - 49, column: Int(bytes[0]) - 97)
}

/// From long notation, such as "e2e4" or "e7e8q".
private func move(_ text: some StringProtocol) -> ChessMove {
  let promotion = text.dropFirst(4).first.flatMap { letter in
    Kind.allCases.first { $0.letter.lowercased() == String(letter) }
  }
  return ChessMove(
    from: square(text.prefix(2)), to: square(text.dropFirst(2).prefix(2)), promotion: promotion)
}

private func position(_ fen: String) -> Position {
  let fields = fen.split(separator: " ")
  var position = Position(board: Board())
  for (index, rank) in fields[0].split(separator: "/").enumerated() {
    var column = 0
    for letter in rank {
      if let gap = letter.wholeNumberValue {
        column += gap
        continue
      }
      let kind =
        Kind.allCases.first { $0.letter == letter.uppercased() } ?? .pawn
      position[Square(row: 7 - index, column: column)] = Piece(
        side: letter.isUppercase ? .white : .black, kind: kind)
      column += 1
    }
  }
  position.turn = fields[1] == "w" ? .white : .black
  let corners: [Character: String] = ["K": "h1", "Q": "a1", "k": "h8", "q": "a8"]
  position.castling = Set(fields[2].compactMap { corners[$0].map { square($0) } })
  position.enPassant = fields[3] == "-" ? nil : square(fields[3])
  if fields.count > 4 { position.quietMoves = Int(fields[4]) ?? 0 }
  return position
}

/// The host plays white.
private func game(
  _ fen: String? = nil, time: Rules.TimeControl = .untimed
) throws -> Rules.State {
  var state = Rules.initial(seed: 0, firstPlayer: .host)
  try Rules.apply(.chooseTime(time), by: .host, to: &state)
  if let fen {
    state.position = position(fen)
    state.repetitions = [state.position.repetitionKey: 1]
  }
  return state
}

private func play(_ moves: String, on state: inout Rules.State) throws {
  for text in moves.split(separator: " ") {
    try Rules.apply(.move(move(text)), by: state.playerToMove, to: &state)
  }
}

private func expectRefused(_ move: Rules.Move, by player: Player, in state: Rules.State) {
  var copy = state
  #expect(throws: MoveError.self) { try Rules.apply(move, by: player, to: &copy) }
  #expect(copy == state)
}

private func countPositions(_ position: Position, depth: Int) -> Int {
  let moves = position.legalMoves()
  guard depth > 1 else { return moves.count }
  return moves.reduce(0) { total, move in
    var next = position
    next.perform(move)
    return total + countPositions(next, depth: depth - 1)
  }
}

@Test("S5-01: move counts from the start are right")
func startCounts() {
  #expect((1...4).map { countPositions(.start, depth: $0) } == [20, 400, 8_902, 197_281])
}

@Test("S5-02: move counts from a position full of special moves are right")
func specialCounts() {
  let start = position("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq -")
  #expect((1...3).map { countPositions(start, depth: $0) } == [48, 2_039, 97_862])
}

@Test("S5-03: castling is refused out of, through and into check, and after moving")
func castling() throws {
  func canCastle(_ fen: String) -> (king: Bool, queen: Bool) {
    let moves = position(fen).legalMoves()
    return (moves.contains(move("e1g1")), moves.contains(move("e1c1")))
  }
  #expect(canCastle("4k3/8/8/8/8/8/8/R3K2R w KQ -") == (true, true))
  #expect(canCastle("4k3/8/8/8/8/8/4r3/R3K2R w KQ -") == (false, false))  // out of check
  #expect(canCastle("4kr2/8/8/8/8/8/8/R3K2R w KQ -") == (false, true))  // through check
  #expect(canCastle("4k1r1/8/8/8/8/8/8/R3K2R w KQ -") == (false, true))  // into check
  #expect(canCastle("3rk3/8/8/8/8/8/8/R3K2R w KQ -") == (true, false))
  #expect(canCastle("1r2k3/8/8/8/8/8/8/R3K2R w KQ -") == (true, true))  // only the rook passes b1
  #expect(canCastle("4k3/8/8/8/8/8/8/RN2K1NR w KQ -") == (false, false))  // blocked

  // The pieces return home, but the right to castle does not.
  for (moves, king, queen) in [
    ("e1e2 e8e7 e2e1 e7e8", false, false), ("h1h2 e8e7 h2h1 e7e8", false, true),
    ("a1a2 e8e7 a2a1 e7e8", true, false),
  ] {
    var state = try game("4k3/8/8/8/8/8/8/R3K2R w KQ -")
    try play(moves, on: &state)
    let legal = state.position.legalMoves()
    #expect(legal.contains(move("e1g1")) == king)
    #expect(legal.contains(move("e1c1")) == queen)
  }

  // Nor does it survive the rook being taken, even if another rook arrives.
  var taken = try game("4k3/8/8/8/8/8/6n1/R3K2R b KQ -")
  taken.position[square("h3")] = Piece(side: .black, kind: .rook)
  taken.position[square("g2")] = nil
  try play("h3h1", on: &taken)
  #expect(!taken.position.castling.contains(square("h1")))

  var castled = try game("4k3/8/8/8/8/8/8/R3K2R w KQ -")
  try play("e1c1", on: &castled)
  #expect(castled.position[square("c1")]?.kind == .king)
  #expect(castled.position[square("d1")]?.kind == .rook)
  #expect(castled.position[square("a1")] == nil)
}

@Test("S5-04: en passant works only at once, and never exposes the king")
func enPassant() throws {
  var state = try game("4k3/3p4/8/4P3/8/8/8/4K3 b - -")
  try play("d7d5", on: &state)
  var late = state
  try play("e5d6", on: &state)
  #expect(state.position[square("d5")] == nil)
  #expect(state.position[square("d6")] == Piece(side: .white, kind: .pawn))

  try play("e1e2 e8e7", on: &late)
  expectRefused(.move(move("e5d6")), by: .host, in: late)

  // Taking would remove both pawns from the row between the rook and the king.
  let pinned = try game("4k3/8/8/K2pP2r/8/8/8/8 w - d6")
  expectRefused(.move(move("e5d6")), by: .host, in: pinned)
}

@Test("S5-05: promotion needs a choice, and all four work")
func promotion() throws {
  let state = try game("8/P3k3/8/8/8/8/8/4K3 w - -")
  expectRefused(.move(move("a7a8")), by: .host, in: state)
  for kind in [Kind.king, .pawn] {
    let bad = ChessMove(from: square("a7"), to: square("a8"), promotion: kind)
    expectRefused(.move(bad), by: .host, in: state)
  }
  for kind in [Kind.queen, .rook, .bishop, .knight] {
    var copy = state
    let choice = ChessMove(from: square("a7"), to: square("a8"), promotion: kind)
    try Rules.apply(.move(choice), by: .host, to: &copy)
    #expect(copy.position[square("a8")] == Piece(side: .white, kind: kind))
  }
  // Other moves must not carry a promotion.
  let odd = ChessMove(from: square("e1"), to: square("e2"), promotion: .queen)
  expectRefused(.move(odd), by: .host, in: state)
}

@Test("S5-06: every ending is recognised")
func endings() throws {
  var mate = try game()
  try play("f2f3 e7e5 g2g4 d8h4", on: &mate)
  #expect(mate.ending == .checkmate(winner: .guest))
  #expect(Rules.outcome(of: mate) == .win(.guest))
  expectRefused(.move(move("a2a3")), by: .host, in: mate)
  expectRefused(.resign, by: .host, in: mate)

  var stalemate = try game("7k/8/5KQ1/8/8/8/8/8 w - -")
  try play("g6f7", on: &stalemate)
  #expect(stalemate.ending == .stalemate)
  #expect(Rules.outcome(of: stalemate) == .draw)

  var repetition = try game()
  try play("g1f3 g8f6 f3g1 f6g8 g1f3 g8f6 f3g1", on: &repetition)
  #expect(repetition.ending == nil)
  try play("f6g8", on: &repetition)
  #expect(repetition.ending == .repetition)

  // The same squares with fewer castling rights are not the same position.
  var rights = try game("4k3/8/8/8/8/8/8/R3K3 w Q -")
  try play("a1a2 e8e7 a2a1 e7e8 a1a2 e8e7 a2a1 e7e8", on: &rights)
  #expect(rights.ending == nil)

  // Neither is one where a pawn could be taken en passant.
  let kingsRound = "e8d8 e1d1 d8e8 d1e1"
  var passing = try game("4k3/8/8/8/3p4/8/4P3/4K3 w - -")
  try play("e2e4 \(kingsRound) \(kingsRound)", on: &passing)
  #expect(passing.ending == nil)
  try play("e8d8", on: &passing)
  #expect(passing.ending == .repetition)

  // It is the same position if taking would leave the king in check.
  let pinnedRound = "d8c8 e1f1 c8d8 f1e1"
  var pinned = try game("3k4/8/8/8/3p4/8/4P3/3RK3 w - -")
  try play("e2e4 \(pinnedRound)", on: &pinned)
  #expect(pinned.ending == nil)
  try play(pinnedRound, on: &pinned)
  #expect(pinned.ending == .repetition)

  // The same squares with the other player to move are not the same position either.
  var tempo = try game("4k3/8/8/8/8/8/8/R3K3 w - -")
  try play("a1a2 e8e7 a2a3 e7e8 a3a1 e8e7 a1a2 e7e8 a2a1", on: &tempo)
  #expect(tempo.ending == nil)

  // Pawn moves and captures start the 50-move count again.
  var pawn = try game("4k3/8/8/8/8/8/4P3/R3K3 w - - 99")
  try play("e2e3", on: &pawn)
  #expect(pawn.ending == nil && pawn.position.quietMoves == 0)
  var capture = try game("4k3/8/8/8/8/p7/8/R3K3 w - - 99")
  try play("a1a3", on: &capture)
  #expect(capture.ending == nil && capture.position.quietMoves == 0)

  var fifty = try game("4k3/8/8/8/8/8/8/R3K3 w - - 98")
  try play("a1a2", on: &fifty)
  #expect(fifty.ending == nil)
  try play("e8e7", on: &fifty)
  #expect(fifty.ending == .fiftyMoves)
  // Checkmate on the last move counts first.
  var late = try game("6k1/5ppp/8/8/8/8/8/R3K3 w - - 99")
  try play("a1a8", on: &late)
  #expect(late.ending == .checkmate(winner: .host))

  for (fen, isDraw) in [
    ("4k3/8/8/8/8/8/3p4/4K3 w - -", true), ("4k3/8/8/8/8/8/3p4/4KN2 w - -", true),
    ("4k3/8/8/8/8/8/3p4/4KR2 w - -", false), ("4k3/8/8/8/8/8/3p4/4KP2 w - -", false),
    ("4kb2/8/8/8/8/8/3p4/4K1B1 w - -", true), ("4k1b1/8/8/8/8/8/3p4/4K1B1 w - -", false),
    ("4k1n1/8/8/8/8/8/3p4/4K1N1 w - -", false),
  ] {
    var state = try game(fen)
    try play("e1d2", on: &state)
    #expect((state.ending == .insufficientMaterial) == isDraw, "\(fen)")
  }
}

@Test("S5-07: only the opponent can accept a draw, and moving declines it")
func drawOffers() throws {
  var state = try game()
  expectRefused(.acceptDraw, by: .guest, in: state)
  try Rules.apply(.offerDraw, by: .host, to: &state)
  expectRefused(.acceptDraw, by: .host, in: state)
  expectRefused(.offerDraw, by: .guest, in: state)
  var accepted = state
  try Rules.apply(.acceptDraw, by: .guest, to: &accepted)
  #expect(accepted.ending == .agreement && Rules.outcome(of: accepted) == .draw)

  try play("e2e4", on: &state)  // the offer stays open after the player's own move
  #expect(state.drawOffer == .host)
  try play("e7e5", on: &state)
  #expect(state.drawOffer == nil)
  expectRefused(.acceptDraw, by: .guest, in: state)

  // One offer per position.
  try Rules.apply(.offerDraw, by: .guest, to: &state)
  try play("g1f3", on: &state)
  #expect(state.drawOffer == nil)
  try Rules.apply(.offerDraw, by: .guest, to: &state)

  var resigned = try game()
  try Rules.apply(.resign, by: .guest, to: &resigned)
  #expect(Rules.outcome(of: resigned) == .win(.host))
}

@Test("S5-08: only the player to move loses time, and running out loses")
func clocks() throws {
  var waiting = Rules.initial(seed: 0, firstPlayer: .guest)
  expectRefused(.chooseTime(.fiveMinutes), by: .guest, in: waiting)
  expectRefused(.move(move("e2e4")), by: .guest, in: waiting)
  #expect(!Rules.advance(&waiting, by: .seconds(5), freshSeed: { 0 }))
  try Rules.apply(.chooseTime(.fiveMinutes), by: .host, to: &waiting)
  expectRefused(.chooseTime(.tenMinutes), by: .host, in: waiting)
  #expect(waiting.clocks == [.host: .seconds(300), .guest: .seconds(300)])

  var state = waiting  // the guest plays white
  #expect(Rules.advance(&state, by: .milliseconds(100), freshSeed: { 0 }))
  #expect(!Rules.advance(&state, by: .milliseconds(100), freshSeed: { 0 }))
  #expect(state.clocks == [.host: .seconds(300), .guest: .milliseconds(299_800)])
  try play("e2e4", on: &state)
  _ = Rules.advance(&state, by: .seconds(10), freshSeed: { 0 })
  #expect(state.clocks == [.host: .seconds(290), .guest: .milliseconds(299_800)])
  #expect(Rules.advance(&state, by: .seconds(400), freshSeed: { 0 }))
  #expect(state.clocks[.host] == .zero)
  #expect(state.ending == .timeout(winner: .guest))
  #expect(!Rules.advance(&state, by: .seconds(1), freshSeed: { 0 }))

  var untimed = try game()
  #expect(!Rules.advance(&untimed, by: .seconds(9_999), freshSeed: { 0 }))
  #expect(untimed.ending == nil)
  #expect(try game(time: .tenMinutes).clocks[.host] == .seconds(600))
}

@Test("S5-10: three stored games export exactly as expected", arguments: storedGames.indices)
func pgn(index: Int) throws {
  let stored = storedGames[index]
  var state = try game()
  try play(stored.moves, on: &state)
  #expect(state.ending != nil)
  let text = Notation.pgn(
    moves: state.notation, outcome: Rules.outcome(of: state), white: .host, whiteName: "Ana",
    blackName: "Bo", date: "2026.12.26")
  #expect(text == stored.pgn)
}

@Test func unfinishedGamesAndOddNamesExportSafely() {
  let text = Notation.pgn(
    moves: ["e4"], outcome: nil, white: .guest, whiteName: #"A"\"#, blackName: "Bo", date: "?")
  #expect(text.contains(#"[White "A\"\\"]"#))
  #expect(text.hasSuffix("1. e4 *\n"))
}

@Test func hostileSquaresAreRefused() throws {
  let state = try game()
  for (from, to) in [
    (Square(row: 99, column: -3), Square(row: 0, column: 0)),
    (Square(row: 1, column: 4), Square(row: .max, column: .min)),
  ] {
    expectRefused(.move(ChessMove(from: from, to: to)), by: .host, in: state)
  }
}
