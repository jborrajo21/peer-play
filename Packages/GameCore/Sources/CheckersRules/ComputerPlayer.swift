import GameCore

extension CheckersRules: ComputerPlayable {
  /// How many positions the computer looks at before a move, at most.
  static let computerLimit = 20_000

  public static func computerMove(
    in view: PlayerView, for player: Player, difficulty: Difficulty,
    using generator: inout SplitMix64
  ) -> Move? {
    guard view.turn == player, !view.legalMoves.isEmpty else { return nil }
    if view.legalMoves.count == 1 { return view.legalMoves[0] }
    // Chance decides between equal moves, so that games differ.
    var moves = view.legalMoves
    generator.shuffle(&moves)
    let state = State(board: view.board, turn: player, lastMove: view.lastMove)
    var search = CheckersSearch(limit: computerLimit)
    switch difficulty {
    case .easy:
      if generator.chance(0.3) { return moves[0] }
      return search.best(of: moves, in: state, depth: 1)
    case .medium: return search.best(of: moves, in: state, depth: 3)
    case .hard: return search.best(of: moves, in: state, depth: 20)
    }
  }
}

/// Looks ahead with alpha-beta search.
struct CheckersSearch {
  private static let win = 100_000
  let limit: Int
  private(set) var count = 0

  init(limit: Int) { self.limit = limit }

  /// Looks one move further at a time, until `depth` or the limit. The first of equal moves wins.
  mutating func best(
    of moves: [CheckersRules.Move], in state: CheckersRules.State, depth: Int
  ) -> CheckersRules.Move? {
    var ordered = moves
    for depth in 1...depth {
      var (best, alpha) = (ordered.first, -Self.win * 2)
      for move in ordered {
        var next = state
        CheckersRules.perform(move, on: &next)
        let score = -search(next, depth: depth - 1, -Self.win * 2, -alpha, ply: 1)
        // A search that was cut short proves nothing.
        if count > limit { return ordered.first }
        if score > alpha { (best, alpha) = (move, score) }
      }
      if let best, let index = ordered.firstIndex(of: best) {
        ordered.remove(at: index)
        ordered.insert(best, at: 0)
      }
      if abs(alpha) > Self.win / 2 { break }
    }
    return ordered.first
  }

  private mutating func search(
    _ state: CheckersRules.State, depth: Int, _ alpha: Int, _ beta: Int, ply: Int
  ) -> Int {
    count += 1
    if count > limit { return 0 }
    if state.quietMoves >= CheckersRules.quietMoveLimit { return 0 }
    let moves = CheckersRules.legalMoves(in: state)
    guard let first = moves.first else { return ply - Self.win }
    // Captures must be made, so a position in the middle of them says nothing.
    let isCapture = abs(first.path[0].row - first.path[1].row) == 2
    if depth <= 0, !isCapture { return value(of: state) }
    var alpha = alpha
    for move in moves {
      var next = state
      CheckersRules.perform(move, on: &next)
      alpha = max(alpha, -search(next, depth: depth - 1, -beta, -alpha, ply: ply + 1))
      if alpha >= beta || count > limit { break }
    }
    return alpha
  }

  /// In hundredths of a man, for the player to move.
  private func value(of state: CheckersRules.State) -> Int {
    var (total, pieces) = (0, 0)
    var kings: [(Square, Player)] = []
    for square in Square.all {
      guard let piece = state.board[square] else { continue }
      pieces += 1
      let sign = piece.owner == state.turn ? 1 : -1
      // Kings and pieces in the middle can do more.
      let middle = min(square.column, 7 - square.column) * 2
      if piece.isKing {
        kings.append((square, piece.owner))
        total += sign * (150 + middle + min(square.row, 7 - square.row) * 2)
      } else {
        let steps = piece.owner == .host ? square.row : 7 - square.row
        // Men at home keep the other player from getting kings.
        total += sign * (100 + middle + steps * 3 + (steps == 0 ? 8 : 0))
      }
    }
    // Near the end, the player who is ahead has to come closer to win.
    if pieces <= 8, abs(total) > 50 {
      var distance = 0
      for (square, owner) in kings where (owner == state.turn) == (total > 0) {
        distance +=
          Square.all.filter { state.board[$0]?.owner == owner.other }
          .map { max(abs($0.row - square.row), abs($0.column - square.column)) }.min() ?? 0
      }
      total += total > 0 ? -distance * 3 : distance * 3
    }
    return total
  }
}
