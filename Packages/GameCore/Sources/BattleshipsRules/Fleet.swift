import GameCore

public struct Cell: Codable, Hashable, Sendable {
  public static let boardSize = 10

  public let x: Int
  public let y: Int

  public init(x: Int, y: Int) {
    self.x = x
    self.y = y
  }

  public var isOnBoard: Bool {
    (0..<Self.boardSize).contains(x) && (0..<Self.boardSize).contains(y)
  }

  /// Row by row from the top left.
  public static let all = (0..<boardSize).flatMap { y in
    (0..<boardSize).map { Cell(x: $0, y: y) }
  }
}

public struct Ship: Codable, Equatable, Sendable {
  /// The top or left end.
  public var origin: Cell
  public let length: Int
  public var isVertical: Bool

  public init(origin: Cell, length: Int, isVertical: Bool) {
    self.origin = origin
    self.length = length
    self.isVertical = isVertical
  }

  public var cells: [Cell] {
    // The length may come from the other phone, so it can be anything.
    (0..<max(0, min(length, Cell.boardSize))).map {
      isVertical
        ? Cell(x: origin.x, y: origin.y + $0) : Cell(x: origin.x + $0, y: origin.y)
    }
  }
}

public enum Fleet {
  public static let lengths = [5, 4, 3, 3, 2]

  public static func isValid(_ ships: [Ship]) -> Bool {
    guard ships.map(\.length).sorted(by: >) == lengths,
      // Checked first so that the additions in `cells` cannot overflow.
      ships.allSatisfy(\.origin.isOnBoard)
    else { return false }
    let cells = ships.flatMap(\.cells)
    return cells.allSatisfy(\.isOnBoard) && Set(cells).count == cells.count
  }

  public static func random(using generator: inout SplitMix64) -> [Ship] {
    while true {
      let ships = lengths.map { length in
        let isVertical = generator.next(below: 2) == 0
        let along = generator.next(below: Cell.boardSize - length + 1)
        let across = generator.next(below: Cell.boardSize)
        return Ship(
          origin: isVertical ? Cell(x: across, y: along) : Cell(x: along, y: across),
          length: length, isVertical: isVertical)
      }
      if isValid(ships) { return ships }
    }
  }
}
