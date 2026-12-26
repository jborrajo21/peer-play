import GameCore

public enum Side: String, Codable, Sendable {
  case white, black

  public var other: Side { self == .white ? .black : .white }
  var homeRow: Int { self == .white ? 0 : 7 }
  var forward: Int { self == .white ? 1 : -1 }
}

public enum Kind: String, Codable, CaseIterable, Sendable {
  case pawn, knight, bishop, rook, queen, king

  /// The letter used in move notation; empty for pawns.
  var letter: String {
    switch self {
    case .pawn: ""
    case .knight: "N"
    case .bishop: "B"
    case .rook: "R"
    case .queen: "Q"
    case .king: "K"
    }
  }
}

public struct Piece: Codable, Hashable, Sendable {
  public let side: Side
  public let kind: Kind

  public init(side: Side, kind: Kind) {
    self.side = side
    self.kind = kind
  }
}

public struct ChessMove: Codable, Hashable, Sendable {
  public let from: Square
  public let to: Square
  public let promotion: Kind?

  public init(from: Square, to: Square, promotion: Kind? = nil) {
    self.from = from
    self.to = to
    self.promotion = promotion
  }
}

/// Where the pieces are and what may still be done. Row 0 is white's back row.
struct Position: Codable, Equatable, Sendable {
  /// 64 squares in the order of `Square.all`.
  var board: [Piece?]
  var turn = Side.white
  /// The corners whose rook can still castle.
  var castling: Set<Square> = [
    Square(row: 0, column: 0), Square(row: 0, column: 7), Square(row: 7, column: 0),
    Square(row: 7, column: 7),
  ]
  /// The square a pawn has just jumped over.
  var enPassant: Square?
  /// Half-moves since a capture or a pawn move.
  var quietMoves = 0

  static let start: Position = {
    let back: [Kind] = [.rook, .knight, .bishop, .queen, .king, .bishop, .knight, .rook]
    return Position(
      board: Square.all.map { square in
        switch square.row {
        case 0: Piece(side: .white, kind: back[square.column])
        case 1: Piece(side: .white, kind: .pawn)
        case 6: Piece(side: .black, kind: .pawn)
        case 7: Piece(side: .black, kind: back[square.column])
        default: nil
        }
      })
  }()

  /// The square must be on the board.
  subscript(square: Square) -> Piece? {
    get { board[square.row * 8 + square.column] }
    set { board[square.row * 8 + square.column] = newValue }
  }

  // MARK: Moves

  func legalMoves() -> [ChessMove] {
    possibleMoves().filter { move in
      var next = self
      next.perform(move)
      return !next.isInCheck(turn)
    }
  }

  func isInCheck(_ side: Side) -> Bool {
    guard let king = board.firstIndex(of: Piece(side: side, kind: .king)) else { return false }
    return isAttacked(Square.all[king], by: side.other)
  }

  mutating func perform(_ move: ChessMove) {
    guard let piece = self[move.from] else { return }
    let isCapture = self[move.to] != nil
    quietMoves = isCapture || piece.kind == .pawn ? 0 : quietMoves + 1
    if piece.kind == .pawn, move.to == enPassant {
      self[Square(row: move.from.row, column: move.to.column)] = nil
    }
    enPassant = nil
    if piece.kind == .pawn, abs(move.to.row - move.from.row) == 2 {
      enPassant = Square(row: (move.from.row + move.to.row) / 2, column: move.from.column)
    }
    if piece.kind == .king {
      castling = castling.filter { $0.row != piece.side.homeRow }
      if abs(move.to.column - move.from.column) == 2 {
        let isKingside = move.to.column == 6
        let corner = Square(row: move.from.row, column: isKingside ? 7 : 0)
        self[Square(row: move.from.row, column: isKingside ? 5 : 3)] = self[corner]
        self[corner] = nil
      }
    }
    // A rook that moves or is taken can no longer castle.
    castling.remove(move.from)
    castling.remove(move.to)
    self[move.from] = nil
    self[move.to] = move.promotion.map { Piece(side: piece.side, kind: $0) } ?? piece
    turn = turn.other
  }

  /// Moves that follow how the pieces move, but may leave the king in check.
  private func possibleMoves() -> [ChessMove] {
    var moves: [ChessMove] = []
    for square in Square.all {
      guard let piece = self[square], piece.side == turn else { continue }
      switch piece.kind {
      case .pawn: addPawnMoves(from: square, to: &moves)
      case .king:
        addMoves(from: square, along: Self.allDirections, reach: 1, to: &moves)
        addCastling(from: square, to: &moves)
      case .knight: addMoves(from: square, along: Self.knightJumps, reach: 1, to: &moves)
      case .bishop: addMoves(from: square, along: Self.diagonals, reach: 7, to: &moves)
      case .rook: addMoves(from: square, along: Self.straights, reach: 7, to: &moves)
      case .queen: addMoves(from: square, along: Self.allDirections, reach: 7, to: &moves)
      }
    }
    return moves
  }

