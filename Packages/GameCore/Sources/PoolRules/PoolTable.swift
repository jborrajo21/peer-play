import Foundation
import GameCore

/// Two numbers: a place, a way or a speed.
public typealias Vector = SIMD2<Double>

/// The table and how balls move on it. One unit is the table's width.
///
/// The host works out every shot, and both phones show it by working it out again. Tiny
/// differences between them do not matter, because the host's positions follow each shot.
public enum PoolTable {
  public static let width = 1.0
  public static let length = 2.0
  public static let radius = 0.028
  /// The cue ball starts on or below this line. The rack is at the other end, at the top.
  public static let headLine = 1.5
  public static let footSpot = Vector(0.5, 0.5)
  public static let headSpot = Vector(0.5, 1.5)

  /// Balls at rest may lie in each other by this much, because of rounding.
  static let tolerance = 0.002

  static let maximumSpeed = 5.0
  static let minimumSpeed = 0.12
  /// Longer than any real shot takes.
  static let longestShot = 20.0
  private static let step = 1.0 / 800
  /// How fast the cloth changes the speed of a ball that turns too fast or too slowly.
  private static let grip = 0.8
  /// How much of the force of a cushion side spin can turn aside.
  private static let cushionGrip = 0.25
  /// Pairs of balls are followed when there is less than this between them.
  private static let reach = 0.1

  public struct Pocket: Sendable {
    public let centre: Vector
    public let radius: Double
    var isInCorner: Bool { centre.y != PoolTable.length / 2 }
  }

  public static let pockets: [Pocket] =
    [0, length].flatMap { y in [0, width].map { Pocket(centre: Vector($0, y), radius: 0.06) } }
    + [-0.02, width + 0.02].map { Pocket(centre: Vector($0, length / 2), radius: 0.045) }

  /// The positions of all balls. Number 0 is the cue ball, and pocketed ones are nil.
  ///
  /// They can come from the other phone or a saved file. Decoding refuses any that do not fit.
  public struct Balls: Codable, Equatable, Sendable {
    var positions: [Vector?]

    init(_ positions: [Vector?]) { self.positions = positions }

    public init(from decoder: any Decoder) throws {
      let container = try decoder.singleValueContainer()
      positions = try container.decode([Vector?].self)
      guard positions.count == 16, positions.allSatisfy({ $0.map(PoolTable.isOnTable) ?? true })
      else {
        throw DecodingError.dataCorruptedError(
          in: container, debugDescription: "Not sixteen balls on a table")
      }
    }

    public func encode(to encoder: any Encoder) throws {
      var container = encoder.singleValueContainer()
      try container.encode(positions)
    }

    public internal(set) subscript(number: Int) -> Vector? {
      get { positions[number] }
      set { positions[number] = newValue }
    }

    /// To show it where the player wants to put it.
    public mutating func moveCueBall(to place: Vector) { positions[0] = place }

    /// The numbers of the balls on the table.
    public var numbers: [Int] { positions.indices.filter { positions[$0] != nil } }

    /// Whether a ball here would touch no other one than `number`.
    public func isFree(_ place: Vector, for number: Int = 0) -> Bool {
      PoolTable.isOnTable(place)
        && positions.indices.allSatisfy { other in
          guard other != number, let position = positions[other] else { return true }
          return (position - place).size > 2 * PoolTable.radius - PoolTable.tolerance
        }
    }

    /// The free place that is nearest to a spot, straight up or down the table.
    func freePlace(near spot: Vector, for number: Int) -> Vector {
      for distance in stride(from: 0, to: PoolTable.length, by: PoolTable.radius / 4) {
        for place in [spot - Vector(0, distance), spot + Vector(0, distance)]
        where isFree(place, for: number) { return place }
      }
      return spot
    }
  }

  /// Whether a ball fits between the cushions here. A little less counts too, for rounding.
  static func isOnTable(_ place: Vector) -> Bool {
    let edge = radius - 0.000_1
    return (edge...(width - edge)).contains(place.x) && (edge...(length - edge)).contains(place.y)
  }

  public struct Shot: Codable, Equatable, Sendable {
    /// Where the cue ball goes, in radians. Zero is to the right, and a quarter turn down.
    public let angle: Double
    /// From 0 to 1.
    public let power: Double
    /// Where the cue hits the ball, seen from the player: right and up, at most 1 from the
    /// middle. Above the middle the ball rolls on after a hit, and below it comes back. To the
    /// right it leaves a cushion further to the right.
    public let spin: Vector

    public init(angle: Double, power: Double, spin: Vector = .zero) {
      (self.angle, self.power, self.spin) = (angle, power, spin)
    }

