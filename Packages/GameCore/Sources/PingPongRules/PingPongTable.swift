import GameCore

public typealias Vector = SIMD2<Double>

/// A ball on its way from one player to the other. It bounces once, on the receiver's half.
///
/// Lengths are in screen widths. `y` is 0 at the net and grows towards the player, so the other
/// player's half has negative `y`.
public struct Flight: Codable, Equatable, Sendable {
  public let start: Vector
  public let landing: Vector
  public let speed: Double

  public init(start: Vector, landing: Vector, speed: Double) {
    (self.start, self.landing, self.speed) = (start, landing, speed)
  }

  /// The same flight as the other player sees it.
  public var turned: Flight {
    Flight(start: Self.turned(start), landing: Self.turned(landing), speed: speed)
  }

  public static func turned(_ position: Vector) -> Vector { Vector(1 - position.x, -position.y) }

  /// How long it takes to the bounce.
  public var timeToLanding: Double { distance / speed }
  private var distance: Double {
    let way = landing - start
    return (way * way).sum().squareRoot()
  }

  /// Straight on, also after the bounce.
  public func position(at time: Double) -> Vector {
    start + (landing - start) * (time / timeToLanding)
  }

  /// From 0 on the table to about 1 at the top. Only for drawing.
  public func height(at time: Double) -> Double {
    let part = time / timeToLanding
    if part < 1 { return 4 * part * (1 - part) * 0.9 + 0.1 * (1 - part) }
    let after = min((part - 1) * 1.6, 1)
    return 4 * after * (1 - after) * 0.5
  }

  /// Whether a bat on the sender's half could have hit it like this.
  public var isPossible: Bool {
    let table = PingPongTable.self
    return start.x >= -0.5 && start.x <= 1.5
      && start.y <= table.contact - table.nearestToNet + 0.01 && start.y >= -2 * table.depth
      && landing.x >= table.margin && landing.x <= 1 - table.margin && landing.y > 0
      && landing.y <= table.tableDepth && speed >= table.slowest / 2 && speed <= table.fastest
  }
}

/// One player's side: the bat, and the ball while it is this player's to hit.
public struct PingPongTable: Equatable, Sendable {
  /// From the net to the bottom of the screen.
  public static let depth = 0.84
  /// From the net to the end of the table.
  public static let tableDepth = 0.72
  /// Beside the table.
  public static let margin = 0.04
  public static let ballRadius = 0.022
  public static let batRadius = 0.09
  /// The bat stays behind this line.
  public static let nearestToNet = 0.36
  public static let servingPlace = Vector(0.5, 0.52)
  public static let slowest = 1.05
  public static let fastest = 2.6
  static let maximumBatSpeed = 6.0
  static let step = 1.0 / 240
  static let contact = batRadius + ballRadius

  public enum Ball: Equatable, Sendable {
    /// Waits for the serve. It can be hit once the bat has been away from it.
    case resting(isReady: Bool)
    case incoming(Flight, time: Double)
  }

  public enum Event: Equatable, Sendable {
    /// As this player sees it.
    case hit(Flight)
    case missed
  }

  /// Nil while the other player has it.
  public var ball: Ball?
  public var bat: Vector { follower.position }
  private var follower = FingerFollower(
    position: Vector(0.5, 0.74), step: step, maximumSpeed: maximumBatSpeed)
  /// How often the ball has been hit in this rally, by both players.
  public private(set) var hits = 0
  private var unusedTime = 0.0

  public init() {}

  public mutating func serve() { (ball, hits) = (.resting(isReady: false), 0) }

  /// The other player hit the ball. The flight is as this player sees it.
  public mutating func receive(_ flight: Flight, hits: Int) {
    (ball, self.hits) = (.incoming(flight, time: 0), hits)
  }

  /// Where the ball is, if this player has it.
  public var ballPosition: Vector? {
    switch ball {
    case .resting: Self.servingPlace
    case .incoming(let flight, let time): flight.position(at: time)
    case nil: nil
    }
  }

  /// Moves the bat towards the target and the ball along its way. Stops at the first event,
  /// after which this player no longer has the ball.
  public mutating func advance(by seconds: Double, batTo target: Vector) -> Event? {
    // Anything longer is a pause, not play.
    unusedTime += min(max(0, seconds), 0.25)
    while unusedTime >= Self.step {
      let (oldBat, stepsLeft) = (bat, Int(unusedTime / Self.step))
      unusedTime -= Self.step
      follower.move(towards: Self.insideBatArea(target), stepsLeft: stepsLeft)
      if let event = takeStep(from: oldBat) { return event }
    }
    return nil
  }

