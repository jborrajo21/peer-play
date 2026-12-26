import GameCore

/// One phone's half of a maze. Row 0 lies along the shared edge.
public struct MazeHalf: Codable, Equatable, Sendable {
  public struct Cell: Codable, Hashable, Sendable {
    public let column: Int
    public let row: Int

    public init(_ column: Int, _ row: Int) { (self.column, self.row) = (column, row) }
  }

  /// The way between a cell and its neighbour on the right or below.
  public struct Passage: Codable, Hashable, Sendable {
    public let cell: Cell
    public let isDown: Bool

    public var other: Cell {
      isDown ? Cell(cell.column, cell.row + 1) : Cell(cell.column + 1, cell.row)
    }
  }

  public static let columns = 6
  public static let rows = 9

  /// Where there is no wall, not counting the gate.
  public internal(set) var passages: Set<Passage>
  /// Closed until the key on the other phone is collected.
  public internal(set) var gate: Passage
  /// Opens the gate on the other phone.
  public internal(set) var key: Cell

  static let cells = (0..<rows).flatMap { row in (0..<columns).map { Cell($0, row) } }
  static let allPassages = cells.flatMap { cell in
    [Passage(cell: cell, isDown: false), Passage(cell: cell, isDown: true)].filter {
      $0.other.column < columns && $0.other.row < rows
    }
  }

  /// All cells that can be reached without the gate.
  func region(from start: Cell) -> Set<Cell> { Self.region(from: start, through: passages) }

  static func region(from start: Cell, through passages: Set<Passage>) -> Set<Cell> {
    var (found, open): (Set<Cell>, [Cell]) = ([start], [start])
    while let cell = open.popLast() {
      for next in neighbours(of: cell, through: passages) where found.insert(next).inserted {
        open.append(next)
      }
    }
    return found
  }

  static func neighbours(of cell: Cell, through passages: Set<Passage>) -> [Cell] {
    let (left, up) = (Cell(cell.column - 1, cell.row), Cell(cell.column, cell.row - 1))
    return [
      Passage(cell: cell, isDown: false), Passage(cell: cell, isDown: true),
      Passage(cell: left, isDown: false), Passage(cell: up, isDown: true),
    ].filter(passages.contains).map { $0.cell == cell ? $0.other : $0.cell }
  }
}

/// A maze over both phones. Made from a seed, so both phones can build it themselves.
///
/// The way through is always the same in outline. The marble starts on the first phone, crosses
/// to fetch the second phone's key, returns through the gate which that opened, crosses again
/// at the other opening, and reaches the exit through the gate which the first phone's key opened.
public struct MazeLevel: Equatable, Sendable {
  /// Raise this whenever the same seed would give another level.
  public static let generatorVersion = 1

  public let halves: [Player: MazeHalf]
  /// Columns, as the first player sees them, where the shared edge is open.
  public let openings: Set<Int>
  public let firstPlayer: Player
  public let start: MazeHalf.Cell
  /// On the other phone.
  public let exit: MazeHalf.Cell

  public func half(of player: Player) -> MazeHalf { halves[player]! }

  /// The open columns as this player sees them.
  public func openings(for player: Player) -> Set<Int> {
    player == firstPlayer ? openings : Set(openings.map(Self.mirrored))
  }

  public static func mirrored(_ column: Int) -> Int { MazeHalf.columns - 1 - column }

  public init(seed: UInt64, firstPlayer: Player) {
    var generator = SplitMix64(seed: seed)
    while true {
      if let level = MazeLevel(using: &generator, firstPlayer: firstPlayer) {
        self = level
        return
      }
    }
  }

