import Foundation
import GameCore
import Observation

/// How a match reaches the other phone and the disk. Provided by the session.
@MainActor
public struct MatchChannel {
  /// To one player, or to everyone else when nil. Guests only reach the host.
  let deliver: (Envelope.Kind, Data, Player?) -> Void
  /// Saves the session, including this match.
  public let save: () -> Void
  /// Tells the session that the outcome may have changed.
  public let outcomeChanged: () -> Void

  init(
    deliver: @escaping (Envelope.Kind, Data, Player?) -> Void, save: @escaping () -> Void,
    outcomeChanged: @escaping () -> Void
  ) {
    (self.deliver, self.save, self.outcomeChanged) = (deliver, save, outcomeChanged)
  }

  /// For a match between two, where there is only one other player.
  public init(
    send: @escaping (Envelope.Kind, Data) -> Void, save: @escaping () -> Void,
    outcomeChanged: @escaping () -> Void
  ) {
    self.init(
      deliver: { kind, data, _ in send(kind, data) }, save: save, outcomeChanged: outcomeChanged)
  }

  public func send(_ kind: Envelope.Kind, _ data: Data) { deliver(kind, data, nil) }
}

/// One game being played, on either phone.
@MainActor
public protocol AnyMatch: AnyObject {
  var id: UUID { get }
  var game: Game { get }
  var firstPlayer: Player { get }
  /// In the order of their turns.
  var players: [Player] { get }
  var outcome: Outcome? { get }
  /// The state for saving. Nil on the guest, except in games where the guest holds some too.
  var hostState: Data? { get }
  /// Continues on the guest from what it had saved.
  func resume(from state: Data) throws
  /// Called each time the phones connect, after both know about the match.
  func connected()
  /// The same on the host of more than one guest, for the one that connected.
  func connected(to player: Player)
  func disconnected()
  func receive(_ kind: Envelope.Kind, _ payload: Data) throws
  func receive(_ kind: Envelope.Kind, _ payload: Data, from player: Player) throws
  /// Called often while connected.
  func tick(_ elapsed: Duration)
}

extension AnyMatch {
  public var players: [Player] { Player.pair }
  public func resume(from state: Data) throws {}
  public func connected(to player: Player) { connected() }
  public func receive(_ kind: Envelope.Kind, _ payload: Data, from player: Player) throws {
    try receive(kind, payload)
  }
}

/// A game in which the host holds the state and each guest sees a view of it.
@MainActor @Observable
public final class Match<Rules: GameRules>: AnyMatch {
  struct HostState: Codable {
    var rules: Rules.State
    /// How many moves of each guest were accepted.
    var guestMoves: [Player: Int] = [:]

    init(rules: Rules.State) { self.rules = rules }

    init(from decoder: any Decoder) throws {
      let values = try decoder.container(keyedBy: CodingKeys.self)
      rules = try values.decode(Rules.State.self, forKey: .rules)
      // One number when there was only one guest.
      if let moves = try? values.decode(Int.self, forKey: .guestMoves) {
        guestMoves = [.guest: moves]
      } else {
        guestMoves = try values.decode([Player: Int].self, forKey: .guestMoves)
      }
    }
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
  public let players: [Player]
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
  init(
    id: UUID, game: Game, firstPlayer: Player, players: Int = 2, seed: UInt64,
    channel: MatchChannel
  ) {
    (self.id, self.game, self.firstPlayer, self.channel) = (id, game, firstPlayer, channel)
    me = .host
    self.players = Player.table(of: players)
    host = HostState(
      rules: Rules.initial(seed: seed, firstPlayer: firstPlayer, players: players))
    refresh()
  }

  /// A saved match on the host.
  init(saved: SavedMatch, state: Data, channel: MatchChannel) throws {
    (id, game, firstPlayer) = (saved.id, saved.game, saved.firstPlayer)
    self.channel = channel
    me = .host
    guard Rules.tableSizes.contains(saved.playerCount) else { throw PeerError.malformedMessage }
    players = Player.table(of: saved.playerCount)
    let decoded = try JSONDecoder().decode(HostState.self, from: state)
    guard Rules.isPossible(decoded.rules) else { throw PeerError.malformedMessage }
    host = decoded
    refresh()
  }

  /// A match on the guest.
  init(
    guestOf id: UUID, game: Game, firstPlayer: Player, players: Int = 2, me: Player = .guest,
    channel: MatchChannel
  ) {
    (self.id, self.game, self.firstPlayer, self.channel) = (id, game, firstPlayer, channel)
    self.me = me
    self.players = Player.table(of: players)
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
    for player in players where host != nil && player != me { sendSnapshot(to: player) }
  }

