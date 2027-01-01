import GameCore

/// Draw lines between dots. Whoever draws the fourth side of a box gets it and goes again.
public enum DotsAndBoxesRules: GameRules {
  public static let tableSizes = [2, 3, 4]

  /// A line between two dots next to each other. Where it is depends on the grid.
  public struct Line: Codable, Hashable, Sendable {
    /// Horizontal lines come first, row by row from the top, then vertical ones.
    public let index: Int

    public init(from decoder: any Decoder) throws {
      let container = try decoder.singleValueContainer()
      index = try container.decode(Int.self)
      guard (0..<Grid.large.lineCount).contains(index) else {
        throw DecodingError.dataCorruptedError(
          in: container, debugDescription: "Not a line between two dots")
      }
    }

    public func encode(to encoder: any Encoder) throws {
      var container = encoder.singleValueContainer()
      try container.encode(index)
    }

    fileprivate init(index: Int) { self.index = index }
  }

  /// The dots and everything between them.
  public struct Grid: Sendable {
    /// For two. The number of boxes is odd, so there is always a winner.
    public static let small = Grid(size: 5)
    /// For more, so that everyone gets enough turns.
    public static let large = Grid(size: 6)

    public static func grid(for players: Int) -> Grid { players == 2 ? small : large }

    /// Boxes along each side.
    public let size: Int
    public let lines: [Line]
    /// The four sides of each box.
    public let sides: [[Line]]
    private let boxesOfLine: [[Int]]

    public var boxCount: Int { size * size }
    public var lineCount: Int { 2 * size * (size + 1) }

    private init(size: Int) {
      self.size = size
      lines = (0..<2 * size * (size + 1)).map { Line(index: $0) }
      var boxes = [[Int]](repeating: [], count: lines.count)
      var sides: [[Line]] = []
      for box in 0..<size * size {
        let (row, column) = (box / size, box % size)
        let indices = [
          row * size + column, (row + 1) * size + column,
          size * (size + 1) + row * (size + 1) + column,
          size * (size + 1) + row * (size + 1) + column + 1,
        ]
        for index in indices { boxes[index].append(box) }
        sides.append(indices.map { Line(index: $0) })
      }
      (self.sides, boxesOfLine) = (sides, boxes)
    }

    /// To the right of a dot.
    public func horizontal(row: Int, column: Int) -> Line { Line(index: row * size + column) }

    /// Below a dot.
    public func vertical(row: Int, column: Int) -> Line {
      Line(index: size * (size + 1) + row * (size + 1) + column)
    }

    public func isHorizontal(_ line: Line) -> Bool { line.index < size * (size + 1) }

    /// The row and the column of the dot at the left end or the top.
    public func start(of line: Line) -> (row: Int, column: Int) {
      if isHorizontal(line) { return (line.index / size, line.index % size) }
      let index = line.index - size * (size + 1)
      return (index / (size + 1), index % (size + 1))
    }

    /// The one or two boxes that it is a side of, counted row by row.
    public func boxes(of line: Line) -> [Int] {
      boxesOfLine.indices.contains(line.index) ? boxesOfLine[line.index] : []
    }
  }

  /// Who has each box, counted row by row. Nil if nobody does.
  ///
  /// It can come from the other phone or a saved file. Decoding refuses any that does not fit.
  public struct Owners: Codable, Equatable, Sendable {
    var players: [Player?]

    init(_ grid: Grid = .small) { players = Array(repeating: nil, count: grid.boxCount) }

    /// The number of boxes tells which one it is.
    var grid: Grid { players.count == Grid.small.boxCount ? .small : .large }

    public init(from decoder: any Decoder) throws {
      let container = try decoder.singleValueContainer()
      players = try container.decode([Player?].self)
      guard [Grid.small, .large].contains(where: { $0.boxCount == players.count }) else {
        throw DecodingError.dataCorruptedError(
          in: container, debugDescription: "Not the owners of all boxes")
      }
    }

    public func encode(to encoder: any Encoder) throws {
      var container = encoder.singleValueContainer()
      try container.encode(players)
    }

    public internal(set) subscript(box: Int) -> Player? {
      get { players[box] }
      set { players[box] = newValue }
    }

    public func count(of player: Player) -> Int { players.count { $0 == player } }
  }

  public struct State: Codable, Equatable, Sendable {
    /// In the order of their turns.
    var players = Player.pair
    /// In the order in which they were drawn.
    var lines: [Line] = []
    var owners = Owners()
    var turn: Player
  }

  public struct Move: Codable, Equatable, Hashable, Sendable {
    public let line: Line

    public init(line: Line) {
      self.line = line
    }
  }

  public struct PlayerView: Codable, Equatable, Sendable {
    public let lines: [Line]
    public let owners: Owners
    public let turn: Player

    public var grid: Grid { owners.grid }

    public func score(of player: Player) -> Int { owners.count(of: player) }
  }

  public static func initial(seed: UInt64, firstPlayer: Player) -> State {
    initial(seed: seed, firstPlayer: firstPlayer, players: 2)
  }

  public static func initial(seed: UInt64, firstPlayer: Player, players: Int) -> State {
    State(
      players: Player.table(of: players), owners: Owners(.grid(for: players)), turn: firstPlayer)
  }

  public static func apply(_ move: Move, by player: Player, to state: inout State) throws {
    guard outcome(of: state) == nil else { throw MoveError.gameOver }
    guard state.turn == player else { throw MoveError.notYourTurn }
    let grid = state.owners.grid
    guard move.line.index < grid.lineCount, !state.lines.contains(move.line) else {
      throw MoveError.notAllowed
    }
    state.lines.append(move.line)
    let drawn = Set(state.lines)
    let finished = grid.boxes(of: move.line).filter { grid.sides[$0].allSatisfy(drawn.contains) }
    for box in finished { state.owners[box] = player }
    if finished.isEmpty { state.turn = state.players.next(after: player) }
  }

  public static func view(of state: State, for player: Player) -> PlayerView {
    PlayerView(lines: state.lines, owners: state.owners, turn: state.turn)
  }

  /// All boxes are played, even once the winner is certain.
  public static func outcome(of state: State) -> Outcome? {
    guard state.lines.count == state.owners.grid.lineCount else { return nil }
    let most = state.players.map(state.owners.count).max()
    let best = state.players.filter { state.owners.count(of: $0) == most }
    if best.count == 1 { return .win(best[0]) }
    return best.count == state.players.count ? .draw : .winners(best)
  }

  /// The lines are in order, so they tell who has each box and whose turn it is.
  public static func isPossible(_ state: State) -> Bool {
    let count = state.players.count
    return tableSizes.contains(count)
      && state.players.contains { first in
        var played = initial(seed: 0, firstPlayer: first, players: count)
        return state.lines.allSatisfy {
          (try? apply(Move(line: $0), by: played.turn, to: &played)) != nil
        } && played == state
      }
  }
}
