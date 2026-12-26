import Foundation
import GameCore
import Observation

/// Two phones playing together. Outlives individual connections: when one drops, the session
/// finds the other phone again and carries on.
@MainActor @Observable
public final class Session {
  public enum Status: Equatable {
    /// Finding the other phone, for the first time or again.
    case waiting
    case connected
    /// Over for good. The error is nil when a player chose to leave.
    case ended(PeerError?)
  }

  public struct Configuration {
    public var games: [GameDefinition]
    public var store: SessionStore?
    public var tallies: TallyStore?
    /// Connects to the other phone. Called again after each failure or lost connection.
    public var connect: @MainActor () async throws -> any ByteTransport
    public var retryDelay: Duration = .seconds(1)
    public var tickInterval: Duration = .milliseconds(100)
    public var randomFirstPlayer: () -> Player = { Bool.random() ? .host : .guest }
    public var randomSeed: () -> UInt64 = { .random(in: .min ... .max) }

    public init(
      games: [GameDefinition], store: SessionStore?, tallies: TallyStore?,
      connect: @escaping @MainActor () async throws -> any ByteTransport
    ) {
      (self.games, self.store, self.tallies, self.connect) = (games, store, tallies, connect)
    }
  }

  private struct Hello: Codable {
    let player: PlayerIdentity
    /// The session a phone is returning to; nil when joining for the first time.
    let resuming: UUID?
  }

  private struct Start: Codable, Equatable {
    let match: UUID
    let game: Game
    let firstPlayer: Player
  }

  private enum Event: String, Codable {
    /// The host is in the menu, so there is no match.
    case menu
    /// The guest asks the host to leave the match, or to play again.
    case quit, rematch
  }

  private struct GameMessage: Codable {
    let match: UUID
    let body: Data
  }

  public let role: Player
  public let code: PairingCode
  public private(set) var status = Status.waiting
  public private(set) var opponent: PlayerIdentity?
  public private(set) var match: (any AnyMatch)?
  /// Why the last attempt to connect failed, while waiting.
  public private(set) var lastProblem: PeerError?
  public private(set) var link: PeerLink?

  public private(set) var id: UUID?
  private let me: PlayerIdentity
  private let configuration: Configuration
  @ObservationIgnored private var run: Task<Void, Never>?
  @ObservationIgnored private var attempt: Task<any ByteTransport, any Error>?
  @ObservationIgnored private var outbox: AsyncStream<(Envelope.Kind, Data)>.Continuation?
  @ObservationIgnored private var pause: Task<Void, Never>?

  public init(
    role: Player, code: PairingCode, me: PlayerIdentity, id: UUID? = nil,
    configuration: Configuration
  ) {
    (self.role, self.code, self.me, self.configuration) = (role, code, me, configuration)
    self.id = role == .host ? id ?? UUID() : id
  }

  /// Returns to a saved session. Fails if its match cannot be restored.
  public init(saved: SavedSession, me: PlayerIdentity, configuration: Configuration) throws {
    guard let code = PairingCode(saved.code) else { throw PeerError.malformedMessage }
    (role, self.code, self.me, self.configuration) = (saved.role, code, me, configuration)
    id = saved.id
    opponent = saved.opponent
    guard let match = saved.match else { return }
    let definition = try definition(of: match.game)
    let channel = channel(for: match.id)
    if role == .host {
      guard let state = match.hostState else { throw PeerError.malformedMessage }
      self.match = try definition.restore(match, state, channel)
    } else {
      self.match = definition.join(match.id, match.firstPlayer, channel)
    }
  }

  /// Starts connecting. `transport` is a connection already made while pairing.
  public func start(with transport: (any ByteTransport)? = nil) {
    guard run == nil else { return }
    recordOutcome()
    run = Task { [weak self] in
      var ready = transport
      while let self, !Task.isCancelled, !isEnded {
        if let transport = ready {
          ready = nil
          await use(transport)
        } else {
          ready = await nextTransport()
        }
      }
    }
  }