  public func connected(to player: Player) { sendSnapshot(to: player) }

  public func disconnected() {
    // The move may or may not have arrived. The next snapshot tells, so it is never resent.
    isMovePending = false
    if host != nil { channel.save() }
  }

  public func receive(_ kind: Envelope.Kind, _ payload: Data) throws {
    try receive(kind, payload, from: me == .host ? .guest : .host)
  }

  public func receive(_ kind: Envelope.Kind, _ payload: Data, from player: Player) throws {
    switch kind {
    case .move where host != nil:
      let received = try JSONDecoder().decode(GuestMove.self, from: payload)
      // Anything but the next number is a repeat, or followed a move that was refused.
      guard received.number == (host?.guestMoves[player] ?? 0) &+ 1 else { return }
      if !apply(received.move, by: player) { sendSnapshot(to: player, wasRejected: true) }
    case .snapshot where host == nil:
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
    if mustTell { publish(to: players) }
  }

  /// Returns false if the move was refused.
  private func apply(_ move: Rules.Move, by player: Player) -> Bool {
    guard var state = host, outcome == nil else { return false }
    let before = views(of: state.rules)
    do { try Rules.apply(move, by: player, to: &state.rules) } catch { return false }
    if player != .host { state.guestMoves[player, default: 0] &+= 1 }
    host = state
    // A message that changes nothing for a guest would still tell that someone did something.
    let after = views(of: state.rules)
    publish(to: players.filter { $0 != .host && ($0 == player || before[$0] != after[$0]) })
    return true
  }

  private func views(of state: Rules.State) -> [Player: Rules.PlayerView] {
    Dictionary(
      uniqueKeysWithValues: players.filter { $0 != .host }.map {
        ($0, Rules.view(of: state, for: $0))
      })
  }

  /// Saves first, so that no guest ever sees something the host could forget.
  private func publish(to guests: [Player]) {
    refresh()
    channel.save()
    for player in players where player != .host && (outcome != nil || guests.contains(player)) {
      sendSnapshot(to: player)
    }
    if outcome != nil { channel.outcomeChanged() }
  }

  private func refresh() {
    guard let state = host?.rules else { return }
    view = Rules.view(of: state, for: .host)
    outcome = Rules.outcome(of: state)
  }

  private func sendSnapshot(to player: Player, wasRejected: Bool = false) {
    guard let host else { return }
    let snapshot = Snapshot(
      view: Rules.view(of: host.rules, for: player), outcome: outcome,
      guestMoves: host.guestMoves[player] ?? 0, wasRejected: wasRejected)
    guard let data = try? JSONEncoder().encode(snapshot) else { return }
    channel.deliver(.snapshot, data, player)
  }
}

/// What every device knows about a match when it starts.
struct MatchSetup {
  let id: UUID
  let firstPlayer: Player
  var players = 2
  var me = Player.host
}

/// How to create the matches of one game, whatever its rules type.
@MainActor
public struct GameDefinition {
  public let game: Game
  /// How many can play.
  public let tableSizes: [Int]
  let start: (MatchSetup, UInt64, MatchChannel) -> any AnyMatch
  let restore: (SavedMatch, Data, MatchChannel) throws -> any AnyMatch
  let join: (MatchSetup, MatchChannel) -> any AnyMatch

  /// A game for two with a match of its own kind.
  init(
    game: Game, start: @escaping (UUID, Player, UInt64, MatchChannel) -> any AnyMatch,
    restore: @escaping (SavedMatch, Data, MatchChannel) throws -> any AnyMatch,
    join: @escaping (UUID, Player, MatchChannel) -> any AnyMatch
  ) {
    (self.game, self.restore, tableSizes) = (game, restore, [2])
    self.start = { setup, seed, channel in start(setup.id, setup.firstPlayer, seed, channel) }
    self.join = { setup, channel in join(setup.id, setup.firstPlayer, channel) }
  }

  public init<Rules: GameRules>(_ game: Game, rules: Rules.Type) {
    (self.game, tableSizes) = (game, Rules.tableSizes)
    start = { setup, seed, channel in
      Match<Rules>(
        id: setup.id, game: game, firstPlayer: setup.firstPlayer, players: setup.players,
        seed: seed, channel: channel)
    }
    restore = { saved, state, channel in
      try Match<Rules>(saved: saved, state: state, channel: channel)
    }
    join = { setup, channel in
      Match<Rules>(
        guestOf: setup.id, game: game, firstPlayer: setup.firstPlayer, players: setup.players,
        me: setup.me, channel: channel)
    }
  }
}
