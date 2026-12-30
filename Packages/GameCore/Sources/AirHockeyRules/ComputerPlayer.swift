import GameCore

/// Moves the paddle of the computer, with the speed and the mistakes of a person.
public struct ComputerHockeyPlayer: Sendable {
  /// In widths per second.
  let speed: Double
  /// How long it takes to notice that the puck has arrived.
  let reaction: Double
  /// How far beside the middle of the puck it aims, at most.
  let error: Double
  private var generator: SplitMix64
  private var sinceArrival = 0.0
  private var aim = 0.0
  private var hits = 0
  private var rest = 0.0
  /// It is behind the puck and on its way to it.
  private var isStriking = false

  public init(difficulty: Difficulty, seed: UInt64) {
    (speed, reaction, error) =
      switch difficulty {
      case .easy: (0.55, 0.4, 0.09)
      case .medium: (1.0, 0.22, 0.06)
      case .hard: (1.8, 0.1, 0.03)
      }
    generator = SplitMix64(seed: seed)
  }

  /// Where to move the paddle in the next `seconds`. `farPuck` is where the puck is while the
  /// other player has it, as seen from here, with negative `y`.
  public mutating func target(
    on table: HockeyTable, farPuck: Vector?, after seconds: Double
  ) -> Vector {
    let home = Vector(0.5, HockeyTable.depth * 0.8)
    guard let puck = table.puck else {
      (sinceArrival, hits, rest, isStriking) = (0, table.hits, 0, false)
      aim = generator.error(error)
      // Between the puck and the goal.
      let x = farPuck.map { 0.5 + ($0.x - 0.5) * 0.4 } ?? home.x
      return step(from: table.paddle, to: Vector(x, home.y), seconds)
    }
    sinceArrival += seconds
    guard sinceArrival >= reaction else { return table.paddle }
    // After a hit it draws back, or the paddle would hold the puck against a wall.
    if table.hits != hits { (hits, rest, isStriking) = (table.hits, 0.25, false) }
    rest -= seconds
    if rest > 0 { return step(from: table.paddle, to: home, seconds) }
    return step(from: table.paddle, to: place(for: puck, paddle: table.paddle, home), seconds)
  }

  private mutating func place(for puck: HockeyTable.Puck, paddle: Vector, _ home: Vector) -> Vector
  {
    if puck.velocity.y > 0.7, puck.position.y < paddle.y - 0.1 {
      // Too fast to hit, so be where it will pass.
      let time = (paddle.y - puck.position.y) / puck.velocity.y
      return Vector(Self.folded(puck.position.x + puck.velocity.x * time) + aim, paddle.y)
    }
    // Nothing fits behind a puck at the bottom, so that one is hit from the side of the goal.
    let lowest = HockeyTable.depth - HockeyTable.paddleRadius - 0.01
    if isStriking {
      isStriking = paddle.y > min(puck.position.y + 0.02, lowest - 0.05)
    } else {
      isStriking = paddle.y > min(puck.position.y + 0.1, lowest)
    }
    if isStriking { return puck.position + Vector(aim, 0) }
    // Go around it first, or it ends up in the own goal.
    return Vector(puck.position.x + (puck.position.x < 0.5 ? 0.2 : -0.2), HockeyTable.depth)
  }

  /// Where a puck really is that would be at `x` without the walls.
  private static func folded(_ x: Double) -> Double {
    let (low, high) = (HockeyTable.puckRadius, 1 - HockeyTable.puckRadius)
    return x < low ? min(2 * low - x, high) : x > high ? max(2 * high - x, low) : x
  }

  private func step(from paddle: Vector, to target: Vector, _ seconds: Double) -> Vector {
    let way = target - paddle
    return paddle + way * min(1, speed * seconds / max(HockeyTable.length(way), 0.001))
  }
}
