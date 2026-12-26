import Foundation
import GameCore
import Observation
import PingPongRules

/// Ping pong on both phones. The phone that the ball flies towards decides what happens to it,
/// and the host keeps the score.
@MainActor @Observable
public final class PingPongMatch: AnyMatch {
  /// What the host saves, and sends at the start of every point.
  private struct Round: Codable {
    var number = 0
    var score: PingPongScore
  }

  private struct Hit: Codable {
    let id: Int
    /// As the sender sees it.
    let flight: Flight
    let hits: Int
  }

  /// Where things are on the sender's half. Only for showing, and never for deciding.
  private struct Motion: Codable {
    let round: Int
    let bat: Vector
    /// How long the ball has been on its way to the sender.
    let ballTime: Double?
  }

  private enum Message: Codable {
    case round(Round)
    case hit(Hit)
    /// The sender did not reach the ball.
    case missed(round: Int)
    case motion(Motion)
  }

  /// The ball while the other phone has it, as this player sees it.
  private enum FarBall {
    case resting
    /// `heard` is the time on the other phone, which starts later than here. It is known once
    /// that phone tells.
    case flying(Flight, shown: Double, heard: Double?)

    /// The shown ball never flies backwards. It waits for the other phone's, or catches up.
    mutating func move(for seconds: Double) {
      guard case .flying(let flight, var shown, var heard) = self else { return }
      let seconds = min(max(0, seconds), 0.1)
      // Not further than a miss, which the other phone is about to report.
      let end = flight.timeToLanding * 3
      if let known = heard {
        let real = min(known + seconds, end)
        heard = real
        shown = shown > real ? max(real, shown + seconds * 0.4) : min(real, shown + seconds * 2)
      } else {
        shown += seconds
      }
      self = .flying(flight, shown: min(shown, end), heard: heard)
    }
  }

  public let id: UUID
  public let game = Game.pingPong
  public let firstPlayer: Player
  public let me: Player
  public private(set) var score: PingPongScore
  public private(set) var outcome: Outcome?
  /// This player has the ball and has not served yet.
  public private(set) var isServing = false
  /// The other player has the ball and has not served yet.
  public private(set) var isOpponentServing = false
  /// Goes up when this player hits the ball.
  public private(set) var hitsSent = 0

  /// Changes with every frame, so views must not observe it.
  @ObservationIgnored public internal(set) var table = PingPongTable()
  @ObservationIgnored private(set) var hitsReceived = 0
  /// A miss was reported, and the next point has not started.
  @ObservationIgnored private(set) var isPointOver = false
  @ObservationIgnored private var round: Round
  @ObservationIgnored private var ledger = HandoffLedger()
  @ObservationIgnored private var farBall: FarBall?
  @ObservationIgnored private var farBat = PingPongTable().bat
  @ObservationIgnored private var sinceMotion = 0.0
  @ObservationIgnored private let channel: MatchChannel

  /// A new match, on either phone.
  init(id: UUID, firstPlayer: Player, me: Player, channel: MatchChannel) {
    (self.id, self.firstPlayer, self.me, self.channel) = (id, firstPlayer, me, channel)
    score = PingPongScore(firstServer: firstPlayer)
    round = Round(score: PingPongScore(firstServer: firstPlayer))
  }

  /// A saved match on the host.
  init(saved: SavedMatch, state: Data, channel: MatchChannel) throws {
    (id, firstPlayer, me, self.channel) = (saved.id, saved.firstPlayer, .host, channel)
    let round = try Self.checked(
      JSONDecoder().decode(Round.self, from: state), firstPlayer: saved.firstPlayer)
    (self.round, score, outcome) = (round, round.score, round.score.winner.map { .win($0) })
  }

  var roundNumber: Int { round.number }
  public var hostState: Data? { me == .host ? try? JSONEncoder().encode(round) : nil }

  public func connected() {
    if me == .host { startPoint() }
  }

  public func disconnected() {
    // A hit on its way may be lost, so the point is played again.
    (table.ball, farBall, isServing, isOpponentServing) = (nil, nil, false, false)
    if me == .host { channel.save() }
  }

  /// Time passes in `advance` instead, once per frame.
  public func tick(_ elapsed: Duration) {}

  // MARK: What to draw

  /// Where the ball is on the whole table, on which the other half has negative `y`, and how
  /// high it flies.
  public var visibleBall: (position: Vector, height: Double)? {
    switch (table.ball, farBall) {
    case (.resting, _): (PingPongTable.servingPlace, 0)
    case (.incoming(let flight, let time), _), (nil, .flying(let flight, let time, _)):
      (flight.position(at: time), flight.height(at: time))
    case (nil, .resting): (Flight.turned(PingPongTable.servingPlace), 0)
    case (nil, nil): nil
    }
  }

