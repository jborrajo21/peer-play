import GameCore

public typealias Vector = SIMD2<Double>

/// One phone's half of the maze, with the marble at times.
///
/// Lengths are in widths of the play area. `y` is 0 at the shared edge and grows downwards.
public struct MarbleBoard: Sendable {
  public static let cellSize = 1.0 / Double(MazeHalf.columns)
  public static let depth = cellSize * Double(MazeHalf.rows)
  public static let marbleRadius = 0.045
  public static let wallThickness = 0.02
  public static let maximumSpeed = 1.6
  /// So short that the marble moves only a small part of a wall's thickness.
  static let step = 1.0 / 240

  public struct Marble: Equatable, Sendable {
    public var position: Vector
    public var velocity = Vector.zero

    public init(position: Vector, velocity: Vector = .zero) {
      (self.position, self.velocity) = (position, velocity)
    }
  }

  public struct Wall: Equatable, Sendable {
    public let low: Vector
    public let high: Vector
  }

  public enum Event: Equatable, Sendable {
    case crossed(x: Double, velocity: Vector)
    case foundKey
    case foundExit
  }

  public let half: MazeHalf
  public let openings: Set<Int>
  /// Nil on the phone without the exit.
  public let exit: MazeHalf.Cell?
  public private(set) var walls: [Wall]
  public private(set) var isGateOpen = false
  public var hasKey = true
  /// Nil while the other phone has it, or while it is on its way.
  public var marble: Marble?
  private var unusedTime = 0.0

  public init(level: MazeLevel, player: Player) {
    half = level.half(of: player)
    openings = level.openings(for: player)
    exit = player == level.firstPlayer ? nil : level.exit
    walls = Self.walls(half, openings: openings, isGateOpen: false)
  }

  public mutating func setGate(open: Bool) {
    isGateOpen = open
    walls = Self.walls(half, openings: openings, isGateOpen: open)
  }

  public static func centre(of cell: MazeHalf.Cell) -> Vector {
    Vector(Double(cell.column) + 0.5, Double(cell.row) + 0.5) * cellSize
  }

  public static func wall(of passage: MazeHalf.Passage) -> Wall {
    let corner = Vector(Double(passage.other.column), Double(passage.other.row)) * cellSize
    let along = passage.isDown ? Vector(cellSize, 0) : Vector(0, cellSize)
    return Wall(low: corner - wallThickness / 2, high: corner + along + wallThickness / 2)
  }

  /// Puts a marble from the other phone on the board.
  public mutating func receive(_ handoff: Handoff) {
    let velocity = Self.limit(Vector(handoff.vx, max(0, handoff.vy)))
    marble = Marble(position: Vector(handoff.x, 0), velocity: velocity)
  }

  /// Rolls the marble. Stops at the first event.
  public mutating func advance(by seconds: Double, acceleration: Vector) -> Event? {
    // Anything longer is a pause, not play.
    unusedTime += min(max(0, seconds), 0.25)
    while unusedTime >= Self.step {
      unusedTime -= Self.step
      if let event = takeStep(acceleration) { return event }
    }
    return nil
  }

  private mutating func takeStep(_ acceleration: Vector) -> Event? {
    guard var marble else { return nil }
    marble.velocity += acceleration * Self.step
    marble.velocity = Self.limit(marble.velocity * (1 - 0.9 * Self.step))
    marble.position += marble.velocity * Self.step
    // Twice, because leaving one wall can push the marble into the next.
    for _ in 0..<2 { for wall in walls { Self.bounce(&marble, off: wall) } }
    self.marble = marble

    if marble.position.y < 0 {
      if marble.velocity.y < 0 {
        self.marble = nil
        return .crossed(x: marble.position.x, velocity: marble.velocity)
      }
      self.marble?.position.y = 0
    }
    if hasKey, isNear(half.key) {
      hasKey = false
      return .foundKey
    }
    if let exit, isNear(exit) {
      self.marble = nil
      return .foundExit
    }
    return nil
  }

  private func isNear(_ cell: MazeHalf.Cell) -> Bool {
    guard let marble else { return false }
    return Self.length(marble.position - Self.centre(of: cell)) < Self.cellSize * 0.35
  }

  private static func bounce(_ marble: inout Marble, off wall: Wall) {
    let nearest = marble.position.clamped(lowerBound: wall.low, upperBound: wall.high)
    let offset = marble.position - nearest
    let distance = length(offset)
    guard distance < marbleRadius, distance > 0 else { return }
    let direction = offset / distance
    marble.position = nearest + direction * marbleRadius
    let approach = (marble.velocity * direction).sum()
    if approach < 0 { marble.velocity -= direction * (1.3 * approach) }
  }

  private static func walls(
    _ half: MazeHalf, openings: Set<Int>, isGateOpen: Bool
  ) -> [Wall] {
    let inner = MazeHalf.allPassages
      .filter { !half.passages.contains($0) && !(isGateOpen && $0 == half.gate) }
      .map(wall)
    let edge = (0..<MazeHalf.columns).filter { !openings.contains($0) }.map { column in
      Wall(
        low: Vector(Double(column) * cellSize - wallThickness / 2, -1),
        high: Vector(Double(column + 1) * cellSize + wallThickness / 2, wallThickness / 2))
    }
    // Thick, because nothing is behind them.
    let outer = [
      Wall(low: Vector(-1, -1), high: Vector(wallThickness / 2, depth + 1)),
      Wall(low: Vector(1 - wallThickness / 2, -1), high: Vector(2, depth + 1)),
      Wall(low: Vector(-1, depth - wallThickness / 2), high: Vector(2, depth + 1)),
    ]
    return inner + edge + outer
  }

  private static func limit(_ velocity: Vector) -> Vector {
    let speed = length(velocity)
    return speed > maximumSpeed ? velocity * (maximumSpeed / speed) : velocity
  }

  static func length(_ vector: Vector) -> Double { (vector * vector).sum().squareRoot() }
}
