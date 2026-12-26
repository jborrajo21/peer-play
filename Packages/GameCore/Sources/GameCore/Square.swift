/// A square on an 8x8 board. Row 0 is the host's back row.
public struct Square: Codable, Hashable, Sendable {
  public let row: Int
  public let column: Int

  public init(row: Int, column: Int) {
    self.row = row
    self.column = column
  }

  public var isOnBoard: Bool { (0..<8).contains(row) && (0..<8).contains(column) }

  /// Row by row from the host's left corner.
  public static let all = (0..<8).flatMap { row in
    (0..<8).map { Square(row: row, column: $0) }
  }
}