  /// Fails when the random parts do not fit together, which another attempt will.
  private init?(using generator: inout SplitMix64, firstPlayer: Player) {
    typealias Cell = MazeHalf.Cell
    func pick(_ cells: Set<Cell>, _ generator: inout SplitMix64) -> Cell? {
      // Sets have no fixed order, and both phones must pick the same cell.
      let sorted = MazeHalf.cells.filter(cells.contains)
      return sorted.isEmpty ? nil : sorted[generator.next(below: sorted.count)]
    }

    // The first phone has two regions with a gate between them.
    let first = Self.randomTree(using: &generator)
    guard let gate = Self.split(first, using: &generator) else { return nil }
    let firstPassages = first.subtracting([gate])
    var near = MazeHalf.region(from: gate.cell, through: firstPassages)
    var far = MazeHalf.region(from: gate.other, through: firstPassages)
    if generator.next(below: 2) == 0 { swap(&near, &far) }

    // The second phone has two regions with no way between them, and a gate before the exit.
    let second = Self.randomTree(using: &generator)
    guard let wall = Self.split(second, using: &generator) else { return nil }
    let apart = second.subtracting([wall])
    var fetching = MazeHalf.region(from: wall.cell, through: apart)
    var leaving = MazeHalf.region(from: wall.other, through: apart)
    if generator.next(below: 2) == 0 { swap(&fetching, &leaving) }

    func columns(_ mine: Set<Cell>, _ theirs: Set<Cell>) -> [Int] {
      (0..<MazeHalf.columns).filter {
        mine.contains(Cell($0, 0)) && theirs.contains(Cell(Self.mirrored($0), 0))
      }
    }
    let (out, back) = (columns(near, fetching), columns(far, leaving))
    guard !out.isEmpty, !back.isEmpty else { return nil }
    let outColumn = out[generator.next(below: out.count)]
    let backColumn = back[generator.next(below: back.count)]
    let arrival = Cell(Self.mirrored(backColumn), 0)

    let exitGates = MazeHalf.allPassages.filter { passage in
      guard apart.contains(passage), leaving.contains(passage.cell) else { return false }
      let rest = apart.subtracting([passage])
      let reached = MazeHalf.region(from: arrival, through: rest)
      return leaving.count - reached.count >= 4 && reached.count >= 4
    }
    guard !exitGates.isEmpty else { return nil }
    let exitGate = exitGates[generator.next(below: exitGates.count)]
    let secondPassages = apart.subtracting([exitGate])
    let beyond = leaving.subtracting(MazeHalf.region(from: arrival, through: secondPassages))

    let (outCell, inCell) = (Cell(outColumn, 0), Cell(Self.mirrored(outColumn), 0))
    guard let start = pick(near.filter { $0.row >= 4 }, &generator),
      let firstKey = pick(near.union(far).subtracting([start, outCell]), &generator),
      let secondKey = pick(fetching.subtracting([inCell]).filter { $0.row >= 2 }, &generator),
      let exit = pick(beyond.filter { $0.row >= 2 }, &generator)
    else { return nil }
    self.firstPlayer = firstPlayer
    (self.start, self.exit) = (start, exit)
    openings = [outColumn, backColumn]
    halves = [
      firstPlayer: MazeHalf(passages: firstPassages, gate: gate, key: firstKey),
      firstPlayer.other: MazeHalf(passages: secondPassages, gate: exitGate, key: secondKey),
    ]
  }

  /// Ways that connect all cells without any loop.
  private static func randomTree(using generator: inout SplitMix64) -> Set<MazeHalf.Passage> {
    var path = [MazeHalf.cells[generator.next(below: MazeHalf.cells.count)]]
    var visited = Set(path)
    var tree = Set<MazeHalf.Passage>()
    let all = Set(MazeHalf.allPassages)
    while let cell = path.last {
      let choices = MazeHalf.neighbours(of: cell, through: all).filter { !visited.contains($0) }
      guard !choices.isEmpty else {
        path.removeLast()
        continue
      }
      let next = choices[generator.next(below: choices.count)]
      let isForward = next.column > cell.column || next.row > cell.row
      tree.insert(
        MazeHalf.Passage(cell: isForward ? cell : next, isDown: next.row != cell.row))
      visited.insert(next)
      path.append(next)
    }
    return tree
  }

  /// A way without which the tree falls into two large parts that both reach the shared edge.
  private static func split(
    _ tree: Set<MazeHalf.Passage>, using generator: inout SplitMix64
  ) -> MazeHalf.Passage? {
    let choices = MazeHalf.allPassages.filter { passage in
      guard tree.contains(passage) else { return false }
      let part = MazeHalf.region(from: passage.cell, through: tree.subtracting([passage]))
      let onEdge = part.count { $0.row == 0 }
      return (16...MazeHalf.cells.count - 16).contains(part.count)
        && (1..<MazeHalf.columns).contains(onEdge)
    }
    return choices.isEmpty ? nil : choices[generator.next(below: choices.count)]
  }
}
