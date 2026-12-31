import GameCore

/// Draw lines between dots. Whoever draws the fourth side of a box gets it and goes again.
public enum DotsAndBoxesRules: GameRules {
  /// Boxes along each side. The number of boxes is odd, so there is always a winner.
  public static let size = 5
  public static let boxCount = size * size
  public static let lineCount = 2 * size * (size + 1)

  /// A line between two dots next to each other.
  public struct Line: Codable, Hashable, Sendable {
    /// Horizontal lines come first, row by row from the top, then vertical ones.
    public let index: Int

    public init(from decoder: any Decoder) throws {
      let container = try decoder.singleValueContainer()
      index = try container.decode(Int.self)
      guard (0..<lineCount).contains(index) else {
        throw DecodingError.dataCorruptedError(
          in: container, debugDescription: "Not a line between two dots")
      }
    }

    public func encode(to encoder: any Encoder) throws {
      var container = encoder.singleValueContainer()
      try container.encode(index)
    }

    fileprivate init(index: Int) { self.index = index }

    /// To the right of a dot.
    public static func horizontal(row: Int, column: Int) -> Line {
      Line(index: row * size + column)
    }

    /// Below a dot.
    public static func vertical(row: Int, column: Int) -> Line {
      Line(index: size * (size + 1) + row * (size + 1) + column)
    }

    public static let all = (0..<lineCount).map { Line(index: $0) }

    public var isHorizontal: Bool { index < size * (size + 1) }
    /// Of the dot at the left end or the top.
    public var row: Int { isHorizontal ? index / size : (index - size * (size + 1)) / (size + 1) }
    public var column: Int {
      isHorizontal ? index % size : (index - size * (size + 1)) % (size + 1)
    }

    /// The one or two boxes that it is a side of, counted row by row.
    public var boxes: [Int] { DotsAndBoxesRules.boxesOfLine[index] }
  }

  /// The four sides of each box.
  public static let sides: [[Line]] = (0..<boxCount).map { box in
    let (row, column) = (box / size, box % size)
    return [
      .horizontal(row: row, column: column), .horizontal(row: row + 1, column: column),
      .vertical(row: row, column: column), .vertical(row: row, column: column + 1),
    ]
  }

  fileprivate static let boxesOfLine: [[Int]] = Line.all.map { line in
    (0..<boxCount).filter { sides[$0].contains(line) }
  }

  /// Who has each box, counted row by row. Nil if nobody does.
  ///
  /// It can come from the other phone or a saved file. Decoding refuses any that does not fit.
  public struct Owners: Codable, Equatable, Sendable {
    var players = [Player?](repeating: nil, count: boxCount)

    init() {}

    public init(from decoder: any Decoder) throws {
      let container = try decoder.singleValueContainer()
      players = try container.decode([Player?].self)
      guard players.count == boxCount else {
        throw DecodingError.dataCorruptedError(
          in: container, debugDescription: "Not the owners of \(boxCount) boxes")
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

    public func score(of player: Player) -> Int { owners.count(of: player) }
  }

  public static func initial(seed: UInt64, firstPlayer: Player) -> State {
    State(turn: firstPlayer)
  }

  public static func apply(_ move: Move, by player: Player, to state: inout State) throws {
    guard outcome(of: state) == nil else { throw MoveError.gameOver }
    guard state.turn == player else { throw MoveError.notYourTurn }
    guard !state.lines.contains(move.line) else { throw MoveError.notAllowed }
    state.lines.append(move.line)
    let drawn = Set(state.lines)
    let finished = move.line.boxes.filter { sides[$0].allSatisfy(drawn.contains) }
    for box in finished { state.owners[box] = player }
    if finished.isEmpty { state.turn = player.other }
  }

  public static func view(of state: State, for player: Player) -> PlayerView {
    PlayerView(lines: state.lines, owners: state.owners, turn: state.turn)
  }

  /// All boxes are played, even once the winner is certain.
  public static func outcome(of state: State) -> Outcome? {
    guard state.lines.count == lineCount else { return nil }
    let host = state.owners.count(of: .host)
    return .win(host * 2 > boxCount ? .host : .guest)
  }

  /// The lines are in order, so they tell who has each box and whose turn it is.
  public static func isPossible(_ state: State) -> Bool {
    Player.allCases.contains { first in
      var played = State(turn: first)
      return state.lines.allSatisfy {
        (try? apply(Move(line: $0), by: played.turn, to: &played)) != nil
      } && played == state
    }
  }
}