  private static let straights = [(1, 0), (-1, 0), (0, 1), (0, -1)]
  private static let diagonals = [(1, 1), (1, -1), (-1, 1), (-1, -1)]
  private static let allDirections = straights + diagonals
  private static let knightJumps = [
    (1, 2), (2, 1), (-1, 2), (-2, 1), (1, -2), (2, -1), (-1, -2), (-2, -1),
  ]

  private func addMoves(
    from square: Square, along directions: [(Int, Int)], reach: Int, to moves: inout [ChessMove]
  ) {
    for (row, column) in directions {
      for distance in 1...reach {
        let target = Square(
          row: square.row + row * distance, column: square.column + column * distance)
        guard target.isOnBoard, self[target]?.side != turn else { break }
        moves.append(ChessMove(from: square, to: target))
        if self[target] != nil { break }
      }
    }
  }

  private func addPawnMoves(from square: Square, to moves: inout [ChessMove]) {
    func add(_ target: Square) {
      if target.row == turn.other.homeRow {
        for kind in [Kind.queen, .rook, .bishop, .knight] {
          moves.append(ChessMove(from: square, to: target, promotion: kind))
        }
      } else {
        moves.append(ChessMove(from: square, to: target))
      }
    }
    let ahead = Square(row: square.row + turn.forward, column: square.column)
    if ahead.isOnBoard, self[ahead] == nil {
      add(ahead)
      let further = Square(row: ahead.row + turn.forward, column: square.column)
      if square.row == turn.homeRow + turn.forward, self[further] == nil { add(further) }
    }
    for column in [square.column - 1, square.column + 1] {
      let target = Square(row: square.row + turn.forward, column: column)
      guard target.isOnBoard else { continue }
      if self[target]?.side == turn.other || target == enPassant { add(target) }
    }
  }

  private func addCastling(from square: Square, to moves: inout [ChessMove]) {
    let row = turn.homeRow
    guard square == Square(row: row, column: 4), !isAttacked(square, by: turn.other) else {
      return
    }
    func isEmpty(_ columns: [Int]) -> Bool {
      columns.allSatisfy { self[Square(row: row, column: $0)] == nil }
    }
    func isSafe(_ column: Int) -> Bool {
      !isAttacked(Square(row: row, column: column), by: turn.other)
    }
    // Where the king lands is checked with every other move.
    if castling.contains(Square(row: row, column: 7)), isEmpty([5, 6]), isSafe(5) {
      moves.append(ChessMove(from: square, to: Square(row: row, column: 6)))
    }
    if castling.contains(Square(row: row, column: 0)), isEmpty([1, 2, 3]), isSafe(3) {
      moves.append(ChessMove(from: square, to: Square(row: row, column: 2)))
    }
  }

  private func isAttacked(_ square: Square, by side: Side) -> Bool {
    func finds(_ kinds: Set<Kind>, along directions: [(Int, Int)], reach: Int) -> Bool {
      directions.contains { row, column in
        for distance in 1...reach {
          let target = Square(
            row: square.row + row * distance, column: square.column + column * distance)
          guard target.isOnBoard else { return false }
          if let piece = self[target] { return piece.side == side && kinds.contains(piece.kind) }
        }
        return false
      }
    }
    let pawnDirections = [(-side.forward, -1), (-side.forward, 1)]
    return finds([.pawn], along: pawnDirections, reach: 1)
      || finds([.knight], along: Self.knightJumps, reach: 1)
      || finds([.king], along: Self.allDirections, reach: 1)
      || finds([.bishop, .queen], along: Self.diagonals, reach: 7)
      || finds([.rook, .queen], along: Self.straights, reach: 7)
  }

  // MARK: Draws

  /// Neither side has enough pieces left to ever give checkmate.
  var hasInsufficientMaterial: Bool {
    let others = Square.all.compactMap { square in
      self[square].flatMap { $0.kind == .king ? nil : (square: square, kind: $0.kind) }
    }
    if others.isEmpty { return true }
    if others.count == 1 { return [.knight, .bishop].contains(others[0].kind) }
    // Any number of bishops that all stay on one colour.
    let colours = Set(others.map { ($0.square.row + $0.square.column).isMultiple(of: 2) })
    return others.allSatisfy { $0.kind == .bishop } && colours.count == 1
  }

  /// The same for two positions that count as repeated.
  var repetitionKey: String {
    let canTakeEnPassant =
      enPassant != nil
      && legalMoves().contains { $0.to == enPassant && self[$0.from]?.kind == .pawn }
    let pieces = board.map { piece in
      guard let piece else { return "." }
      let letter = piece.kind == .pawn ? "P" : piece.kind.letter
      return piece.side == .white ? letter : letter.lowercased()
    }
    let corners = Square.all.filter(castling.contains).map(\.name)
    let target = canTakeEnPassant ? enPassant?.name ?? "" : ""
    return "\(pieces.joined()) \(turn.rawValue) \(corners.joined()) \(target)"
  }
}

extension Square {
  /// Like "e4".
  public var name: String {
    guard isOnBoard else { return "?" }
    return "\(Array("abcdefgh")[column])\(row + 1)"
  }
}