  /// The other player's bat on the whole table.
  public var opponentBat: Vector { Flight.turned(farBat) }

  // MARK: Playing

  /// Moves everything on this phone. Call once per frame.
  public func advance(by seconds: Double, batTo target: Vector) {
    guard outcome == nil else { return }
    farBall?.move(for: seconds)
    defer { sendMotion(after: seconds) }
    switch table.advance(by: seconds, batTo: target) {
    case .hit(let flight):
      hitsSent += 1
      isServing = false
      // Shown at once, until the other phone tells more.
      farBall = .flying(flight, shown: 0, heard: nil)
      send(.hit(Hit(id: ledger.nextID(), flight: flight, hits: table.hits)))
    case .missed where me == .host: score(for: .guest)
    case .missed:
      isPointOver = true
      send(.missed(round: round.number))
    case nil: break
    }
  }

  public func receive(_ kind: Envelope.Kind, _ payload: Data) throws {
    guard kind == .event else { throw PeerError.malformedMessage }
    switch (try JSONDecoder().decode(Message.self, from: payload), me) {
    case (.hit(let hit), _):
      let flight = hit.flight.turned
      guard flight.isPossible, (1...1_000_000).contains(hit.hits) else {
        throw PeerError.malformedMessage
      }
      guard outcome == nil, table.ball == nil, try ledger.accept(id: hit.id) else { return }
      hitsReceived += 1
      (farBall, isOpponentServing) = (nil, false)
      table.receive(flight, hits: hit.hits)
    case (.motion(let motion), _):
      guard motion.bat.x.isFinite, motion.bat.y.isFinite, motion.ballTime?.isFinite != false
      else { throw PeerError.malformedMessage }
      guard motion.round == round.number, outcome == nil else { return }
      farBat = motion.bat.clamped(
        lowerBound: .zero, upperBound: Vector(1, PingPongTable.depth))
      // Without a time, the message was sent before the ball got there.
      guard case .flying(let flight, let shown, _) = farBall, let time = motion.ballTime else {
        return
      }
      farBall = .flying(
        flight, shown: shown, heard: min(max(0, time), flight.timeToLanding * 3))
    case (.missed(let number), .host):
      // Only the phone that has the ball can miss it, and only once a point.
      guard number == round.number, table.ball == nil, outcome == nil else { return }
      score(for: .host)
    case (.round(let next), .guest):
      round = try Self.checked(next, firstPlayer: firstPlayer)
      begin()
    default: throw PeerError.malformedMessage
    }
  }

  /// Refuses numbers that no match reaches, which could overflow later.
  private static func checked(_ round: Round, firstPlayer: Player) throws -> Round {
    guard (0...1_000_000).contains(round.number), round.score.isPossible,
      round.score.firstServer == firstPlayer
    else { throw PeerError.malformedMessage }
    return round
  }

  private func score(for player: Player) {
    round.score.add(to: player)
    startPoint()
  }

  private func startPoint() {
    round.number += 1
    begin()
    channel.save()
    send(.round(round))
  }

  private func begin() {
    ledger.begin(round: round.number)
    isPointOver = false
    (score, outcome) = (round.score, round.score.winner.map { .win($0) })
    (table.ball, farBall) = (nil, nil)
    isServing = outcome == nil && round.score.server == me
    isOpponentServing = outcome == nil && !isServing
    if isServing { table.serve() } else if outcome == nil { farBall = .resting }
    if outcome != nil { channel.outcomeChanged() }
  }

  /// About 60 times a second.
  private func sendMotion(after seconds: Double) {
    sinceMotion += seconds
    guard sinceMotion >= 1.0 / 65, outcome == nil else { return }
    sinceMotion = 0
    var ballTime: Double?
    if case .incoming(_, let time) = table.ball { ballTime = time }
    send(.motion(Motion(round: round.number, bat: table.bat, ballTime: ballTime)))
  }

  private func send(_ message: Message) {
    guard let data = try? JSONEncoder().encode(message) else { return }
    channel.send(.event, data)
  }
}

extension GameDefinition {
  public static let pingPong = GameDefinition(
    game: .pingPong,
    start: { id, first, _, channel in
      PingPongMatch(id: id, firstPlayer: first, me: .host, channel: channel)
    },
    restore: { saved, state, channel in
      try PingPongMatch(saved: saved, state: state, channel: channel)
    },
    join: { id, first, channel in
      PingPongMatch(id: id, firstPlayer: first, me: .guest, channel: channel)
    })
}
