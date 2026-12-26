import AirHockeyRules
import Foundation
import GameCore
import Observation

/// Air hockey. The phone with the puck simulates it, and the host keeps the score.
///
/// The host starts a round after every goal and every connection. A round has one puck, which
/// begins on one phone and then moves between them in numbered handoffs.
@MainActor @Observable
public final class AirHockeyMatch: AnyMatch {
  public nonisolated static let goalsToWin = 7

  /// The host's record of the match, which it also sends to the guest.
  private struct Round: Codable {
    var number = 0
    /// Who starts with the puck.
    var server: Player
    var score = [Player.host: 0, .guest: 0]

    var outcome: Outcome? {
      score.first { $0.value >= AirHockeyMatch.goalsToWin }.map { .win($0.key) }
    }
  }

  private enum Message: Codable {
    case round(Round)
    case puck(Handoff)
    /// The puck went into the sender's own goal.
    case goal(round: Int)
    /// Where things are on the sender's half. Only for showing, and never for deciding.
    case motion(Motion)
  }

  private struct Motion: Codable {
    let round: Int
    let paddle: Vector
    let puck: Vector?
    let velocity: Vector

    var isPossible: Bool {
      [paddle, puck ?? .zero, velocity].allSatisfy { $0.x.isFinite && $0.y.isFinite }
    }
  }

  /// The other half of the table, as last heard from the other phone, in its own positions.
  private struct FarSide {
    var paddle = Vector(0.5, HockeyTable.depth * 0.8)
    var puck: HockeyTable.Puck?
  }

  public let id: UUID
  public let game = Game.airHockey
  public let firstPlayer: Player
  public let me: Player
  public private(set) var score = [Player.host: 0, .guest: 0]
  public private(set) var outcome: Outcome?
  /// How often the puck has passed between the phones, in either direction.
  public private(set) var crossings = 0
  public private(set) var hits = 0

  /// Changes with every frame, so views must not observe it.
  @ObservationIgnored public internal(set) var table = HockeyTable()
  @ObservationIgnored private(set) var handoffsSent = 0
  /// A goal was reported, and the next round has not started.
  @ObservationIgnored private(set) var isRoundOver = false
  @ObservationIgnored private var round: Round
  @ObservationIgnored private var ledger = HandoffLedger()
  @ObservationIgnored private var farSide = FarSide()
  @ObservationIgnored private var sinceMotion = 0.0
  @ObservationIgnored private let channel: MatchChannel

  /// A new match, on either phone.
  init(id: UUID, firstPlayer: Player, me: Player, channel: MatchChannel) {
    (self.id, self.firstPlayer, self.me, self.channel) = (id, firstPlayer, me, channel)
    round = Round(server: firstPlayer)
  }

  /// A saved match on the host.
  init(saved: SavedMatch, state: Data, channel: MatchChannel) throws {
    (id, firstPlayer, me, self.channel) = (saved.id, saved.firstPlayer, .host, channel)
    round = try Self.checked(JSONDecoder().decode(Round.self, from: state))
    (score, outcome) = (round.score, round.outcome)
  }

  var roundNumber: Int { round.number }
  public var hostState: Data? { me == .host ? try? JSONEncoder().encode(round) : nil }

  public func connected() {
    if me == .host { startRound() }
  }

  public func disconnected() {
    // A handoff on its way may be lost, so nobody can know where the puck is.
    table.puck = nil
    farSide.puck = nil
    if me == .host { channel.save() }
  }

  /// Time passes in `advance` instead, once per frame.
  public func tick(_ elapsed: Duration) {}

  /// Where the puck is on the whole table, on which the other half has negative `y`.
  ///
  /// The phone with the puck knows. The other one shows what it last heard, moved on by the
  /// puck's speed.
  public var visiblePuck: Vector? {
    table.puck?.position ?? farSide.puck.map { Self.turned($0.position) }
  }

  /// The other player's paddle on the whole table.
  public var opponentPaddle: Vector { Self.turned(farSide.paddle) }

  /// The same place as the other player sees it.
  private static func turned(_ position: Vector) -> Vector { Vector(1 - position.x, -position.y) }

