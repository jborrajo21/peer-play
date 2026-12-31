import GameCore

extension ConnectFourRules: ComputerPlayable {
  /// How many positions the computer looks at before a move, at most.
  static let computerLimit = 400_000

  public static func computerMove(
    in view: PlayerView, for player: Player, difficulty: Difficulty,
    using generator: inout SplitMix64
  ) -> Move? {
    var columns = view.grid.openColumns
    guard view.turn == player, view.winningLine.isEmpty, !columns.isEmpty else { return nil }
    // Chance decides between equal moves, so that games differ.
    generator.shuffle(&columns)
    var search = ConnectFourSearch(limit: computerLimit)
    let position = ConnectFourPosition(view.grid, turn: player)
    switch difficulty {
    case .easy:
      if generator.chance(0.25) { return Move(column: columns[0]) }
      return Move(column: search.best(of: columns, in: position, depth: 2))
    case .medium: return Move(column: search.best(of: columns, in: position, depth: 4))
    case .hard: return Move(column: search.best(of: columns, in: position, depth: 42))
    }
  }
}

/// The grid as bits, seven for each column from the bottom up. The highest one stays empty, so
/// that lines do not run on into the next column.
struct ConnectFourPosition {
  /// Discs of the player to move, and of the other one.
  private(set) var mine: UInt64 = 0
  private(set) var theirs: UInt64 = 0
  private(set) var heights = [Int](repeating: 0, count: ConnectFourRules.columnCount)
  private(set) var count = 0

  init(_ grid: ConnectFourRules.Grid, turn: Player) {
    for (column, discs) in grid.columns.enumerated() {
      heights[column] = discs.count
      count += discs.count
      for (row, player) in discs.enumerated() {
        let bit = Self.bit(column, row)
        if player == turn { mine |= bit } else { theirs |= bit }
      }
    }
  }

  private static func bit(_ column: Int, _ row: Int) -> UInt64 { 1 << UInt64(column * 7 + row) }

  func isOpen(_ column: Int) -> Bool { heights[column] < ConnectFourRules.rowCount }

  /// Drops a disc and passes the turn on.
  mutating func drop(in column: Int) {
    let new = mine | Self.bit(column, heights[column])
    (mine, theirs) = (theirs, new)
    heights[column] += 1
    count += 1
  }

  /// Whether the player who moved last has four in a row.
  var isLost: Bool {
    for shift in [1, 6, 7, 8] as [UInt64] {
      let pairs = theirs & (theirs >> shift)
      if pairs & (pairs >> (2 * shift)) != 0 { return true }
    }
    return false
  }

  /// All 69 lines of four.
  private static let lines: [UInt64] = {
    var lines: [UInt64] = []
    for column in 0..<ConnectFourRules.columnCount {
      for row in 0..<ConnectFourRules.rowCount {
        for (right, up) in [(1, 0), (0, 1), (1, 1), (1, -1)] {
          let end = (column + 3 * right, row + 3 * up)
          guard end.0 < ConnectFourRules.columnCount,
            (0..<ConnectFourRules.rowCount).contains(end.1)
          else { continue }
          lines.append(
            (0..<4).reduce(0) { $0 | bit(column + $1 * right, row + $1 * up) })
        }
      }
    }
    return lines
  }()

  /// Lines that one player alone has discs in, for the player to move. More discs count more.
  var value: Int {
    var total = 0
    for line in Self.lines {
      let (own, other) = ((mine & line).nonzeroBitCount, (theirs & line).nonzeroBitCount)
      if other == 0 { total += Self.worth[own] } else if own == 0 { total -= Self.worth[other] }
    }
    return total
  }

  private static let worth = [0, 1, 6, 24, 0]
}

/// Looks ahead with alpha-beta search.
struct ConnectFourSearch {
  private static let win = 100_000
  /// Columns in the middle are part of more lines, so they are tried first.
  private static let order = [3, 2, 4, 1, 5, 0, 6]
  let limit: Int
  private(set) var count = 0

  init(limit: Int) { self.limit = limit }

  /// Looks one move further at a time, until `depth` or the limit. The first of equal columns
  /// wins.
  mutating func best(of columns: [Int], in position: ConnectFourPosition, depth: Int) -> Int {
    var ordered = columns
    for depth in 1...min(depth, 42 - position.count) {
      var (best, alpha) = (ordered[0], -Self.win * 2)
      for column in ordered {
        var next = position
        next.drop(in: column)
        let score = -search(next, depth: depth - 1, -Self.win * 2, -alpha, ply: 1)
        // A search that was cut short proves nothing.
        if count > limit { return ordered[0] }
        if score > alpha { (best, alpha) = (column, score) }
      }
      ordered.removeAll { $0 == best }
      ordered.insert(best, at: 0)
      if abs(alpha) > Self.win / 2 { break }
    }
    return ordered[0]
  }

  private mutating func search(
    _ position: ConnectFourPosition, depth: Int, _ alpha: Int, _ beta: Int, ply: Int
  ) -> Int {
    count += 1
    if count > limit { return 0 }
    // An early win is better than a late one, and a late loss better than an early one.
    if position.isLost { return ply - Self.win }
    if position.count == 42 { return 0 }
    if depth <= 0 { return position.value }
    var alpha = alpha
    for column in Self.order where position.isOpen(column) {
      var next = position
      next.drop(in: column)
      alpha = max(alpha, -search(next, depth: depth - 1, -beta, -alpha, ply: ply + 1))
      if alpha >= beta || count > limit { break }
    }
    return alpha
  }
}
