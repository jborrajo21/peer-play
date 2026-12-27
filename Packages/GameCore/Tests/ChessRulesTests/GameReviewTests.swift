import Foundation
import GameCore
import Testing

@testable import ChessRules

private func newGame(white: Player = .host) throws -> ChessRules.State {
  var state = ChessRules.initial(seed: 1, firstPlayer: white)
  try ChessRules.apply(.chooseTime(.untimed), by: .host, to: &state)
  return state
}

/// The promotion follows the squares, as in "a7a8q".
private func played(_ moves: String) throws -> ChessRules.State {
  var state = try newGame()
  for text in moves.split(separator: " ") {
    let kind = text.dropFirst(4).first.flatMap { letter in
      Kind.allCases.first { $0.letter.lowercased() == String(letter) }
    }
    let move = try #require(
      state.position.legalMoves().first {
        $0.from.name + $0.to.name == text.prefix(4) && $0.promotion == kind
      }, "\(text)")
    try ChessRules.apply(.move(move), by: state.playerToMove, to: &state)
  }
  return state
}

private func review(_ moves: String) throws -> GameReview {
  try GameReview(of: ChessRules.view(of: try played(moves), for: .guest))
}

// MARK: Looking back

@Test("S14-02: every earlier position is shown as it was, in 200 random games")
func moments() throws {
  var generator = SplitMix64(seed: 1402)
  for game in 0..<200 {
    var state = try newGame(white: game.isMultiple(of: 2) ? .host : .guest)
    var before = [state.position]
    // Counted by hand from the pieces that disappear.
    var taken: [[Side: Int]] = [[:]]
    for _ in 0..<150 where state.ending == nil {
      let moves = state.position.legalMoves()
      let move = moves[generator.next(below: moves.count)]
      let side = state.position.turn
      let pieces = state.position.board.pieces.count
      try ChessRules.apply(.move(move), by: state.playerToMove, to: &state)
      before.append(state.position)
      var next = taken[taken.count - 1]
      next[side, default: 0] += pieces - state.position.board.pieces.count
      taken.append(next)
    }
    for player in [Player.host, .guest] {
      let view = ChessRules.view(of: state, for: player)
      let moments = view.moments
      #expect(moments.map(\.position) == before)
      #expect(moments.map(\.lastMove) == [nil] + view.history.map { $0 })
      #expect(moments.last?.board == view.board && moments.last?.isCheck == view.isCheck)
      for (moment, taken) in zip(moments, taken) {
        #expect(moment.taken(by: .white).count == taken[.white, default: 0])
        #expect(moment.taken(by: .black).count == taken[.black, default: 0])
      }
    }
  }
}

@Test("S14-03: the tally shows the pieces taken and who is ahead")
func tally() throws {
  func tally(_ moves: String) throws -> (white: [Kind], black: [Kind], leads: [Int]) {
    let last = try #require(ChessRules.view(of: played(moves), for: .host).moments.last)
    return (
      last.taken(by: .white), last.taken(by: .black),
      [last.lead(of: .white), last.lead(of: .black)]
    )
  }
  #expect(try tally("") == ([], [], [0, 0]))
  #expect(try tally("e2e4 d7d5 e4d5") == ([.pawn], [], [1, 0]))
  #expect(try tally("e2e4 d7d5 e4d5 d8d5") == ([.pawn], [.pawn], [0, 0]))
  // A queen for a pawn and a knight.
  #expect(
    try tally("e2e4 d7d5 e4d5 d8d5 b1c3 a7a6 c3d5") == ([.queen, .pawn], [.pawn], [9, 0]))
  // En passant.
  #expect(try tally("e2e4 a7a6 e4e5 d7d5 e5d6") == ([.pawn], [], [1, 0]))
  // A pawn takes a rook and becomes a queen: 5 for the rook, 8 for the new queen and 3 for pawns.
  #expect(
    try tally("a2a4 b7b5 a4b5 a7a6 b5a6 h7h6 a6a7 h6h5 a7b8q")
      == ([.knight, .pawn, .pawn], [], [13, 0]))
  // Taking that queen counts as a queen, although it was a pawn.
  #expect(
    try tally("a2a4 b7b5 a4b5 a7a6 b5a6 h7h6 a6a7 h6h5 a7b8q a8b8")
      == ([.knight, .pawn, .pawn], [.queen], [4, 0]))
}

@Test("S14-03: a history that no game can have is cut short")
func impossibleHistory() {
  let start = ChessMove(from: Square(row: 1, column: 4), to: Square(row: 3, column: 4))
  let empty = ChessMove(from: Square(row: 4, column: 4), to: Square(row: 5, column: 4))
  #expect(Moment.all(of: [start, empty, start]).count == 2)
  #expect(Moment.all(of: [start, start]).count == 2)
}

// MARK: Review