  /// Moves everything on this phone. Call once per frame.
  public func advance(by seconds: Double, paddleTo target: Vector) {
    guard outcome == nil else { return }
    farSide.puck?.move(for: seconds)
    defer { sendMotion(after: seconds) }
    let event = table.advance(by: seconds, paddleTo: target)
    if table.hits != hits { hits = table.hits }
    switch event {
    case .crossed(let x, let velocity):
      let handoff = Handoff(id: ledger.nextID(), x: x, vx: velocity.x, vy: velocity.y)
      crossings += 1
      handoffsSent += 1
      send(.puck(handoff))
      // Shown at once, until the other phone tells more.
      let arriving = handoff.mirrored
      farSide.puck = .init(
        position: Vector(arriving.x, 0), velocity: Vector(arriving.vx, arriving.vy))
    case .goal where me == .host: scoreGoal(for: .guest)
    case .goal:
      isRoundOver = true
      send(.goal(round: round.number))
    case nil: break
    }
  }

  public func receive(_ kind: Envelope.Kind, _ payload: Data) throws {
    guard kind == .event else { throw PeerError.malformedMessage }
    switch (try JSONDecoder().decode(Message.self, from: payload), me) {
    case (.puck(let handoff), _):
      guard outcome == nil, table.puck == nil, try ledger.accept(handoff) else { return }
      crossings += 1
      table.receive(handoff.mirrored)
      farSide.puck = nil
    case (.motion(let motion), _):
      guard motion.isPossible else { throw PeerError.malformedMessage }
      guard motion.round == round.number, outcome == nil else { return }
      farSide.paddle = HockeyTable.onTable(motion.paddle)
      // Without a puck, the message was sent before the puck got there.
      guard table.puck == nil, let puck = motion.puck else { return }
      farSide.puck = .init(position: HockeyTable.onTable(puck), velocity: motion.velocity)
    case (.goal(let number), .host):
      // Only the phone with the puck can report a goal, and only once a round.
      guard number == round.number, table.puck == nil, outcome == nil else { return }
      scoreGoal(for: .host)
    case (.round(let next), .guest):
      round = try Self.checked(next)
      begin()
    default: throw PeerError.malformedMessage
    }
  }

  /// Refuses numbers that no match reaches, which could overflow later.
  private static func checked(_ round: Round) throws -> Round {
    let goals = Player.allCases.compactMap { round.score[$0] }
    guard (0...1_000_000).contains(round.number), goals.count == 2,
      goals.allSatisfy((0...goalsToWin).contains), goals != [goalsToWin, goalsToWin]
    else { throw PeerError.malformedMessage }
    return round
  }

  private func scoreGoal(for player: Player) {
    round.score[player, default: 0] += 1
    round.server = player.other
    startRound()
  }

  private func startRound() {
    round.number += 1
    begin()
    channel.save()
    send(.round(round))
  }

  private func begin() {
    ledger.begin(round: round.number)
    isRoundOver = false
    (score, outcome) = (round.score, round.outcome)
    let hasPuck = outcome == nil && round.server == me
    let puck = HockeyTable.Puck(position: HockeyTable.centre)
    table.puck = hasPuck ? puck : nil
    farSide.puck = hasPuck || outcome != nil ? nil : puck
    if outcome != nil { channel.outcomeChanged() }
  }

  /// About 60 times a second.
  private func sendMotion(after seconds: Double) {
    sinceMotion += seconds
    guard sinceMotion >= 1.0 / 65, outcome == nil else { return }
    sinceMotion = 0
    send(
      .motion(
        Motion(
          round: round.number, paddle: table.paddle, puck: table.puck?.position,
          velocity: table.puck?.velocity ?? .zero)))
  }

  private func send(_ message: Message) {
    guard let data = try? JSONEncoder().encode(message) else { return }
    channel.send(.event, data)
  }
}

extension HockeyTable.Puck {
  /// Along its way for a moment, but not off the table.
  fileprivate mutating func move(for seconds: Double) {
    position = HockeyTable.onTable(position + velocity * min(max(0, seconds), 0.1))
  }
}

extension GameDefinition {
  public static let airHockey = GameDefinition(
    game: .airHockey,
    start: { id, first, _, channel in
      AirHockeyMatch(id: id, firstPlayer: first, me: .host, channel: channel)
    },
    restore: { saved, state, channel in
      try AirHockeyMatch(saved: saved, state: state, channel: channel)
    },
    join: { id, first, channel in
      AirHockeyMatch(id: id, firstPlayer: first, me: .guest, channel: channel)
    })
}