  /// Tries again at once, for example when the app returns to the foreground.
  public func retryNow() {
    guard status == .waiting else { return }
    attempt?.cancel()
    pause?.cancel()
  }

  /// Ends the session for both players.
  public func leave() {
    end(with: nil)
  }

  // MARK: Matches

  /// Starts a match. Only the host can.
  public func startMatch(of game: Game) {
    guard role == .host, status == .connected else { return }
    begin(game, firstPlayer: configuration.randomFirstPlayer())
  }

  /// Plays the same game again with the other player going first.
  public func rematch() {
    guard status == .connected, let match, match.outcome != nil else { return }
    if role == .host {
      begin(match.game, firstPlayer: match.firstPlayer.other)
    } else {
      send(.rematch, about: match.id)
    }
  }

  /// Returns both players to the menu. An unfinished match does not count.
  public func quitMatch() {
    guard let match else { return }
    if role == .host {
      self.match = nil
      save()
      send(.menu, about: match.id)
    } else {
      send(.quit, about: match.id)
    }
  }

  public func tally(in game: Game) -> Tally {
    guard let opponent else { return Tally() }
    return configuration.tallies?.tally(against: opponent.id, in: game) ?? Tally()
  }

  /// Lets time pass in the match. Does nothing unless connected.
  func tick(_ elapsed: Duration) {
    guard status == .connected else { return }
    match?.tick(elapsed)
  }

  private func begin(_ game: Game, firstPlayer: Player) {
    guard let definition = try? definition(of: game) else { return }
    let id = UUID()
    match = definition.start(id, firstPlayer, configuration.randomSeed(), channel(for: id))
    save()
    announceMatch()
  }

  private func definition(of game: Game) throws -> GameDefinition {
    guard let definition = configuration.games.first(where: { $0.game == game }) else {
      throw PeerError.malformedMessage
    }
    return definition
  }

  private func channel(for match: UUID) -> MatchChannel {
    MatchChannel(
      send: { [weak self] kind, body in
        guard let data = try? JSONEncoder().encode(GameMessage(match: match, body: body)) else {
          return
        }
        self?.outbox?.yield((kind, data))
      },
      save: { [weak self] in self?.save() },
      outcomeChanged: { [weak self] in self?.recordOutcome() })
  }

  private func recordOutcome() {
    guard let match, let outcome = match.outcome, let opponent else { return }
    try? configuration.tallies?.record(
      outcome, for: role, match: match.id, game: match.game, against: opponent.id)
  }

  // MARK: Connection

  private var isEnded: Bool {
    if case .ended = status { true } else { false }
  }

  private func nextTransport() async -> (any ByteTransport)? {
    let attempt = Task { try await configuration.connect() }
    self.attempt = attempt
    do {
      let transport = try await withTaskCancellationHandler {
        try await attempt.value
      } onCancel: {
        attempt.cancel()
      }
      lastProblem = nil
      return transport
    } catch {
      if let problem = error as? PeerError { lastProblem = problem }
      let pause = Task { [delay = configuration.retryDelay] in
        _ = try? await Task.sleep(for: delay)
      }
      self.pause = pause
      await pause.value
      return nil
    }
  }

  private func use(_ transport: any ByteTransport) async {
    let resuming = opponent == nil ? nil : id
    let link = PeerLink(transport: transport, sessionID: id ?? UUID())
    self.link = link
    let hello = try? JSONEncoder().encode(Hello(player: me, resuming: resuming))
    try? await link.start(hello: hello ?? Data())

    let (messages, outbox) = AsyncStream<(Envelope.Kind, Data)>.makeStream()
    self.outbox = outbox
    let sender = Task {
      for await (kind, data) in messages { try? await link.send(kind, payload: data) }
    }
    var ticker: Task<Void, Never>?
    defer {
      ticker?.cancel()
      outbox.finish()
      _ = sender
    }

    for await event in link.events {
      switch event {
      case .ready(let envelope):
        guard accept(envelope) else {
          await link.close()
          // The host keeps waiting for the right guest.
          if role == .guest { end(with: .unknownSession) } else { lostConnection() }
          return
        }
        ticker = startTicking()
      case .message(let envelope):
        do { try receive(envelope) } catch {
          await link.close()
          return lostConnection()
        }
      case .closed(let error):
        switch error {
        case nil: end(with: nil)
        case .versionMismatch, .unknownSession: end(with: error)
        default:
          // Before the first hello there is no session to return to.
          if opponent == nil { end(with: error) } else { lostConnection() }
        }
      }
    }
  }

