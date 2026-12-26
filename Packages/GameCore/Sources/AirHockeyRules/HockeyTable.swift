import GameCore

public typealias Vector = SIMD2<Double>

/// One phone's half of the table, with this phone's paddle and, at times, the puck.
///
/// Lengths are in table widths. `y` is 0 at the shared edge and grows towards the player.
public struct HockeyTable: Equatable, Sendable {
  /// Both halves together fill the screen of every supported iPhone.
  public static let depth = 0.84
  public static let puckRadius = 0.055
  public static let paddleRadius = 0.085
  public static let goalWidth = 0.4
  public static let maximumPuckSpeed = 2.5
  public static let maximumPaddleSpeed = 5.0
  /// So short that nothing moves further than a small part of its size in one step.
  static let step = 1.0 / 240
  private static let contact = puckRadius + paddleRadius
  /// Where the puck starts: against the middle of the centre line, on the serving player's side.
  public static let centre = Vector(0.5, puckRadius)

  public struct Puck: Equatable, Sendable {
    public var position: Vector
    public var velocity = Vector.zero

    public init(position: Vector, velocity: Vector = .zero) {
      (self.position, self.velocity) = (position, velocity)
    }
  }

  public enum Event: Equatable, Sendable {
    /// The puck left over the shared edge.
    case crossed(x: Double, velocity: Vector)
    /// The puck went into this player's goal.
    case goal
  }

  /// Nil while the other phone has it, or while it is on its way.
  public var puck: Puck?
  public private(set) var paddle = Vector(0.5, depth * 0.8)
  public private(set) var hits = 0
  private var unusedTime = 0.0

  public init() {}

  /// Puts a puck from the other phone on the table.
  public mutating func receive(_ handoff: Handoff) {
    let x = min(max(handoff.x, Self.puckRadius), 1 - Self.puckRadius)
    puck = Puck(
      position: Vector(x, 0), velocity: Self.limit(Vector(handoff.vx, max(0, handoff.vy))))
  }

  /// Moves the paddle towards the target and the puck along its way. Stops at the first event,
  /// after which the puck is gone.
  public mutating func advance(by seconds: Double, paddleTo target: Vector) -> Event? {
    // Anything longer is a pause, not play.
    unusedTime += min(max(0, seconds), 0.25)
    while unusedTime >= Self.step {
      unusedTime -= Self.step
      if let event = takeStep(towards: target) { return event }
    }
    return nil
  }

  private mutating func takeStep(towards target: Vector) -> Event? {
    let start = paddle
    let way = Self.insidePaddleArea(target) - start
    let longest = Self.maximumPaddleSpeed * Self.step
    paddle += Self.length(way) > longest ? way * (longest / Self.length(way)) : way
    guard var puck else { return nil }

    puck.position += puck.velocity * Self.step
    puck.velocity *= 1 - 0.25 * Self.step
    Self.bounce(&puck)
    hit(&puck, paddleVelocity: (paddle - start) / Self.step)
    Self.bounce(&puck)
    // A puck squeezed against a wall stops the paddle.
    let offset = puck.position - paddle
    let distance = Self.length(offset)
    if distance < Self.contact {
      let direction = distance > 0 ? offset / distance : Vector(0, -1)
      paddle = Self.insidePaddleArea(puck.position - direction * Self.contact)
    }

    self.puck = puck
    if puck.position.y < 0 {
      self.puck = nil
      return .crossed(x: puck.position.x, velocity: puck.velocity)
    }
    if puck.position.y >= Self.depth - Self.puckRadius, Self.isInGoal(puck) {
      self.puck = nil
      return .goal
    }
    return nil
  }

  private mutating func hit(_ puck: inout Puck, paddleVelocity: Vector) {
    let offset = puck.position - paddle
    let distance = Self.length(offset)
    guard distance < Self.contact else { return }
    let direction = distance > 0 ? offset / distance : Vector(0, -1)
    puck.position = paddle + direction * Self.contact
    let approach = ((puck.velocity - paddleVelocity) * direction).sum()
    guard approach < 0 else { return }
    puck.velocity = Self.limit(puck.velocity - direction * (1.8 * approach))
    hits += 1
  }

  /// Keeps the puck on the table, except at the goal and on its way over the shared edge.
  private static func bounce(_ puck: inout Puck) {
    let (low, high) = (puckRadius, 1 - puckRadius)
    if puck.position.x < low || puck.position.x > high {
      let isLeft = puck.position.x < low
      puck.position.x = isLeft ? low : high
      puck.velocity.x = abs(puck.velocity.x) * (isLeft ? 0.9 : -0.9)
    }
    let bottom = depth - puckRadius
    if puck.position.y > bottom {
      puck.position.y = bottom
      if !isInGoal(puck) { puck.velocity.y = abs(puck.velocity.y) * -0.9 }
    }
    if puck.position.y < 0, puck.velocity.y >= 0 { puck.position.y = 0 }
  }

  private static func isInGoal(_ puck: Puck) -> Bool {
    abs(puck.position.x - 0.5) < goalWidth / 2
  }

  private static func insidePaddleArea(_ point: Vector) -> Vector {
    point.clamped(
      lowerBound: Vector(paddleRadius, paddleRadius),
      upperBound: Vector(1 - paddleRadius, depth - paddleRadius))
  }

  /// The nearest place on one half of the table.
  public static func onTable(_ position: Vector) -> Vector {
    position.clamped(lowerBound: .zero, upperBound: Vector(1, depth))
  }

  private static func limit(_ velocity: Vector) -> Vector {
    let speed = length(velocity)
    return speed > maximumPuckSpeed ? velocity * (maximumPuckSpeed / speed) : velocity
  }

  static func length(_ vector: Vector) -> Double { (vector * vector).sum().squareRoot() }
}