@Test("S14-06: good and bad moves are told apart, with the better move")
func qualities() throws {
  // Fool's mate: g4 allows checkmate, and Qh4 gives it.
  let fool = try review("f2f3 e7e5 g2g4 d8h4")
  #expect(fool.moves.map(\.name) == ["f3", "e5", "g4", "Qh4#"])
  #expect(fool.moves[2].quality == .blunder)
  #expect(fool.moves[2].score == .mate(winner: .black, moves: 1))
  #expect(fool.moves[2].better != nil && fool.moves[2].betterName != "g4")
  #expect(fool.moves[3].quality == .best && fool.moves[3].better == nil)
  #expect(fool.moves[3].score == .mate(winner: .black, moves: 0))
  #expect(fool.moves[3].score.text == "−#" && fool.moves[2].score.text == "−M1")

  // The queen is left where a knight can take it.
  let queen = try review("e2e4 e7e5 d1h5 g8f6 h5g5 h7h6 g5h6 h8h6")
  #expect(queen.moves[6].quality == .blunder)
  #expect([.best, .excellent].contains(queen.moves[7].quality))
  #expect(queen.moves[7].score.whiteChance < 0.1)
  let (white, black) = (
    try #require(queen.accuracy(of: .white)), try #require(queen.accuracy(of: .black))
  )
  #expect(white < black && black > 80 && white < 80)

  // A well-known opening is not judged.
  let opening = try review("e2e4 e7e5 g1f3 b8c6 f1b5 a7a6 b5a4 g8f6 e1g1 f8e7")
  #expect(opening.moves.allSatisfy { $0.quality == .book && $0.better == nil })
  #expect(opening.opening == "Ruy Lopez")
  #expect(opening.moves.allSatisfy { abs($0.score.whiteChance - 0.5) < 0.1 })
  for side in [Side.white, .black] {
    #expect(try #require(opening.accuracy(of: side)) > 99.9)
    #expect(Quality.allCases.reduce(0) { $0 + opening.count(of: $1, by: side) } == 5)
  }
}
private typealias Quality = GameReview.Quality

@Test("S14-06: every opening in the book is legal and found by its name")
func openings() throws {
  for opening in Opening.all {
    var state = try newGame()
    for name in opening.moves + opening.more {
      let move = try #require(
        state.position.legalMoves().first { state.position.name(of: $0) == name },
        "\(opening.name): \(name)")
      try ChessRules.apply(.move(move), by: state.playerToMove, to: &state)
    }
    #expect(Opening.find(in: state.notation).count >= state.notation.count)
    #expect(Opening.find(in: opening.moves).name == opening.name)
  }
  #expect(Opening.find(in: ["e4", "e5", "Nf3", "h5"]) == (3, "King’s Pawn Game"))
  #expect(Opening.find(in: ["h4"]) == (0, nil))
  #expect(Opening.find(in: []) == (0, nil))
}

@Test("S14-06: a draw by repetition is judged as a draw")
func drawnReview() throws {
  // White is a queen ahead, and lets the position repeat.
  let moves = "e2e4 d7d5 e4d5 d8d5 b1c3 a7a6 c3d5 g8f6 d5c3"
  let round = " f6g8 c3b1 g8f6 b1c3"
  let state = try played(moves + round + round)
  #expect(state.ending == .repetition)
  let review = try GameReview(of: ChessRules.view(of: state, for: .host))
  let last = try #require(review.moves.last)
  #expect(last.score == .pawns(0) && last.score.text == "0.0")
  #expect(last.quality == .blunder)
  // Taking a draw while losing costs nothing.
  #expect(review.moves[7].score.whiteChance > 0.9)

  // A draw that the players agreed on says nothing about the last move.
  var agreed = try played(moves)
  try ChessRules.apply(.offerDraw, by: .host, to: &agreed)
  try ChessRules.apply(.acceptDraw, by: .guest, to: &agreed)
  let other = try GameReview(of: ChessRules.view(of: agreed, for: .host))
  #expect(try #require(other.moves.last).score.whiteChance > 0.9)
}

@Test("S14-06: both phones get the same review of a whole game")
func sameReview() throws {
  let state = try played(storedGames[0].moves)
  var steps: [Double] = []
  let mine = try GameReview(of: ChessRules.view(of: state, for: .host)) { steps.append($0) }
  let theirs = try GameReview(of: ChessRules.view(of: state, for: .guest))
  #expect(mine == theirs)
  #expect(mine.moves.map(\.name) == state.notation)
  #expect(steps == steps.sorted() && steps.count == state.history.count && steps.last == 1)
  // Morphy, who won this famous game, played better than his opponents.
  #expect(try #require(mine.accuracy(of: .white)) > #require(mine.accuracy(of: .black)))
  // 15... Nxd7 allowed checkmate in two.
  #expect(mine.moves[29].name == "Nxd7" && mine.moves[29].betterName == "Qxd7")
}

@Test("S14-06: a review stops when it is cancelled")
func cancelledReview() async throws {
  let view = ChessRules.view(of: try played(storedGames[0].moves), for: .host)
  let task = Task {
    try GameReview(of: view) { _ in withUnsafeCurrentTask { $0?.cancel() } }
  }
  await #expect(throws: CancellationError.self) { try await task.value }
}