  private mutating func takeStep(from oldBat: Vector) -> Event? {
    switch ball {
    case nil: return nil
    case .resting(let isReady):
      let distance = Self.length(Self.servingPlace - bat)
      guard isReady else {
        if distance > Self.contact + 0.02 { ball = .resting(isReady: true) }
        return nil
      }
      let passed = Self.closest(Self.servingPlace - oldBat, Self.servingPlace - bat)
      return passed <= Self.contact ? hit(at: Self.servingPlace) : nil
    case .incoming(let flight, let time):
      let next = time + Self.step
      let (old, new) = (flight.position(at: time), flight.position(at: next))
      ball = .incoming(flight, time: next)
      // It has to bounce first.
      if time >= flight.timeToLanding, Self.closest(old - oldBat, new - bat) <= Self.contact {
        return hit(at: new)
      }
      let isGone = new.y > Self.depth + Self.ballRadius || new.x < -0.1 || new.x > 1.1
      guard isGone else { return nil }
      ball = nil
      return .missed
    }
  }

  /// Sends the ball to the other half. Where it lands depends on where it met the bat and how
  /// the bat moved.
  private mutating func hit(at position: Vector) -> Event {
    let velocity = follower.velocity
    let side = min(max((position.x - bat.x) / Self.contact, -1), 1)
    let push = min(max(-velocity.y / 2.5, 0), 1)
    let swing = min(max(velocity.x / 4, -1), 1)
    let edge = Self.margin + 0.04
    let landing = Vector(
      min(max(position.x + side * 0.4 + swing * 0.3, edge), 1 - edge), -(0.28 + 0.34 * push))
    // Each hit adds a little, up to a limit.
    let speed = min(Self.slowest + 0.06 * Double(min(hits, 100)) + 0.3 * push, Self.fastest)
    hits += 1
    ball = nil
    return .hit(Flight(start: position, landing: landing, speed: speed))
  }

  private static func insideBatArea(_ point: Vector) -> Vector {
    point.clamped(
      lowerBound: Vector(batRadius / 2, nearestToNet),
      upperBound: Vector(1 - batRadius / 2, depth - batRadius / 2))
  }

  public static func distance(_ first: Vector, _ second: Vector) -> Double {
    length(first - second)
  }

  static func length(_ vector: Vector) -> Double { (vector * vector).sum().squareRoot() }

  /// How close the line between two points comes to zero.
  static func closest(_ start: Vector, _ end: Vector) -> Double {
    let way = end - start
    let square = (way * way).sum()
    let part = square == 0 ? 0 : min(max(-(start * way).sum() / square, 0), 1)
    return length(start + way * part)
  }
}

/// Counts points as in table tennis: to 11, and two ahead.
public struct PingPongScore: Codable, Equatable, Sendable {
  public static let target = 11

  public let firstServer: Player
  public private(set) var points = [Player.host: 0, .guest: 0]

  public init(firstServer: Player) { self.firstServer = firstServer }

  public func of(_ player: Player) -> Int { points[player] ?? 0 }

  public mutating func add(to player: Player) {
    if winner == nil { points[player, default: 0] += 1 }
  }

  public var winner: Player? {
    Player.allCases.first { of($0) >= Self.target && of($0) - of($0.other) >= 2 }
  }

  /// Two serves each in turn, and one each from 10-10.
  public var server: Player {
    let played = of(.host) + of(.guest)
    let turns = min(of(.host), of(.guest)) >= Self.target - 1 ? played : played / 2
    return turns.isMultiple(of: 2) ? firstServer : firstServer.other
  }

  /// Whether a match can get here.
  public var isPossible: Bool {
    let (most, least) = (max(of(.host), of(.guest)), min(of(.host), of(.guest)))
    return least >= 0 && most <= 400_000 && points.count == 2
      && (most <= Self.target || most - least <= 2)
  }
}

extension PingPongTable {
  /// Where a good player moves the bat now. For tests and the scripted player.
  public var goodTarget: Vector {
    switch ball {
    case .resting(let isReady): isReady ? Self.servingPlace : Vector(0.5, 0.79)
    case .incoming(let flight, let time):
      // Behind the ball while it comes, and then into it.
      time < flight.timeToLanding
        ? Vector(flight.position(at: flight.timeToLanding * 1.3).x, 0.75)
        : flight.position(at: time)
    case nil: Vector(0.5, 0.75)
    }
  }
}
