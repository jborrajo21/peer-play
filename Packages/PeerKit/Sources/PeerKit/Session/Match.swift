import Foundation
import GameCore
import Observation

/// How a match reaches the other phone and the disk. Provided by the session.
@MainActor
public struct MatchChannel {
  public let send: (Envelope.Kind, Data) -> Void
  /// Saves the session, including this match.
  public let save: () -> Void
  /// Tells the session that the outcome may have changed.
  public let outcomeChanged: () -> Void
}

/// One game being played, on either phone.
@MainActor
public protocol AnyMatch: AnyObject {
  var id: UUID { get }
  var game: Game { get }
  var firstPlayer: Player { get }
  var outcome: Outcome? { get }
  /// The state for saving. Nil on the guest, except in games where the guest holds some too.
  var hostState: Data? { get }
  /// Continues on the guest from what it had saved.
  func resume(from state: Data) throws
  /// Called each time the phones connect, after both know about the match.
  func connected()
  func disconnected()
  func receive(_ kind: Envelope.Kind, _ payload: Data) throws
  /// Called often while connected.
  func tick(_ elapsed: Duration)
}

extension AnyMatch {
  public func resume(from state: Data) throws {}
}

/// A game in which the host holds the state and the guest sees a view of it.
@MainActor @Observable
public final class Match<Rules: GameRules>: AnyMatch {
  struct HostState: Codable {
    var rules: Rules.State
    var guestMoves = 0
  }

  private struct GuestMove: Codable {
    let number: Int
    let move: Rules.Move
  }

  private struct Snapshot: Codable {
    let view: Rules.PlayerView
    let outcome: Outcome?
    let guestMoves: Int
    let wasRejected: Bool
  }

  public let id: UUID
  public let game: Game
  public let firstPlayer: Player
  public let me: Player
  /// Nil on the guest until the first snapshot arrives.
  public private(set) var view: Rules.PlayerView?
  public private(set) var outcome: Outcome?
  /// The guest sent a move that the host has not answered yet.
  public private(set) var isMovePending = false
  /// Goes up each time a move by this player is refused.
  public private(set) var rejections = 0

  @ObservationIgnored private var host: HostState?
  @ObservationIgnored private var guestMoves = 0
  @ObservationIgnored private let channel: MatchChannel

  /// A new match on the host.
  init(id: UUID, game: Game, firstPlayer: Player, seed: UInt64, channel: MatchChannel) {
    (self.id, self.game, self.firstPlayer, self.channel) = (id, game, firstPlayer, channel)
    me = .host
    host = HostState(rules: Rules.initial(seed: seed, firstPlayer: firstPlayer))
    refresh()
  }

  /// A saved match on the host.
  init(saved: SavedMatch, state: Data, channel: MatchChannel) throws {
    (id, game, firstPlayer) = (saved.id, saved.game, saved.firstPlayer)
    self.channel = channel
    me = .host
    let decoded = try JSONDecoder().decode(HostState.self, from: state)
    guard Rules.isPossible(decoded.rules) else { throw PeerError.malformedMessage }
    host = decoded
    refresh()
  }

  /// A match on the guest.
  init(guestOf id: UUID, game: Game, firstPlayer: Player, channel: MatchChannel) {
    (self.id, self.game, self.firstPlayer, self.channel) = (id, game, firstPlayer, channel)
    me = .guest
  }

  public var hostState: Data? { host.flatMap { try? JSONEncoder().encode($0) } }
  var rulesState: Rules.State? { host?.rules }

  public func play(_ move: Rules.Move) {
    if host != nil {
      if !apply(move, by: .host) { rejections += 1 }
    } else if !isMovePending {
      guard let data = try? JSONEncoder().encode(GuestMove(number: guestMoves &+ 1, move: move))
      else { return }
      isMovePending = true
      channel.send(.move, data)
    }
  }

  public func connected() {
    isMovePending = false
    if host != nil { sendSnapshot() }
  }