@Test("S14-06: labels and accuracy follow the chance to win that a move gives away")
func labels() {
  let losses = [0, 0.019, 0.02, 0.049, 0.05, 0.099, 0.1, 0.199, 0.2, 1]
  #expect(
    losses.map(Quality.init(loss:)) == [
      .excellent, .excellent, .good, .good, .inaccuracy, .inaccuracy, .mistake, .mistake, .blunder,
      .blunder,
    ])
  #expect(abs(GameReview.accuracy(loss: 0) - 100) < 0.01)
  #expect(abs(GameReview.accuracy(loss: 0.05) - 79.8) < 0.1)
  #expect(GameReview.accuracy(loss: 1) == 0)
  #expect(GameReview.Score.pawns(0).whiteChance == 0.5)
  #expect(abs(GameReview.Score.pawns(100).whiteChance - 0.591) < 0.001)
  #expect(
    [128, -45, 4, -4].map { GameReview.Score.pawns($0).text } == ["+1.3", "−0.5", "0.0", "0.0"])
  #expect(GameReview.Score.mate(winner: .white, moves: 3).text == "+M3")
}

@Test(
  "S14-10: brilliant and great moves are rare, and found where they are famous",
  arguments: [
    // Morphy's Opera Game ends with a queen sacrifice. It also has many moves that take back.
    (
      """
      e4 e5 Nf3 d6 d4 Bg4 dxe5 Bxf3 Qxf3 dxe5 Bc4 Nf6 Qb3 Qe7 Nc3 c6 Bg5 b5 Nxb5 cxb5 Bxb5+ Nbd7 \
      O-O-O Rd8 Rxd7 Rxd7 Rd1 Qe6 Bxd7+ Nxd7 Qb8+ Nxb8 Rd8#
      """, ["Qb8+"], []
    ),
    // Fischer's Game of the Century, with 18... Bxc4+.
    (
      """
      Nf3 Nf6 c4 g6 Nc3 Bg7 d4 O-O Bf4 d5 Qb3 dxc4 Qxc4 c6 e4 Nbd7 Rd1 Nb6 Qc5 Bg4 Bg5 Na4 Qa3 \
      Nxc3 bxc3 Nxe4 Bxe7 Qb6 Bc4 Nxc3 Bc5 Rfe8+ Kf1 Be6 Bxb6 Bxc4+ Kg1 Ne2+ Kf1 Nxd4+ Kg1 Ne2+ \
      Kf1 Nc3+ Kg1 axb6 Qb4 Ra4 Qxb6 Nxd1
      """, [], ["Bxc4+"]
    ),
    // The last move is the only one that wins, but anyone sees that it is checkmate.
    ("e4 e5 Nf3 d6 Bc4 Bg4 Nc3 g6 Nxe5 Bxd1 Bxf7+ Ke7 Nd5#", [], []),
    ("f3 e5 g4 Qh4#", [], []),
  ] as [(String, [String], [String])])
func rareMoves(game: String, brilliant: [String], great: [String]) throws {
  var state = try newGame()
  for name in game.split(separator: " ") {
    let move = try #require(
      state.position.legalMoves().first { state.position.name(of: $0) == name }, "\(name)")
    try ChessRules.apply(.move(move), by: state.playerToMove, to: &state)
  }
  let moves = try GameReview(of: ChessRules.view(of: state, for: .host)).moves
  #expect(moves.filter { $0.quality == .brilliant }.map(\.name) == brilliant)
  #expect(moves.filter { $0.quality == .great }.map(\.name) == great)
  let rare = moves.filter { [.brilliant, .great].contains($0.quality) }
  #expect(rare.allSatisfy { $0.better == nil && $0.accuracy > 90 })
}

@Test("S14-06: two ways to give checkmate are equally good")
func equalMates() throws {
  for mate in ["d3h3 a5a4 h3h5", "d3h3 a5a4 e2h5"] {
    let last = try #require(
      review("e2e4 f7f6 f1e2 g7g5 d2d4 a7a6 d1d3 a6a5 " + mate).moves.last)
    #expect(last.score == .mate(winner: .white, moves: 0))
    #expect(last.quality == .best && last.better == nil)
  }
}

@Test("S14-06: a history with an illegal move is refused")
func illegalHistory() throws {
  // The rook jumps over its pawn. Sent like this, it can only come from a faulty phone.
  let view = ChessRules.view(of: try played("a2a3 a7a6"), for: .guest)
  let text = try #require(String(data: JSONEncoder().encode(view), encoding: .utf8))
  func json(_ row: Int, _ column: Int) throws -> [String] {
    ["{\"row\":\(row),\"column\":\(column)}", "{\"column\":\(column),\"row\":\(row)}"]
  }
  var changed = text
  for (old, new) in zip(try json(6, 0) + json(5, 0), try json(7, 0) + json(4, 4)) {
    changed = changed.replacingOccurrences(of: old, with: new)
  }
  let faulty = try JSONDecoder().decode(ChessRules.PlayerView.self, from: Data(changed.utf8))
  #expect(faulty.history != view.history)
  #expect(throws: MoveError.notAllowed) { try GameReview(of: faulty) }
}
