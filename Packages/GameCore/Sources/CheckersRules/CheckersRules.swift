import GameCore

/// English draughts.
public enum CheckersRules: GameRules {
  public struct Piece: Codable, Equatable, Sendable {
    public let owner: Player
    public var isKing = false
  }

  public struct State: Codable, Equatable, Sendable {
    /// 64 squares in the order of `Square.all`.
    var board: [Piece?]
    var turn: Player
    /// Half-moves since a capture or a man moved.
    var quietMoves = 0
    var lastMove: [Square] = []
  }

  public struct Move: Codable, Equatable, Hashable, Sendable {
    /// Every square visited, starting with the piece's own.
    public let path: [Square]

    public init(path: [Square]) {
      self.path = path
    }
  }

  public struct PlayerView: Codable, Equatable, Sendable {
    public let board: [Piece?]
    public let turn: Player
    public let lastMove: [Square]
    /// All moves the player to move can make.
    public let legalMoves: [Move]

    public subscript(square: Square) -> Piece? { board[square.row * 8 + square.column] }
  }

  static let quietMoveLimit = 80

  public static func initial(seed: UInt64, firstPlayer: Player) -> State {
    let board = Square.all.map { square -> Piece? in
      guard (square.row + square.column).isMultiple(of: 2) else { return nil }
      return switch square.row {
      case 0...2: Piece(owner: .host)
      case 5...7: Piece(owner: .guest)
      default: nil
      }
    }
    return State(board: board, turn: firstPlayer)
  }

  public static func apply(_ move: Move, by player: Player, to state: inout State) throws {
    guard outcome(of: state) == nil else { throw MoveError.gameOver }
    guard state.turn == player else { throw MoveError.notYourTurn }
    guard legalMoves(in: state).contains(move) else { throw MoveError.notAllowed }
    perform(move, on: &state)
  }

  public static func view(of state: State, for player: Player) -> PlayerView {
    PlayerView(
      board: state.board, turn: state.turn, lastMove: state.lastMove,
      legalMoves: outcome(of: state) == nil ? legalMoves(in: state) : [])
  }

  public static func outcome(of state: State) -> Outcome? {
    // This also covers having no pieces left.
    if legalMoves(in: state).isEmpty { return .win(state.turn.other) }
    return state.quietMoves >= quietMoveLimit ? .draw : nil
  }

  /// Moves a piece along an already checked path.
  static func perform(_ move: Move, on state: inout State) {
    guard let start = move.path.first, let end = move.path.last, var piece = state[start] else {
      return
    }
    state[start] = nil
    var hasCaptured = false
    for (from, to) in zip(move.path, move.path.dropFirst()) where abs(from.row - to.row) == 2 {
      state[middle(from, to)] = nil
      hasCaptured = true
    }
    state.quietMoves = hasCaptured || !piece.isKing ? 0 : state.quietMoves + 1
    if end.row == lastRow(for: piece.owner) { piece.isKing = true }
    state[end] = piece
    state.turn = state.turn.other
    state.lastMove = move.path
  }

  static func legalMoves(in state: State) -> [Move] {
    var captures: [Move] = []
    var steps: [Move] = []
    for square in Square.all {
      guard let piece = state[square], piece.owner == state.turn else { continue }
      addCaptures(from: [square], piece: piece, state: state, captured: [], to: &captures)
      guard captures.isEmpty else { continue }
      for (row, column) in directions(for: piece) {
        let target = Square(row: square.row + row, column: square.column + column)
        if target.isOnBoard, state[target] == nil { steps.append(Move(path: [square, target])) }
      }
    }
    return captures.isEmpty ? steps : captures
  }

  /// Adds every complete sequence of jumps that continues `path`.
  private static func addCaptures(
    from path: [Square], piece: Piece, state: State, captured: Set<Square>,
    to moves: inout [Move]
  ) {
    let square = path[path.count - 1]
    var canContinue = false
    let isCrownedNow = path.count > 1 && !piece.isKing && square.row == lastRow(for: piece.owner)
    if !isCrownedNow {
      for (row, column) in directions(for: piece) {
        let over = Square(row: square.row + row, column: square.column + column)
        let landing = Square(row: square.row + 2 * row, column: square.column + 2 * column)
        guard landing.isOnBoard, !captured.contains(over), state[over]?.owner == piece.owner.other,
          // The piece's own starting square is free once it has left.
          state[landing] == nil || landing == path[0]
        else { continue }
        canContinue = true
        addCaptures(
          from: path + [landing], piece: piece, state: state, captured: captured.union([over]),
          to: &moves)
      }
    }
    if !canContinue, path.count > 1 { moves.append(Move(path: path)) }
  }

  private static func directions(for piece: Piece) -> [(Int, Int)] {
    let forward = piece.owner == .host ? 1 : -1
    let ahead = [(forward, -1), (forward, 1)]
    return piece.isKing ? ahead + [(-forward, -1), (-forward, 1)] : ahead
  }

  private static func lastRow(for player: Player) -> Int { player == .host ? 7 : 0 }

  private static func middle(_ from: Square, _ to: Square) -> Square {
    Square(row: (from.row + to.row) / 2, column: (from.column + to.column) / 2)
  }
}

extension CheckersRules.State {
  /// The square must be on the board.
  subscript(square: Square) -> CheckersRules.Piece? {
    get { board[square.row * 8 + square.column] }
    set { board[square.row * 8 + square.column] = newValue }
  }
}
