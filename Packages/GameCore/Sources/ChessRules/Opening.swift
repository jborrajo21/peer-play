/// A well-known way to start a game. Its moves are not judged, because people have studied them
/// far deeper than the engine can look.
struct Opening: Sendable {
  let name: String
  /// The moves that give the opening its name.
  let moves: [String]
  /// How it usually goes on.
  let more: [String]

  init(_ name: String, _ moves: String, _ more: String = "") {
    self.name = name
    self.moves = moves.split(separator: " ").map(String.init)
    self.more = more.split(separator: " ").map(String.init)
  }

  /// How many moves of a game are still known, and what its opening is called.
  static func find(in game: [String]) -> (count: Int, name: String?) {
    let count =
      all.map { opening in
        zip(game, opening.moves + opening.more).prefix { $0 == $1 }.count
      }.max() ?? 0
    let named = all.filter { game.starts(with: $0.moves) }.max { $0.moves.count < $1.moves.count }
    return (count, named?.name)
  }

  static let all = [
    Opening("King’s Pawn Game", "e4 e5"),
    Opening("Ruy Lopez", "e4 e5 Nf3 Nc6 Bb5", "a6 Ba4 Nf6 O-O Be7 Re1 b5 Bb3 d6 c3 O-O h3"),
    Opening("Ruy Lopez, Exchange", "e4 e5 Nf3 Nc6 Bb5 a6 Bxc6", "dxc6 O-O f6 d4 exd4 Nxd4"),
    Opening("Ruy Lopez, Berlin", "e4 e5 Nf3 Nc6 Bb5 Nf6", "O-O Nxe4 d4 Nd6 Bxc6 dxc6 dxe5 Nf5"),
    Opening("Italian Game", "e4 e5 Nf3 Nc6 Bc4", "Bc5 c3 Nf6 d3 d6 O-O O-O"),
    Opening("Evans Gambit", "e4 e5 Nf3 Nc6 Bc4 Bc5 b4", "Bxb4 c3 Ba5 d4 exd4 O-O"),
    Opening("Two Knights Defence", "e4 e5 Nf3 Nc6 Bc4 Nf6", "Ng5 d5 exd5 Na5 Bb5+ c6 dxc6 bxc6"),
    Opening("Scotch Game", "e4 e5 Nf3 Nc6 d4", "exd4 Nxd4 Nf6 Nxc6 bxc6 e5 Qe7 Qe2 Nd5"),
    Opening("Scotch Game", "e4 e5 Nf3 Nc6 d4", "exd4 Nxd4 Bc5 Be3 Qf6 c3 Nge7"),
    Opening("Four Knights Game", "e4 e5 Nf3 Nc6 Nc3 Nf6", "Bb5 Bb4 O-O O-O d3 d6"),
    Opening("Petrov’s Defence", "e4 e5 Nf3 Nf6", "Nxe5 d6 Nf3 Nxe4 d4 d5 Bd3"),
    Opening("Philidor Defence", "e4 e5 Nf3 d6", "d4 exd4 Nxd4 Nf6 Nc3 Be7"),
    Opening("Vienna Game", "e4 e5 Nc3", "Nf6 f4 d5 fxe5 Nxe4"),
    Opening("King’s Gambit", "e4 e5 f4", "exf4 Nf3 g5 h4 g4 Ne5"),
    Opening("Bishop’s Opening", "e4 e5 Bc4", "Nf6 d3 c6 Nf3 d5"),
    Opening("Sicilian Defence", "e4 c5", "Nf3 Nc6 d4 cxd4 Nxd4 Nf6 Nc3 e5 Ndb5 d6"),
    Opening("Sicilian Defence", "e4 c5", "Nf3 e6 d4 cxd4 Nxd4 a6 Bd3 Nf6 O-O"),
    Opening("Sicilian, Alapin", "e4 c5 c3", "d5 exd5 Qxd5 d4 Nf6 Nf3"),
    Opening("Sicilian, Closed", "e4 c5 Nc3", "Nc6 g3 g6 Bg2 Bg7 d3 d6"),
    Opening(
      "Sicilian, Najdorf", "e4 c5 Nf3 d6 d4 cxd4 Nxd4 Nf6 Nc3 a6", "Be3 e5 Nb3 Be6 f3 Be7 Qd2 O-O"),
    Opening(
      "Sicilian, Dragon", "e4 c5 Nf3 d6 d4 cxd4 Nxd4 Nf6 Nc3 g6", "Be3 Bg7 f3 O-O Qd2 Nc6 O-O-O"),
    Opening("French Defence", "e4 e6", "d4 d5 Nc3 Nf6 Bg5 Be7 e5 Nfd7"),
    Opening("French Defence, Advance", "e4 e6 d4 d5 e5", "c5 c3 Nc6 Nf3 Qb6"),
    Opening("French Defence, Exchange", "e4 e6 d4 d5 exd5", "exd5 Nf3 Nf6 Bd3 Bd6 O-O O-O"),
    Opening("Caro-Kann Defence", "e4 c6", "d4 d5 Nc3 dxe4 Nxe4 Bf5 Ng3 Bg6 h4 h6 Nf3 Nd7"),
    Opening("Caro-Kann, Advance", "e4 c6 d4 d5 e5", "Bf5 Nf3 e6 Be2 c5"),
    Opening("Caro-Kann, Exchange", "e4 c6 d4 d5 exd5", "cxd5 Bd3 Nc6 c3 Nf6"),
    Opening("Scandinavian Defence", "e4 d5", "exd5 Qxd5 Nc3 Qa5 d4 Nf6 Nf3 c6"),
    Opening("Scandinavian Defence", "e4 d5", "exd5 Nf6 d4 Nxd5 Nf3 g6"),
    Opening("Pirc Defence", "e4 d6", "d4 Nf6 Nc3 g6 Nf3 Bg7 Be2 O-O O-O"),
    Opening("Modern Defence", "e4 g6", "d4 Bg7 Nc3 d6"),
    Opening("Alekhine’s Defence", "e4 Nf6", "e5 Nd5 d4 d6 Nf3 Bg4"),
    Opening("Queen’s Pawn Game", "d4 d5", "Nf3 Nf6 e3 e6 Bd3 c5 c3"),
    Opening("London System", "d4 d5 Bf4", "Nf6 e3 c5 c3 Nc6 Nd2 e6 Ngf3 Bd6"),
    Opening("London System", "d4 d5 Nf3 Nf6 Bf4", "c5 e3 Nc6 c3 e6 Nbd2 Bd6"),
    Opening("London System", "d4 Nf6 Bf4", "d5 e3 c5 c3 Nc6 Nd2 e6"),
    Opening("Queen’s Gambit", "d4 d5 c4"),
    Opening("Queen’s Gambit Declined", "d4 d5 c4 e6", "Nc3 Nf6 Bg5 Be7 e3 O-O Nf3 h6 Bh4 b6"),
    Opening("Queen’s Gambit Accepted", "d4 d5 c4 dxc4", "Nf3 Nf6 e3 e6 Bxc4 c5 O-O a6"),
    Opening("Slav Defence", "d4 d5 c4 c6", "Nf3 Nf6 Nc3 dxc4 a4 Bf5 e3 e6 Bxc4 Bb4"),
    Opening("Indian Defence", "d4 Nf6", "c4 e6 Nf3 d5 Nc3 Be7"),
    Opening("Nimzo-Indian Defence", "d4 Nf6 c4 e6 Nc3 Bb4", "e3 O-O Bd3 d5 Nf3 c5 O-O"),
    Opening("Queen’s Indian Defence", "d4 Nf6 c4 e6 Nf3 b6", "g3 Bb7 Bg2 Be7 O-O O-O"),
    Opening("Catalan Opening", "d4 Nf6 c4 e6 g3", "d5 Bg2 Be7 Nf3 O-O O-O dxc4"),
    Opening("King’s Indian Defence", "d4 Nf6 c4 g6 Nc3 Bg7", "e4 d6 Nf3 O-O Be2 e5 O-O Nc6 d5 Ne7"),
    Opening("Grünfeld Defence", "d4 Nf6 c4 g6 Nc3 d5", "cxd5 Nxd5 e4 Nxc3 bxc3 Bg7"),
    Opening("Benoni Defence", "d4 Nf6 c4 c5", "d5 e6 Nc3 exd5 cxd5 d6 e4 g6"),
    Opening("Dutch Defence", "d4 f5", "g3 Nf6 Bg2 e6 Nf3 Be7 O-O O-O"),
    Opening("English Opening", "c4", "e5 Nc3 Nf6 Nf3 Nc6 g3 d5 cxd5 Nxd5 Bg2"),
    Opening("English Opening", "c4", "c5 Nf3 Nf6 Nc3 Nc6 g3"),
    Opening("Réti Opening", "Nf3 d5", "c4 e6 g3 Nf6 Bg2 Be7 O-O O-O"),
  ]
}
