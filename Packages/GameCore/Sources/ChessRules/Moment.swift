import GameCore

/// The game as it was after some of its moves.
public struct Moment: Equatable, Sendable {
  let position: Position
  public let lastMove: ChessMove?
  /// What each side has taken from the other, most valuable first.
  private let taken: [Side: [Kind]]

  public var board: Board<Piece> { position.board }
  public var isCheck: Bool { position.isInCheck(position.turn) }
  public func taken(by side: Side) -> [Kind] { taken[side] ?? [] }

  /// How much more the pieces of a side are worth, in pawns. Zero for the side that is behind.
  public func lead(of side: Side) -> Int {
    max(0, board.pieces.reduce(0) { $0 + ($1.side == side ? $1.kind.worth : -$1.kind.worth) })
  }

  /// From the start of a game to its last move. Stops at a move that no game can have.
  static func all(of moves: [ChessMove]) -> [Moment] {
    var moments = [Moment(position: .start, lastMove: nil, taken: [:])]
    for move in moves {
      let last = moments[moments.count - 1]
      var (position, taken) = (last.position, last.taken)
      let before = position.board.pieces
      guard let side = position[move.from]?.side, side == position.turn else { break }
      position.perform(move)
      // Compared as a whole, because a pawn can be taken from beside where a move ends.
      for kind in Kind.allCases {
        let piece = Piece(side: side.other, kind: kind)
        let count = { (pieces: [Piece]) in pieces.count { $0 == piece } }
        if count(before) > count(position.board.pieces) { taken[side, default: []].append(kind) }
      }
      taken[side]?.sort { $0.order > $1.order }
      moments.append(Moment(position: position, lastMove: move, taken: taken))
    }
    return moments
  }
}

extension ChessRules.PlayerView {
  /// The start of the game and every position since, for looking back.
  public var moments: [Moment] { Moment.all(of: history) }
}

extension Kind {
  /// The usual value in pawns.
  var worth: Int {
    switch self {
    case .pawn: 1
    case .knight, .bishop: 3
    case .rook: 5
    case .queen: 9
    case .king: 0
    }
  }

  fileprivate var order: Int { Kind.allCases.firstIndex(of: self) ?? 0 }
}
