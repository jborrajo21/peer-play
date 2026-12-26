import Foundation
import GameCore
import Observation
import TiltMazeRules

/// The tilt maze, which both players win together. The phone with the marble simulates it, and
/// the host remembers how far they have come.
@MainActor @Observable
public final class TiltMazeMatch: AnyMatch {
  private struct Crossing: Codable {
    /// Whose phone the marble went to.
    let player: Player
    /// As that player sees it.
    let column: Int
  }

  /// The host's record of the match, which it also sends to the guest.
  private struct Progress: Codable {
    let seed: UInt64
    let generatorVersion: Int
    /// Goes up with every connection, so that anything sent before is ignored.
    var round = 0
    /// The players on whose phones the key has been collected.
    var keys: Set<Player> = []
    var lastCrossing: Crossing?
    var isFinished = false
  }

  private enum Message: Codable {
    case progress(Progress)
    case marble(Handoff)
    case keys(Set<Player>)
    case finished(round: Int)
  }

  public let id: UUID
  public let game = Game.tiltMaze
  public let firstPlayer: Player
  public let me: Player
  /// Nil on the guest until the host has sent it.
  public private(set) var level: MazeLevel?
  public private(set) var keys: Set<Player> = []
  public private(set) var outcome: Outcome?
  public private(set) var hasMarble = false
  public private(set) var crossings = 0

  /// Changes with every frame, so views must not observe it.
  @ObservationIgnored public internal(set) var board: MarbleBoard?
  @ObservationIgnored private var progress: Progress?
  @ObservationIgnored private var ledger = HandoffLedger()
  @ObservationIgnored private let channel: MatchChannel

  /// A new match on the host.
  init(id: UUID, firstPlayer: Player, seed: UInt64, channel: MatchChannel) {
    (self.id, self.firstPlayer, me, self.channel) = (id, firstPlayer, .host, channel)
    progress = Progress(seed: seed, generatorVersion: MazeLevel.generatorVersion)
    build(seed)
  }

  /// A saved match on the host.
  init(saved: SavedMatch, state: Data, channel: MatchChannel) throws {
    (id, firstPlayer, me, self.channel) = (saved.id, saved.firstPlayer, .host, channel)
    let progress = try Self.checked(JSONDecoder().decode(Progress.self, from: state))
    self.progress = progress
    build(progress.seed)
    (keys, outcome) = (progress.keys, progress.isFinished ? .teamWin : nil)
    openGates()
  }

  /// A match on the guest.
  init(guestOf id: UUID, firstPlayer: Player, channel: MatchChannel) {
    (self.id, self.firstPlayer, me, self.channel) = (id, firstPlayer, .guest, channel)
  }

  var round: Int { progress?.round ?? 0 }
  public var hostState: Data? {
    me == .host ? progress.flatMap { try? JSONEncoder().encode($0) } : nil
  }

  public func connected() {
    // The host may have missed the last key, or forgotten it.
    guard me == .host, var next = progress else { return send(.keys(keys)) }
    next.round += 1
    progress = next
    begin(next)
    channel.save()
    send(.progress(next))
  }

  public func disconnected() {
    // A handoff on its way may be lost, so nobody can know where the marble is.
    setMarble(nil)
    if me == .host { channel.save() }
  }

  /// Time passes in `advance` instead, once per frame.
  public func tick(_ elapsed: Duration) {}

  /// Rolls the marble if it is on this phone. Call once per frame.
  public func advance(by seconds: Double, acceleration: Vector) {
    guard outcome == nil else { return }
    switch board?.advance(by: seconds, acceleration: acceleration) {
    case .crossed(let x, let velocity):
      hasMarble = false
      let handoff = Handoff(id: ledger.nextID(), x: x, vx: velocity.x, vy: velocity.y)
      crossings += 1
      send(.marble(handoff))
      remember(handoff.mirrored, to: me.other)
    case .foundKey:
      collect([me])
      send(.keys(keys))
    case .foundExit:
      hasMarble = false
      if me == .host { finish() } else { send(.finished(round: round)) }
    case nil: break
    }
  }

  public func receive(_ kind: Envelope.Kind, _ payload: Data) throws {
    guard kind == .event else { throw PeerError.malformedMessage }
    switch (try JSONDecoder().decode(Message.self, from: payload), me) {
    case (.marble(let handoff), _):
      guard outcome == nil, !hasMarble, board != nil, try ledger.accept(handoff) else { return }
      crossings += 1
      board?.receive(handoff.mirrored)
      hasMarble = true
      remember(handoff.mirrored, to: me)
    case (.keys(let found), _):
      collect(found)
    case (.finished(let round), .host):
      guard round == self.round, !hasMarble, outcome == nil else { return }
      finish()
    case (.progress(let next), .guest):
      progress = try Self.checked(next)
      if level == nil { build(next.seed) }
      begin(next)
    default: throw PeerError.malformedMessage
    }
  }

  private static func checked(_ progress: Progress) throws -> Progress {
    guard progress.generatorVersion == MazeLevel.generatorVersion,
      (0...1_000_000).contains(progress.round),
      progress.lastCrossing.map({ (0..<MazeHalf.columns).contains($0.column) }) ?? true
    else { throw PeerError.malformedMessage }
    return progress
  }

  private func build(_ seed: UInt64) {
    let level = MazeLevel(seed: seed, firstPlayer: firstPlayer)
    self.level = level
    board = MarbleBoard(level: level, player: me)
  }

  /// Puts the marble where it last crossed, or at the start.
  private func begin(_ progress: Progress) {
    ledger.begin(round: progress.round)
    collect(progress.keys)
    if progress.isFinished {
      setMarble(nil)
      outcome = .teamWin
      return channel.outcomeChanged()
    }
    let place = progress.lastCrossing
    guard (place?.player ?? firstPlayer) == me, let level else { return setMarble(nil) }
    setMarble(place.map { MazeHalf.Cell($0.column, 0) } ?? level.start)
  }

  private func setMarble(_ cell: MazeHalf.Cell?) {
    board?.marble = cell.map { .init(position: MarbleBoard.centre(of: $0)) }
    hasMarble = cell != nil
  }

  private func collect(_ found: Set<Player>) {
    keys.formUnion(found)
    openGates()
    guard me == .host, progress?.keys != keys else { return }
    progress?.keys = keys
    channel.save()
  }

  private func openGates() {
    board?.hasKey = !keys.contains(me)
    let isOpen = keys.contains(me.other)
    if board?.isGateOpen != isOpen { board?.setGate(open: isOpen) }
  }

  private func remember(_ arrival: Handoff, to player: Player) {
    guard me == .host else { return }
    let column = min(Int(arrival.x * Double(MazeHalf.columns)), MazeHalf.columns - 1)
    progress?.lastCrossing = Crossing(player: player, column: column)
    channel.save()
  }

  private func finish() {
    progress?.isFinished = true
    outcome = .teamWin
    channel.save()
    if let progress { send(.progress(progress)) }
    channel.outcomeChanged()
  }

  private func send(_ message: Message) {
    guard let data = try? JSONEncoder().encode(message) else { return }
    channel.send(.event, data)
  }
}

extension GameDefinition {
  public static let tiltMaze = GameDefinition(
    game: .tiltMaze,
    start: { id, first, seed, channel in
      TiltMazeMatch(id: id, firstPlayer: first, seed: seed, channel: channel)
    },
    restore: { saved, state, channel in
      try TiltMazeMatch(saved: saved, state: state, channel: channel)
    },
    join: { id, first, channel in
      TiltMazeMatch(guestOf: id, firstPlayer: first, channel: channel)
    })
}
