import GameCore

/// A move chosen during the opponent's turn. It stays on the player's own phone, and is played
/// if it is legal once the opponent has moved.
extension ChessRules.PlayerView {
  /// Every move that some move of the opponent could make legal, and maybe a few more.
  public func premoves(for player: Player) -> [ChessMove] {
    guard ending == nil, timeControl != nil, turn != player else { return [] }
    let side: Side = player == white ? .white : .black
    var position = Position(board: board, turn: side)
    if let lastMove, board[lastMove.to]?.kind == .pawn,
      abs(lastMove.to.row - lastMove.from.row) == 2
    {
      position.enPassant = lastMove.to
    }
    return position.premoves()
  }

  /// The legal move to play for a premove, or nil if there is none now. A pawn that reaches the
  /// end becomes a queen.
  public func move(for premove: ChessMove, by player: Player) -> ChessMove? {
    guard turn == player else { return nil }
    let moves = legalMoves.filter { $0.from == premove.from && $0.to == premove.to }
    return moves.first { $0.promotion == .queen } ?? moves.first
  }
}

extension Position {
  /// The opponent's pieces may still move away, and may take a piece and be taken back. The
  /// player's own pieces do not move before this.
  fileprivate func premoves() -> [ChessMove] {
    Square.all.flatMap { square -> [ChessMove] in
      guard let piece = self[square], piece.side == turn else { return [] }
      var targets: [Square]
      switch piece.kind {
      case .pawn: targets = pawnPremoves(from: square)
      case .king:
        targets =
          reachable(from: square, along: Self.allDirections, reach: 1) + castlingPremoves(square)
      case .knight: targets = reachable(from: square, along: Self.knightJumps, reach: 1)
      case .bishop: targets = reachable(from: square, along: Self.diagonals, reach: 7)
      case .rook: targets = reachable(from: square, along: Self.straights, reach: 7)
      case .queen: targets = reachable(from: square, along: Self.allDirections, reach: 7)
      }
      // The king is never taken, so nothing is ever taken back there.
      targets.removeAll { self[$0] == Piece(side: turn, kind: .king) }
      return targets.map { ChessMove(from: square, to: $0) }
    }
  }

  /// Whether the player's own piece will still stand in the way. A pawn that has just jumped
  /// (here `enPassant` is where it is now) can be taken without another piece on its square.
  private func isBlocked(_ square: Square) -> Bool {
    self[square]?.side == turn && square != enPassant
  }

  private func reachable(
    from square: Square, along directions: [(Int, Int)], reach: Int
  ) -> [Square] {
    directions.flatMap { row, column in
      var targets: [Square] = []
      for distance in 1...reach {
        let target = Square(
          row: square.row + row * distance, column: square.column + column * distance)
        guard target.isOnBoard else { break }
        targets.append(target)
        if isBlocked(target) { break }
      }
      return targets
    }
  }

  private func pawnPremoves(from square: Square) -> [Square] {
    let row = square.row + turn.forward
    var targets = [square.column - 1, square.column + 1]
      .map { Square(row: row, column: $0) }
      .filter(\.isOnBoard)
    let ahead = Square(row: row, column: square.column)
    guard ahead.isOnBoard, !isBlocked(ahead) else { return targets }
    targets.append(ahead)
    let further = Square(row: row + turn.forward, column: square.column)
    if square.row == turn.homeRow + turn.forward, !isBlocked(further) {
      targets.append(further)
    }
    return targets
  }

  private func castlingPremoves(_ square: Square) -> [Square] {
    let row = turn.homeRow
    guard square == Square(row: row, column: 4) else { return [] }
    let rook = Piece(side: turn, kind: .rook)
    return [(corner: 7, between: [5, 6], target: 6), (corner: 0, between: [1, 2, 3], target: 2)]
      .filter { way in
        self[Square(row: row, column: way.corner)] == rook
          && way.between.allSatisfy { self[Square(row: row, column: $0)]?.side != turn }
      }
      .map { Square(row: row, column: $0.target) }
  }
}