  public func disconnected() {
    // The move may or may not have arrived. The next snapshot tells, so it is never resent.
    isMovePending = false
    if host != nil { channel.save() }
  }

  public func receive(_ kind: Envelope.Kind, _ payload: Data) throws {
    switch (kind, me) {
    case (.move, .host):
      let received = try JSONDecoder().decode(GuestMove.self, from: payload)
      // Anything but the next number is a repeat, or followed a move that was refused.
      guard received.number == (host?.guestMoves ?? 0) &+ 1 else { return }
      if !apply(received.move, by: .guest) { sendSnapshot(wasRejected: true) }
    case (.snapshot, .guest):
      let snapshot = try JSONDecoder().decode(Snapshot.self, from: payload)
      view = snapshot.view
      outcome = snapshot.outcome
      // A snapshot that crossed our move on its way does not answer it.
      if snapshot.wasRejected || snapshot.guestMoves > guestMoves { isMovePending = false }
      if snapshot.wasRejected { rejections += 1 }
      guestMoves = snapshot.guestMoves
      if outcome != nil { channel.outcomeChanged() }
    default:
      throw PeerError.malformedMessage
    }
  }

  public func tick(_ elapsed: Duration) {
    guard var state = host, outcome == nil else { return }
    let mustTell = Rules.advance(&state.rules, by: elapsed) { UInt64.random(in: .min ... .max) }
    host = state
    if mustTell { publish() }
  }

  /// Returns false if the move was refused.
  private func apply(_ move: Rules.Move, by player: Player) -> Bool {
    guard var state = host, outcome == nil else { return false }
    let before = Rules.view(of: state.rules, for: .guest)
    do { try Rules.apply(move, by: player, to: &state.rules) } catch { return false }
    if player == .guest { state.guestMoves &+= 1 }
    host = state
    // A message that changes nothing for the guest would still tell that the host did something.
    publish(tellsGuest: player == .guest || before != Rules.view(of: state.rules, for: .guest))
    return true
  }

  /// Saves first, so that the guest never sees something the host could forget.
  private func publish(tellsGuest: Bool = true) {
    refresh()
    channel.save()
    if tellsGuest || outcome != nil { sendSnapshot() }
    if outcome != nil { channel.outcomeChanged() }
  }

  private func refresh() {
    guard let state = host?.rules else { return }
    view = Rules.view(of: state, for: .host)
    outcome = Rules.outcome(of: state)
  }

  private func sendSnapshot(wasRejected: Bool = false) {
    guard let host else { return }
    let snapshot = Snapshot(
      view: Rules.view(of: host.rules, for: .guest), outcome: outcome,
      guestMoves: host.guestMoves, wasRejected: wasRejected)
    guard let data = try? JSONEncoder().encode(snapshot) else { return }
    channel.send(.snapshot, data)
  }
}

/// How to create the matches of one game, whatever its rules type.
@MainActor
public struct GameDefinition {
  public let game: Game
  let start: (UUID, Player, UInt64, MatchChannel) -> any AnyMatch
  let restore: (SavedMatch, Data, MatchChannel) throws -> any AnyMatch
  let join: (UUID, Player, MatchChannel) -> any AnyMatch

  init(
    game: Game, start: @escaping (UUID, Player, UInt64, MatchChannel) -> any AnyMatch,
    restore: @escaping (SavedMatch, Data, MatchChannel) throws -> any AnyMatch,
    join: @escaping (UUID, Player, MatchChannel) -> any AnyMatch
  ) {
    (self.game, self.start, self.restore, self.join) = (game, start, restore, join)
  }

  public init<Rules: GameRules>(_ game: Game, rules: Rules.Type) {
    self.game = game
    start = { id, first, seed, channel in
      Match<Rules>(id: id, game: game, firstPlayer: first, seed: seed, channel: channel)
    }
    restore = { saved, state, channel in
      try Match<Rules>(saved: saved, state: state, channel: channel)
    }
    join = { id, first, channel in
      Match<Rules>(guestOf: id, game: game, firstPlayer: first, channel: channel)
    }
  }
}
