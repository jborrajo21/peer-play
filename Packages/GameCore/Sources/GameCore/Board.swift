/// The pieces on an 8x8 board.
///
/// Boards and squares can come from the other phone or from a saved file. Decoding refuses any
/// that do not fit, so that the rest of the code need not check.
public struct Board<Piece: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
  /// In the order of `Square.all`.
  private var squares: [Piece?]

  public init(_ piece: (Square) -> Piece? = { _ in nil }) {
    squares = Square.all.map(piece)
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    squares = try container.decode([Piece?].self)
    guard squares.count == Square.all.count else {
      throw DecodingError.dataCorruptedError(
        in: container, debugDescription: "A board has 64 squares")
    }
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(squares)
  }

  /// The square must be on the board.
  public subscript(square: Square) -> Piece? {
    get { squares[square.row * 8 + square.column] }
    set { squares[square.row * 8 + square.column] = newValue }
  }

  public var pieces: [Piece] { squares.compactMap { $0 } }

  public func firstSquare(with piece: Piece) -> Square? {
    squares.firstIndex(of: piece).map { Square.all[$0] }
  }
}
