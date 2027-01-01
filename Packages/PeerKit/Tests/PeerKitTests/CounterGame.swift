import Foundation
import GameCore
import os

@testable import PeerKit

/// The smallest useful game: players take turns adding 1 to 3, and whoever reaches 21 wins.
enum CounterRules: GameRules {
  struct State: Codable, Equatable, Sendable {
    var total = 0
    var turn: Player
    var secret: UInt64
    var elapsed = Duration.zero
  }
  struct Move: Codable, Equatable, Sendable { let add: Int }
  struct PlayerView: Codable, Equatable, Sendable {
    let total: Int
    let turn: Player
  }

  static func initial(seed: UInt64, firstPlayer: Player) -> State {
    State(turn: firstPlayer, secret: seed)
  }

  static func apply(_ move: Move, by player: Player, to state: inout State) throws {
    guard state.turn == player else { throw MoveError.notYourTurn }
    guard (1...3).contains(move.add) else { throw MoveError.notAllowed }
    state.total += move.add
    state.turn = player.other
  }

  static func view(of state: State, for player: Player) -> PlayerView {
    PlayerView(total: state.total, turn: state.turn)
  }

  static func outcome(of state: State) -> Outcome? {
    state.total >= 21 ? .win(state.turn.other) : nil
  }

  static func advance(
    _ state: inout State, by elapsed: Duration, freshSeed: () -> UInt64
  ) -> Bool {
    state.elapsed += elapsed
    return false
  }
}

/// Breaks the connection when the given number of messages have been sent in either direction.
struct BreakingTransport: ByteTransport {
  let inner: FakeTransport
  let remaining: OSAllocatedUnfairLock<Int>
  /// While true, messages vanish, as if the other phone had gone out of range.
  let isMuted: OSAllocatedUnfairLock<Bool>
  var events: AsyncStream<TransportEvent> { inner.events }

  func send(_ data: Data) {
    if isMuted.withLock({ $0 }) { return }
    let isLast = remaining.withLock { count in
      count -= 1
      return count == 0
    }
    if isLast { inner.drop() } else { inner.send(data) }
  }
  func close() { inner.close() }
}

/// Hands both phones the two ends of each new connection.
@MainActor
final class Meeting {
  private var waiting: [Player: CheckedContinuation<any ByteTransport, any Error>] = [:]
  /// When set, the next connection breaks at this message.
  var breakAt: Int?
  private(set) var connections = 0
  var delay: @Sendable () -> Duration = { .zero }
  private(set) var ends: [FakeTransport] = []
  private let mute = OSAllocatedUnfairLock(initialState: false)
  var isMuted: Bool {
    get { mute.withLock { $0 } }
    set { mute.withLock { $0 = newValue } }
  }
  var isBlocked = false {
    didSet { meet() }
  }

  func connect(_ player: Player) async throws -> any ByteTransport {
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        waiting[player] = continuation
        meet()
      }
    } onCancel: {
      Task { @MainActor in
        self.waiting.removeValue(forKey: player)?.resume(throwing: CancellationError())
      }
    }
  }

  func drop() { ends.first?.drop() }
  func isWaiting(_ player: Player) -> Bool { waiting[player] != nil }

  /// Joins a waiting phone by hand, to send it anything.
  func impersonate(_ player: Player) async throws -> FakeTransport {
    guard await eventually({ self.isWaiting(player.other) }) else { throw TimedOut() }
    let (theirs, mine) = FakeTransport.pair()
    waiting.removeValue(forKey: player.other)?.resume(returning: theirs)
    return mine
  }

  private func meet() {
    guard !isBlocked, waiting.count == 2 else { return }
    let (host, guest) = FakeTransport.pair(delay: delay)
    ends = [host, guest]
    connections += 1
    let remaining = OSAllocatedUnfairLock(initialState: breakAt ?? .max)
    breakAt = nil
    isMuted = false
    let pair = [Player.host: host, .guest: guest]
    for (player, continuation) in waiting {
      continuation.resume(
        returning: BreakingTransport(inner: pair[player]!, remaining: remaining, isMuted: mute))
    }
    waiting = [:]
  }
}

@MainActor
final class Phone {
  let session: Session
  let folder: URL

  var match: Match<CounterRules>? { session.match as? Match<CounterRules> }
  var store: SessionStore { SessionStore(folder: folder) }
  var tallies: TallyStore { TallyStore(folder: folder) }

  static let code = SessionCode("111222")!

  init(
    _ role: Player, at meeting: Meeting, me: PlayerIdentity? = nil, folder: URL? = nil,
    resume: Bool = false, id: UUID? = nil, first: Player = .host,
    tickInterval: Duration = .seconds(3_600), games: [Game] = [.checkers],
    definitions: [GameDefinition]? = nil
  ) throws {
    let folder =
      folder ?? FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    self.folder = folder
    let me = me ?? PlayerIdentity(id: UUID(), name: role.rawValue)
    var configuration = Session.Configuration(
      games: definitions ?? games.map { GameDefinition($0, rules: CounterRules.self) },
      store: SessionStore(folder: folder), tallies: TallyStore(folder: folder),
      connect: { try await meeting.connect(role) })
    configuration.retryDelay = .milliseconds(1)
    // Tests move time themselves.
    configuration.tickInterval = tickInterval
    configuration.randomFirstPlayer = { _ in first }
    configuration.randomSeed = { 99 }
    if resume, case .loaded(let saved) = SessionStore(folder: folder).load() {
      session = try Session(saved: saved, me: me, configuration: configuration)
    } else {
      session = Session(
        role: role, code: Self.code, me: me, id: id, configuration: configuration)
    }
  }

  /// Plays whenever it is this player's turn, always choosing the same move for a position.
  func playToTheEnd() async {
    await eventually {
      if let match = self.match, let view = match.view, match.outcome == nil,
        view.turn == match.me, !match.isMovePending, self.session.status == .connected
      {
        match.play(.init(add: view.total % 3 + 1))
      }
      return self.match?.outcome != nil
    }
  }
}

struct TimedOut: Error {}

@MainActor
@discardableResult
func eventually(
  within limit: Duration = .seconds(20), _ condition: @MainActor () -> Bool
) async -> Bool {
  let clock = ContinuousClock()
  let deadline = clock.now + limit
  while !condition() {
    if clock.now > deadline { return false }
    try? await Task.sleep(for: .microseconds(200))
  }
  return true
}
