/// A square on an 8x8 board. Row 0 is the first player's back row.
public struct Square: Codable, Hashable, Sendable {
  public let row: Int
  public let column: Int

  public init(row: Int, column: Int) {
    self.row = row
    self.column = column
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    row = try container.decode(Int.self, forKey: .row)
    column = try container.decode(Int.self, forKey: .column)
    guard isOnBoard else {
      throw DecodingError.dataCorruptedError(
        forKey: .row, in: container, debugDescription: "Not a square on the board")
    }
  }

  public var isOnBoard: Bool { (0..<8).contains(row) && (0..<8).contains(column) }

  /// Like "e4", counted from the left of the player on row 0.
  public var name: String {
    guard isOnBoard else { return "?" }
    return "\(Array("abcdefgh")[column])\(row + 1)"
  }

  /// Row by row from the first player's left corner.
  public static let all = (0..<8).flatMap { row in
    (0..<8).map { Square(row: row, column: $0) }
  }
}