  /// Checks that the other phone belongs to this session.
  private func accept(_ envelope: Envelope) -> Bool {
    guard let hello = try? JSONDecoder().decode(Hello.self, from: envelope.payload) else {
      return false
    }
    let isReturning = opponent != nil
    if isReturning, hello.player.id != opponent?.id { return false }
    if role == .host {
      guard hello.resuming == nil || hello.resuming == id else { return false }
    } else {
      guard !isReturning || envelope.sessionID == id else { return false }
      id = envelope.sessionID
    }
    opponent = hello.player
    status = .connected
    save()
    if role == .host { announceMatch() } else { match?.connected() }
    return true
  }

  private func startTicking() -> Task<Void, Never> {
    Task { [weak self, interval = configuration.tickInterval] in
      let clock = ContinuousClock()
      var last = clock.now
      while !Task.isCancelled {
        try? await Task.sleep(for: interval)
        let now = clock.now
        guard !Task.isCancelled else { return }
        self?.tick(now - last)
        last = now
      }
    }
  }

  private func lostConnection() {
    guard !isEnded else { return }
    status = .waiting
    link = nil
    outbox = nil
    match?.disconnected()
  }

  private func end(with error: PeerError?) {
    guard !isEnded else { return }
    status = .ended(error)
    if let link { Task { await link.close() } }
    link = nil
    outbox = nil
    configuration.store?.delete()
    attempt?.cancel()
    pause?.cancel()
  }

  // MARK: Messages

  /// Tells the guest what is being played, then sends the current position.
  private func announceMatch() {
    guard let match else { return send(.menu, about: UUID()) }
    let start = Start(match: match.id, game: match.game, firstPlayer: match.firstPlayer)
    guard let data = try? JSONEncoder().encode(start) else { return }
    outbox?.yield((.start, data))
    match.connected()
  }

  private func send(_ event: Event, about match: UUID) {
    guard let body = try? JSONEncoder().encode(event),
      let data = try? JSONEncoder().encode(GameMessage(match: match, body: body))
    else { return }
    outbox?.yield((.event, data))
  }

  private func receive(_ envelope: Envelope) throws {
    let decoder = JSONDecoder()
    if envelope.kind == .start {
      let start = try decoder.decode(Start.self, from: envelope.payload)
      guard role == .guest else { throw PeerError.malformedMessage }
      guard start.match != match?.id else { return }
      match = try definition(of: start.game)
        .join(start.match, start.firstPlayer, channel(for: start.match))
      return save()
    }

    let message = try decoder.decode(GameMessage.self, from: envelope.payload)
    if envelope.kind == .event, let event = try? decoder.decode(Event.self, from: message.body) {
      switch (event, role) {
      case (.menu, .guest):
        match = nil
        save()
      // A request about an earlier match arrived too late to matter.
      case (.quit, .host): if message.match == match?.id { quitMatch() }
      case (.rematch, .host): if message.match == match?.id { rematch() }
      default: throw PeerError.malformedMessage
      }
      return
    }
    guard let match, message.match == match.id else { return }
    try match.receive(envelope.kind, message.body)
  }

  private func save() {
    guard let store = configuration.store, let id, let opponent, !isEnded else { return }
    let saved = match.map {
      SavedMatch(
        id: $0.id, game: $0.game, firstPlayer: $0.firstPlayer, hostState: $0.hostState)
    }
    try? store.save(
      SavedSession(id: id, role: role, code: code.digits, opponent: opponent, match: saved))
  }
}
