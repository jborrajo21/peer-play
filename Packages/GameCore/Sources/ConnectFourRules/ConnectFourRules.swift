import GameCore

/// Drop discs into seven columns. The first with four in a row wins.
public enum ConnectFourRules: GameRules {
  public static let columnCount = 7
  public static let rowCount = 6

  /// A place in the grid. Row 0 is at the bottom.
  public struct Place: Codable, Equatable, Hashable, Sendable {
    public let column: Int
    public let row: Int

    public init(column: Int, row: Int) {
      (self.column, self.row) = (column, row)
    }

    public init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      column = try container.decode(Int.self, forKey: .column)
      row = try container.decode(Int.self, forKey: .row)
      guard (0..<columnCount).contains(column), (0..<rowCount).contains(row) else {
        throw DecodingError.dataCorruptedError(
          forKey: .column, in: container, debugDescription: "Not a place in the grid")
      }
    }
  }

  /// The discs in each column, from the bottom up.
  ///
  /// It can come from the other phone or a saved file. Decoding refuses any that does not fit.
  public struct Grid: Codable, Equatable, Sendable {
    public private(set) var columns = [[Player]](repeating: [], count: columnCount)

    init() {}

    public init(from decoder: any Decoder) throws {
      let container = try decoder.singleValueContainer()
      columns = try container.decode([[Player]].self)
      guard columns.count == columnCount, columns.allSatisfy({ $0.count <= rowCount }) else {
        throw DecodingError.dataCorruptedError(
          in: container, debugDescription: "Not a grid of seven columns and six rows")
      }
    }

    public func encode(to encoder: any Encoder) throws {
      var container = encoder.singleValueContainer()
      try container.encode(columns)
    }

    public subscript(place: Place) -> Player? {
      guard columns.indices.contains(place.column),
        columns[place.column].indices.contains(place.row)
      else { return nil }
      return columns[place.column][place.row]
    }

    public var isFull: Bool { columns.allSatisfy { $0.count == rowCount } }

    /// The columns that still have room, from left to right.
    public var openColumns: [Int] {
      columns.indices.filter { columns[$0].count < rowCount }
    }

    var discCount: Int { columns.reduce(0) { $0 + $1.count } }

    /// Four or more of the player's discs in a row through this place, or none.
    func line(through place: Place) -> [Place] {
      guard let player = self[place] else { return [] }
      var line: [Place] = []
      for (right, up) in [(1, 0), (0, 1), (1, 1), (1, -1)] {
        func reach(_ sign: Int) -> [Place] {
          (1..<columnCount).lazy.map {
            Place(column: place.column + sign * right * $0, row: place.row + sign * up * $0)
          }.prefix { self[$0] == player }.map { $0 }
        }
        let whole = reach(-1).reversed() + [place] + reach(1)
        // One disc can finish two lines at once.
        if whole.count >= 4 { line += whole.filter { !line.contains($0) } }
      }
      return line
    }

    mutating func drop(_ player: Player, in column: Int) -> Place {
      columns[column].append(player)
      return Place(column: column, row: columns[column].count - 1)
    }
  }

  public struct State: Codable, Equatable, Sendable {
    var grid = Grid()
    var turn: Player
    var last: Place?
  }

  public struct Move: Codable, Equatable, Hashable, Sendable {
    public let column: Int

    public init(column: Int) {
      self.column = column
    }
  }

  public struct PlayerView: Codable, Equatable, Sendable {
    public let grid: Grid
    public let turn: Player
    /// Where the last disc landed.
    public let last: Place?
    /// The discs that won, or none.
    public let winningLine: [Place]
  }

  public static func initial(seed: UInt64, firstPlayer: Player) -> State {
    State(turn: firstPlayer)
  }

  public static func apply(_ move: Move, by player: Player, to state: inout State) throws {
    guard outcome(of: state) == nil else { throw MoveError.gameOver }
    guard state.turn == player else { throw MoveError.notYourTurn }
    guard state.grid.openColumns.contains(move.column) else { throw MoveError.notAllowed }
    state.last = state.grid.drop(player, in: move.column)
    state.turn = player.other
  }

  public static func view(of state: State, for player: Player) -> PlayerView {
    PlayerView(
      grid: state.grid, turn: state.turn, last: state.last,
      winningLine: state.last.map(state.grid.line) ?? [])
  }

  public static func outcome(of state: State) -> Outcome? {
    if let last = state.last, let player = state.grid[last],
      !state.grid.line(through: last).isEmpty
    {
      return .win(player)
    }
    return state.grid.isFull ? .draw : nil
  }

  public static func isPossible(_ state: State) -> Bool {
    let discs = state.grid.columns.flatMap { $0 }
    let mine = discs.count { $0 == state.turn }
    let ahead = discs.count - 2 * mine
    guard let last = state.last else { return discs.isEmpty }
    // The last disc is on top of its column, and only it can have finished a line.
    guard (0...1).contains(ahead), state.grid[last] == state.turn.other,
      state.grid.columns[last.column].count == last.row + 1
    else { return false }
    let winning = Set(state.grid.line(through: last))
    return state.grid.columns.indices.allSatisfy { column in
      state.grid.columns[column].indices.allSatisfy { row in
        let place = Place(column: column, row: row)
        return winning.contains(place) || state.grid.line(through: place).isEmpty
      }
    }
  }
}
