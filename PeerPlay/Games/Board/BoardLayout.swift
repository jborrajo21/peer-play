import GameCore

/// Where each square of an 8x8 board appears on screen.
struct BoardLayout: Equatable {
  /// False puts row 0 at the bottom, for the player whose pieces start there.
  let isFlipped: Bool

  /// The square shown at a position counted from the top left of the screen.
  func square(atRow row: Int, column: Int) -> Square {
    isFlipped ? Square(row: row, column: 7 - column) : Square(row: 7 - row, column: column)
  }

  /// Where a square is shown, counted from the top left of the screen.
  func position(of square: Square) -> (row: Int, column: Int) {
    isFlipped ? (square.row, 7 - square.column) : (7 - square.row, square.column)
  }
}

/// Builds a move square by square from the player's taps.
struct PathSelection: Equatable {
  private(set) var path: [Square] = []

  /// The squares that can be tapped next.
  func targets(in legalPaths: [[Square]]) -> Set<Square> {
    guard !path.isEmpty else { return [] }
    return Set(
      legalPaths.filter { $0.count > path.count && $0.starts(with: path) }.map { $0[path.count] })
  }

  /// Returns the finished path, if this tap completed a legal one.
  mutating func tap(_ square: Square, legalPaths: [[Square]]) -> [Square]? {
    if targets(in: legalPaths).contains(square) {
      path.append(square)
      guard legalPaths.contains(path) else { return nil }
      defer { path = [] }
      return path
    }
    let canStart = path != [square] && legalPaths.contains { $0.first == square }
    path = canStart ? [square] : []
    return nil
  }
}

extension Square {
  /// Like "c3", counted from the bottom left of the player on row 0.
  var name: String {
    let letter = Unicode.Scalar(UInt8(ascii: "a") + UInt8(clamping: column))
    return "\(Character(letter))\(row + 1)"
  }
}