    public init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      angle = try container.decode(Double.self, forKey: .angle)
      power = try container.decode(Double.self, forKey: .power)
      // Older saved games have none.
      spin = try container.decodeIfPresent(Vector.self, forKey: .spin) ?? .zero
      guard isPossible else {
        throw DecodingError.dataCorruptedError(
          forKey: .angle, in: container, debugDescription: "Not a shot")
      }
    }

    var isPossible: Bool {
      abs(angle) <= 100 && (0...1).contains(power) && spin.size <= 1.000_1
    }

    var velocity: Vector {
      let speed =
        PoolTable.minimumSpeed
        + (PoolTable.maximumSpeed - PoolTable.minimumSpeed) * pow(power, 1.4)
      return Vector(cos(angle), sin(angle)) * speed
    }
  }

  /// What happened in a shot.
  public struct Run: Sendable {
    public fileprivate(set) var balls: Balls
    /// In the order in which they went in, with 0 for the cue ball.
    public fileprivate(set) var pocketed: [Int] = []
    /// The first ball that the cue ball touched.
    public fileprivate(set) var firstHit: Int?
    /// Whether any ball reached a cushion after that.
    public fileprivate(set) var hasTouchedCushion = false
    public fileprivate(set) var seconds = 0.0
  }

  /// Moves the balls until all lie still. `show` is called with the positions 60 times a second.
  public static func run(
    _ shot: Shot, on balls: Balls, show: ((Balls) -> Void)? = nil
  ) -> Run {
    var run = Run(balls: balls)
    guard balls[0] != nil else { return run }
    var velocities = [Vector](repeating: .zero, count: 16)
    velocities[0] = shot.velocity
    // What the cue ball turns faster or slower than it rolls. It pushes the ball on or back.
    var turning = shot.velocity * (1.5 * shot.spin.y)
    // Around the vertical axis. It only matters at the cushions.
    var side = shot.velocity.size * 0.8 * shot.spin.x
    var positions = balls.positions.map { $0 ?? .zero }
    var present = balls.numbers
    var steps = 0
    var nextFrame = 0.0
    // How far the fastest ball can come before balls that were apart can touch: until then, only
    // these pairs have to be looked at.
    var near: [(Int, Int)] = []
    var free = 0.0

    func save() {
      var left = [Vector?](repeating: nil, count: 16)
      for ball in present { left[ball] = positions[ball] }
      run.balls = Balls(left)
    }

    while run.seconds < longestShot {
      let moving = present.filter { velocities[$0] != .zero || ($0 == 0 && turning != .zero) }
      if moving.isEmpty { break }
      if let show, run.seconds >= nextFrame {
        save()
        show(run.balls)
        nextFrame += 1.0 / 60
      }
      if turning != .zero {
        // The cloth turns the difference into speed, as with a real ball.
        let change = min(turning.size / 3.5, grip * step)
        let push = turning / turning.size * change
        velocities[0] += push
        turning = turning.size / 3.5 > change ? turning - push * 3.5 : .zero
      }
      var fastest = 0.0
      for ball in moving {
        positions[ball] += velocities[ball] * step
        fastest = max(fastest, velocities[ball].size)
        velocities[ball] = slowed(velocities[ball])
      }
      free -= 2 * fastest * step
      if free <= 0 {
        near = []
        for (index, first) in present.enumerated() {
          for second in present[(index + 1)...]
          where (positions[second] - positions[first]).size < 2 * radius + reach {
            near.append((first, second))
          }
        }
        free = reach
      }
      for (first, second) in near
      where velocities[first] != .zero || velocities[second] != .zero {
        let distance = (positions[second] - positions[first]).size
        guard collide(first, second, &positions, &velocities) else { continue }
        // Pushing them apart moves them too.
        free -= 2 * radius - distance + 2 * fastest * step
        if first == 0, run.firstHit == nil { run.firstHit = second }
      }
      // Also those at rest, as others may have pushed them.
      for ball in present {
        // A ball that stops in the opening of a pocket falls in.
        let isInOpening =
          velocities[ball] == .zero && !(radius...(width - radius)).contains(positions[ball].x)
        if isPocketed(positions[ball]) || isInOpening {
          run.pocketed.append(ball)
          velocities[ball] = .zero
          if ball == 0 { turning = .zero }
          present.removeAll { $0 == ball }
          near.removeAll { $0.0 == ball || $0.1 == ball }
          continue
        }
        let before = velocities[ball]
        guard bounce(&positions[ball], &velocities[ball]) else { continue }
        if run.firstHit != nil { run.hasTouchedCushion = true }
        let change = velocities[ball] - before
        if ball == 0, side != 0, change != .zero {
          // To the right of the way into the cushion.
          let inwards = change / -change.size
          // As with any rub, no more than the force of the touch allows.
          let limit = cushionGrip * change.size
          let push = min(max(0.4 * side, -limit), limit)
          velocities[0] += Vector(-inwards.y, inwards.x) * push
          side -= push
        }
      }
      steps += 1
      run.seconds = Double(steps) * step
    }
    save()
    show?(run.balls)
    return run
  }

  /// Friction: a fixed part, which stops slow balls, and one that grows with the speed.
  private static func slowed(_ velocity: Vector) -> Vector {
    let speed = velocity.size
    let left = speed - (0.3 + 0.28 * speed) * step
    return left <= 0 ? .zero : velocity * (left / speed)
  }

  private static func collide(
    _ first: Int, _ second: Int, _ positions: inout [Vector], _ velocities: inout [Vector]
  ) -> Bool {
    let between = positions[second] - positions[first]
    let squared = (between * between).sum()
    guard squared < 4 * radius * radius, squared > 0 else { return false }
    let relative = velocities[second] - velocities[first]
    let approach = -(between * relative).sum()
    if approach > 0 {
      // Back to the moment when they touched, as the direction has to be exact.
      let speed = (relative * relative).sum()
      let root = (approach * approach + speed * (4 * radius * radius - squared)).squareRoot()
      let time = (root - approach) / speed
      if time <= step {
        positions[first] -= velocities[first] * time
        positions[second] -= velocities[second] * time
        push(first, second, positions, &velocities)
        positions[first] += velocities[first] * time
        positions[second] += velocities[second] * time
        return true
      }
      push(first, second, positions, &velocities)
    }
    // Neither may stay inside the other one.
    let distance = squared.squareRoot()
    let overlap = between / distance * (radius - distance / 2)
    positions[first] -= overlap
    positions[second] += overlap
    return approach > 0
  }

  /// Balls have the same weight, and lose a little speed.
  private static func push(
    _ first: Int, _ second: Int, _ positions: [Vector], _ velocities: inout [Vector]
  ) {
    let between = positions[second] - positions[first]
    let normal = between / between.size
    let push = normal * (((velocities[first] - velocities[second]) * normal).sum() * 0.98)
    velocities[first] -= push
    velocities[second] += push
  }

  /// Whether a ball here would fall in, or almost.
  static func isAtPocket(_ position: Vector) -> Bool {
    pockets.contains { (position - $0.centre).size < $0.radius + 0.01 }
  }

  private static func isPocketed(_ position: Vector) -> Bool {
    // All pockets are at the left and right edges.
    guard min(position.x, width - position.x) < 0.07 else { return false }
    return pockets.contains { (position - $0.centre).size < $0.radius }
  }

  private static func bounce(_ position: inout Vector, _ velocity: inout Vector) -> Bool {
    var hasBounced = false
    // The cushions are open at the pockets in the middle.
    if abs(position.y - length / 2) >= 0.045 || !(-0.1...(width + 0.1)).contains(position.x) {
      if position.x < radius {
        (position.x, velocity.x, hasBounced) = (radius, abs(velocity.x) * 0.78, true)
      } else if position.x > width - radius {
        (position.x, velocity.x, hasBounced) = (width - radius, -abs(velocity.x) * 0.78, true)
      }
    }
    if position.y < radius {
      (position.y, velocity.y, hasBounced) = (radius, abs(velocity.y) * 0.78, true)
    } else if position.y > length - radius {
      (position.y, velocity.y, hasBounced) = (length - radius, -abs(velocity.y) * 0.78, true)
    }
    return hasBounced
  }

  /// Where the cue ball would touch the first ball in its way, and the ball. For the aiming line.
  public static func firstContact(
    from start: Vector, angle: Double, on balls: Balls
  ) -> (place: Vector, ball: Int?) {
    let way = Vector(cos(angle), sin(angle))
    var nearest = (distance: Double.infinity, ball: Int?.none)
    for number in balls.numbers where number != 0 {
      guard let position = balls[number] else { continue }
      let between = position - start
      let along = (between * way).sum()
      let aside = (between * between).sum() - along * along
      guard along > 0, aside < 4 * radius * radius else { continue }
      let distance = along - (4 * radius * radius - aside).squareRoot()
      if distance < nearest.distance { nearest = (max(0, distance), number) }
    }
    // The cushions.
    for (position, speed, end) in [(start.x, way.x, width), (start.y, way.y, length)]
    where abs(speed) > 0.000_001 {
      let distance = ((speed > 0 ? end - radius : radius) - position) / speed
      if distance < nearest.distance { nearest = (max(0, distance), nil) }
    }
    return (start + way * nearest.distance, nearest.ball)
  }
}

extension Vector {
  var size: Double { (self * self).sum().squareRoot() }
}
