import Foundation
import GameCore
import Observation

/// Phones playing together: the host and up to three guests, who are each connected to the host.
/// Outlives individual connections: when one drops, the session finds that phone again and
/// carries on.
@MainActor @Observable
public final class Session {
  public enum Status: Equatable {
    /// Someone is missing, for the first time or again.
    case waiting
    case connected
    /// Over for good. The error is nil when a player chose to leave.
    case ended(PeerError?)
  }

  public struct Configuration {
    public var games: [GameDefinition]
    public var store: SessionStore?
    public var tallies: TallyStore?
    /// Connects to the host, or to one more guest. Called again after each failure or lost
    /// connection, and on the host while there are free seats.
    public var connect: @MainActor () async throws -> any ByteTransport
    /// Called on the host when everybody is there and nobody else can join.
    public var stopConnecting: @MainActor () -> Void = {}
    /// The seats, with the host's.
    public var maxPlayers = 2
    public var retryDelay: Duration = .seconds(1)
    public var tickInterval: Duration = .milliseconds(100)
    /// The other phone counts as gone after three of these without a word.
    public var heartbeat: Duration = .seconds(2)
    public var randomFirstPlayer: ([Player]) -> Player = { $0.randomElement() ?? .host }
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
    /// Names, because an older version may not know every game.
    let games: [String]
    let lastFinished: FinishedMatch?
  }

  private struct Start: Codable, Equatable {
    let match: UUID
    let game: Game
    let firstPlayer: Player
    let players: Int
  }

  /// Who is at the table. Sent to each guest whenever it changes.
  private struct Roster: Codable {
    /// In the order of their seats.
    let members: [PlayerIdentity]
    let you: Player
    let absent: [Player]
    let suggestions: [Player: Game]
    /// Set when somebody left during a match.
    let departed: PlayerIdentity?
  }

  /// What a guest would like to play, or nil to take that back.
  private struct Suggestion: Codable { let game: Game? }

  private enum Event: String, Codable {
    /// The host is in the menu, so there is no match.
    case menu
    /// The guest asks the host to leave the match, or to play again.
    case quit, rematch
    /// The host has no seat for a new guest.
    case full
  }

  private struct GameMessage: Codable {
    let match: UUID
    let body: Data
  }

  private final class Peer {
    let link: PeerLink
    let outbox: AsyncStream<(Envelope.Kind, Data)>.Continuation

    init(link: PeerLink, outbox: AsyncStream<(Envelope.Kind, Data)>.Continuation) {
      (self.link, self.outbox) = (link, outbox)
    }
  }

  /// This player's seat. A guest's can change between matches, when others come and go.
  public private(set) var role: Player
  public let code: SessionCode
  public private(set) var status = Status.waiting
  /// Everyone in the order of their seats, this player included. Empty on a guest that has not
  /// reached the host yet.
  public private(set) var members: [PlayerIdentity]
  /// Those who are not connected now.
  public private(set) var absent: [Player] = []
  /// What the guests would like to play next.
  public private(set) var suggestions: [Player: Game] = [:]
  /// Who left and so ended the last match, until `dismissDeparture`.
  public private(set) var departed: PlayerIdentity?
  public private(set) var match: (any AnyMatch)?
  /// Why the last attempt to connect failed, while waiting.
  public private(set) var lastProblem: PeerError?
  private var peers: [Player: Peer] = [:]

  public private(set) var id: UUID?
  /// The longest time one tick may pass on. After the app was suspended, the clock has moved
  /// on by much more, and nobody was playing.
  static let longestTick = Duration.milliseconds(500)
  private static let saveInterval = Duration.seconds(5)

  public let me: PlayerIdentity
  @ObservationIgnored private var lastFinished: FinishedMatch?
  @ObservationIgnored private var unsaved = Duration.zero
  /// No time passes in the match while set.
  @ObservationIgnored var isPaused = false
  private let configuration: Configuration
  @ObservationIgnored private var run: Task<Void, Never>?
  @ObservationIgnored private var attempt: Task<any ByteTransport, any Error>?
  @ObservationIgnored private var pause: Task<Void, Never>?
  @ObservationIgnored private var ticker: Task<Void, Never>?
  /// A connection that has not said who it is yet.
  @ObservationIgnored private var greeting: PeerLink?
  /// Resumes the host's search for guests.
  @ObservationIgnored private var wake: CheckedContinuation<Void, Never>?

  public init(
    role: Player, code: SessionCode, me: PlayerIdentity, id: UUID? = nil,
    configuration: Configuration
  ) {
    (self.role, self.code, self.me, self.configuration) = (role, code, me, configuration)
    self.id = role == .host ? id ?? UUID() : id
    members = role == .host ? [me] : []
  }

  public var isHost: Bool { role == .host }
  /// The seats that are taken, in the order of turns.
  public var players: [Player] { Player.table(of: members.count) }
  /// The host, or on the host the first guest. In a session of two, the other player.
  public var opponent: PlayerIdentity? { members.dropFirst(isHost ? 1 : 0).first }
  /// A connection to another phone, to measure.
  public var link: PeerLink? {
    players.lazy.compactMap { self.peers[$0]?.link }.first ?? peers[.host]?.link
  }
  /// More guests can join now.
  public var hasFreeSeats: Bool {
    isHost && match == nil && members.count < configuration.maxPlayers
  }

  public func name(of player: Player) -> String? {
    players.firstIndex(of: player).map { members[$0].name }
  }

  /// The games for as many players as there are.
  public func canPlay(_ game: Game) -> Bool {
    configuration.games.first { $0.game == game }?.tableSizes.contains(members.count) == true
  }

  /// Returns to a saved session. Fails if its match cannot be restored.
  public init(saved: SavedSession, me: PlayerIdentity, configuration: Configuration) throws {
    guard let code = SessionCode(saved.code) else { throw PeerError.malformedMessage }
    (role, self.code, self.me, self.configuration) = (saved.role, code, me, configuration)
    id = saved.id
    var members =
      saved.members ?? (saved.role == .host ? [me, saved.opponent] : [saved.opponent, me])
    let players = Player.table(of: members.count)
    guard members.count <= Player.allCases.count, let seat = players.firstIndex(of: saved.role),
      saved.match.map({ $0.playerCount == members.count }) ?? true
    else { throw PeerError.malformedMessage }
    members[seat] = me
    self.members = members
    lastFinished = saved.lastFinished
    guard let match = saved.match else { return }
    let definition = try definition(of: match.game)
    let channel = channel(for: match.id)
    if role == .host {
      guard let state = match.hostState else { throw PeerError.malformedMessage }
      self.match = try definition.restore(match, state, channel)
    } else {
      let joined = definition.join(
        MatchSetup(
          id: match.id, firstPlayer: match.firstPlayer, players: match.playerCount, me: role),
        channel)
      if let state = match.hostState { try joined.resume(from: state) }
      self.match = joined
    }
  }

  /// Starts connecting. `transport` is a connection already made while pairing.
  public func start(with transport: (any ByteTransport)? = nil) {
    guard run == nil else { return }
    absent = players.filter { $0 != role }
    recordOutcome()
    ticker = startTicking()
    run = Task { [weak self] in
      var ready = transport
      while let self, !Task.isCancelled, !isEnded {
        if let transport = ready {
          ready = nil
          let link = makeLink(over: transport)
          if isHost {
            // The host goes on looking for others meanwhile.
            Task { await self.use(link) }
          } else {
            await use(link)
          }
        } else if isHost, !needsGuests {
          // Others may have called already, while this phone welcomes the last one.
          if greeting == nil { configuration.stopConnecting() }
          await withCheckedContinuation { wake = $0 }
        } else {
          ready = await nextTransport()
        }
      }
    }
  }

  /// Tries again at once, for example when the app returns to the foreground.
  public func retryNow() {
    guard !isEnded else { return }
    attempt?.cancel()
    pause?.cancel()
  }

  /// This phone is online again, and now only waits for the other one.
  public func reachedRelay() {
    if lastProblem == .offline { lastProblem = nil }
  }

  /// Ends the session for both players.
  public func leave() {
    end(with: nil)
  }

  // MARK: The table

  /// Plays on with those who are there. Ends the match. Only the host can, and only if at least
  /// one guest is left.
  public func goOnWithoutAbsent() {
    guard isHost, !isEnded, canGoOnWithoutAbsent else { return }
    remove(Set(absent))
  }

  public var canGoOnWithoutAbsent: Bool {
    isHost && !absent.isEmpty && members.count - absent.count >= 2
  }

  /// Tells everyone what this guest would like to play. Nil takes it back.
  public func suggest(_ game: Game?) {
    guard !isHost, status == .connected, match == nil else { return }
    suggestions[role] = game
    if let data = try? JSONEncoder().encode(Suggestion(game: game)) {
      peers[.host]?.outbox.yield((.roster, data))
    }
  }

  public func dismissDeparture() { departed = nil }

  private func remove(_ seats: Set<Player>) {
    let wasPlaying = match != nil
    let leaving = players.first(where: seats.contains).flatMap(player(at:))
    let staying = players.filter { !seats.contains($0) }
    let moved = zip(Player.allCases, staying)
    members = staying.compactMap(player(at:))
    peers = moved.reduce(into: [:]) { $0[$1.0] = peers[$1.1] }
    suggestions = moved.reduce(into: [:]) { $0[$1.0] = suggestions[$1.1] }
    match = nil
    // It was against someone else.
    lastFinished = nil
    if wasPlaying { departed = leaving }
    updateStatus()
    save()
    announceTable(departed: wasPlaying ? leaving : nil)
    send(.menu, about: UUID())
    changed()
  }

  private func player(at seat: Player) -> PlayerIdentity? {
    players.firstIndex(of: seat).map { members[$0] }
  }

  private func announceTable(departed: PlayerIdentity? = nil) {
    guard isHost else { return }
    for (player, peer) in peers {
      let roster = Roster(
        members: members, you: player, absent: absent, suggestions: suggestions,
        departed: departed)
      if let data = try? JSONEncoder().encode(roster) { peer.outbox.yield((.roster, data)) }
    }
  }

  private func receive(_ roster: Roster) throws {
    let players = Player.table(of: roster.members.count)
    guard !isHost, (2...Player.allCases.count).contains(roster.members.count),
      roster.you != .host, let seat = players.firstIndex(of: roster.you),
      roster.members[seat].id == me.id, roster.members[0].id == members.first?.id
    else { throw PeerError.malformedMessage }
    if roster.members.map(\.id) != members.map(\.id) { lastFinished = nil }
    role = roster.you
    members = roster.members
    absent = roster.absent.filter { $0 != roster.you }
    suggestions = roster.suggestions
    if let departed = roster.departed { self.departed = departed }
    updateStatus()
    save()
  }

  private func receive(_ suggestion: Suggestion, from player: Player) {
    // It may have crossed the start of a match.
    guard match == nil, suggestion.game.map(canPlay) ?? true else { return }
    suggestions[player] = suggestion.game
    announceTable()
  }

  // MARK: Matches

  /// Starts a match. Only the host can.
  public func startMatch(of game: Game) {
    guard role == .host, status == .connected, canPlay(game) else { return }
    begin(game, firstPlayer: configuration.randomFirstPlayer(players))
  }

  /// Plays the same game again with the next player going first.
  public func rematch() {
    guard status == .connected, let match, match.outcome != nil else { return }
    if role == .host {
      begin(match.game, firstPlayer: players.next(after: match.firstPlayer))
    } else {
      send(.rematch, about: match.id)
    }
  }

  /// Returns all players to the menu. An unfinished match does not count.
  public func quitMatch() {
    guard let match else { return }
    if role == .host {
      self.match = nil
      save()
      send(.menu, about: match.id)
      changed()
    } else {
      send(.quit, about: match.id)
    }
  }

  public func tally(in game: Game) -> Tally {
    guard let opponent, members.count == 2 else { return Tally() }
    return configuration.tallies?.tally(against: opponent.id, in: game) ?? Tally()
  }

  /// Lets time pass in the match. Does nothing unless connected.
  func tick(_ elapsed: Duration) {
    guard !isPaused, status == .connected, let match else { return }
    match.tick(elapsed)
    // Clocks change without a move, so save them now and then.
    unsaved += elapsed
    if match.outcome == nil, unsaved >= Self.saveInterval { save() }
  }

  /// Call when the app goes to the background, where it may be closed without warning.
  public func appEnteredBackground() {
    save()
  }

  private func begin(_ game: Game, firstPlayer: Player) {
    guard let definition = try? definition(of: game) else { return }
    let id = UUID()
    match = definition.start(
      MatchSetup(id: id, firstPlayer: firstPlayer, players: members.count),
      configuration.randomSeed(), channel(for: id))
    suggestions = [:]
    save()
    for player in peers.keys { announceMatch(to: player) }
    changed()
  }

  private func definition(of game: Game) throws -> GameDefinition {
    guard let definition = configuration.games.first(where: { $0.game == game }) else {
      throw PeerError.malformedMessage
    }
    return definition
  }

  private func channel(for match: UUID) -> MatchChannel {
    MatchChannel(
      deliver: { [weak self] kind, body, player in
        guard let data = try? JSONEncoder().encode(GameMessage(match: match, body: body)) else {
          return
        }
        guard let self else { return }
        for (seat, peer) in peers where player == nil || seat == player {
          peer.outbox.yield((kind, data))
        }
      },
      save: { [weak self] in self?.save() },
      outcomeChanged: { [weak self] in self?.recordOutcome() })
  }

  private func recordOutcome() {
    guard let match, let outcome = match.outcome else { return }
    // Results are kept between two only.
    guard match.players.count == 2 else { return save() }
    let finished = FinishedMatch(
      id: match.id, game: match.game, outcome: outcome, players: members.map(\.id))
    lastFinished = finished
    save()
    record(finished)
  }

  private func record(_ finished: FinishedMatch) {
    guard let opponent, members.count == 2, finished.players == members.map(\.id) else { return }
    try? configuration.tallies?.record(
      finished.outcome, for: role, match: finished.id, game: finished.game, against: opponent.id)
  }

  // MARK: Connection

  private var isEnded: Bool {
    if case .ended = status { true } else { false }
  }

  /// The host looks for one guest at a time. At a table for more than two it also answers those
  /// who get no seat, but not while things move, because that could slow down the connection.
  private var needsGuests: Bool {
    guard greeting == nil else { return false }
    return members.count < 2 || !absent.isEmpty
      || (configuration.maxPlayers > 2
        && !(match.map { Self.movingGames.contains($0.game) } ?? false))
  }

  private static let movingGames: Set<Game> = [.airHockey, .pingPong]

  /// Call when `needsGuests` may have changed.
  private func changed() {
    if isHost, !needsGuests { attempt?.cancel() }
    wake?.resume()
    wake = nil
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
      if isHost, !needsGuests {
        lastProblem = nil
        return nil
      }
      lastProblem = error as? PeerError
      let pause = Task { [delay = configuration.retryDelay] in
        _ = try? await Task.sleep(for: delay)
      }
      self.pause = pause
      await pause.value
      return nil
    }
  }

  private func makeLink(over transport: any ByteTransport) -> PeerLink {
    let link = PeerLink(
      transport: transport, sessionID: id ?? UUID(), heartbeat: configuration.heartbeat)
    greeting = link
    return link
  }

  private func use(_ link: PeerLink) async {
    let hello = try? JSONEncoder().encode(
      Hello(
        player: me, resuming: opponent == nil ? nil : id,
        games: configuration.games.map(\.game.rawValue), lastFinished: lastFinished))
    try? await link.start(hello: hello ?? Data())

    let (messages, outbox) = AsyncStream<(Envelope.Kind, Data)>.makeStream()
    let sender = Task {
      for await (kind, data) in messages { try? await link.send(kind, payload: data) }
    }
    let peer = Peer(link: link, outbox: outbox)
    defer {
      outbox.finish()
      _ = sender
    }

    for await event in link.events {
      switch event {
      case .ready(let envelope):
        guard !isEnded else { return }
        guard hasSameGames(envelope) else {
          failed(link, with: .versionMismatch(theirs: envelope.protocolVersion))
          await link.close()
          return
        }
        do { try accept(envelope, as: peer) } catch {
          // Before the goodbye, and so not through the outbox.
          if error as? PeerError == .tableFull, let message = encoded(.full, about: UUID()) {
            try? await link.send(.event, payload: message)
          }
          await link.close()
          // The host keeps waiting for the right guest.
          if !isHost { end(with: .unknownSession) }
          stopGreeting(link)
          return
        }
      case .message(let envelope):
        // Nil once this phone has connected again in another way.
        guard let player = seat(of: link) else { continue }
        // Reconnecting starts from a fresh position, which gets past one bad message.
        do { try receive(envelope, from: player) } catch { await link.drop() }
      case .closed(let error): failed(link, with: error)
      }
    }
  }

  private func seat(of link: PeerLink) -> Player? {
    peers.first { $0.value.link === link }?.key
  }

  private func stopGreeting(_ link: PeerLink) {
    guard greeting === link else { return }
    greeting = nil
    changed()
  }

  /// A connection is over. The error is nil if the other phone said goodbye.
  private func failed(_ link: PeerLink, with error: PeerError?) {
    guard !isEnded else { return }
    defer { stopGreeting(link) }
    let isFinal =
      switch error {
      case nil, .versionMismatch, .unknownSession: true
      default: false
      }
    if let player = seat(of: link) {
      guard isFinal else { return lostConnection(to: player) }
      // The others stay together when one guest leaves.
      if isHost, members.count > 2 { remove([player]) } else { end(with: error) }
    } else if greeting === link {
      if isFinal {
        // A stranger must not end a session in which everybody is there.
        let canIgnore = isHost && members.count > 1 && (members.count > 2 || absent.isEmpty)
        if !canIgnore { end(with: error) }
      } else if opponent == nil, !code.isOnline {
        // Before the first hello there is no session to return to. Online, the code that one
        // player has sent to the other is enough to meet again.
        end(with: error)
      }
    }
  }

  private func hasSameGames(_ envelope: Envelope) -> Bool {
    guard let hello = try? JSONDecoder().decode(Hello.self, from: envelope.payload) else {
      return false
    }
    return Set(hello.games) == Set(configuration.games.map(\.game.rawValue))
  }

  /// Gives the other phone a seat. Throws if it does not belong to this session.
  private func accept(_ envelope: Envelope, as peer: Peer) throws {
    let hello = try JSONDecoder().decode(Hello.self, from: envelope.payload)
    let player: Player
    if isHost {
      guard hello.resuming == nil || hello.resuming == id else {
        throw PeerError.unknownSession
      }
      if let index = members.dropFirst().firstIndex(where: { $0.id == hello.player.id }) {
        player = players[index]
        members[index] = hello.player
      } else if members.count < 2 || hasFreeSeats {
        members.append(hello.player)
        player = players[members.count - 1]
        if members.count > 2 { lastFinished = nil }
      } else {
        throw configuration.maxPlayers > 2 ? PeerError.tableFull : .unknownSession
      }
    } else {
      if let host = members.first {
        guard hello.player.id == host.id, envelope.sessionID == id else {
          throw PeerError.unknownSession
        }
        members[0] = hello.player
      } else {
        members = [hello.player, me]
      }
      id = envelope.sessionID
      player = .host
      // The host tells who else is there.
      absent = []
    }
    // A phone can be back before its old connection is known to be lost.
    let old = peers.updateValue(peer, forKey: player)
    if let old { Task { await old.link.drop() } }
    greeting = nil
    if let finished = hello.lastFinished { record(finished) }
    updateStatus()
    save()
    if isHost {
      announceTable()
      if match != nil { announceMatch(to: player) } else { send(.menu, about: UUID(), to: peer) }
    } else {
      match?.connected()
    }
    changed()
  }

  private func startTicking() -> Task<Void, Never> {
    Task { [weak self, interval = configuration.tickInterval] in
      let clock = ContinuousClock()
      var last = clock.now
      while !Task.isCancelled {
        try? await Task.sleep(for: interval)
        let now = clock.now
        guard !Task.isCancelled, let self else { return }
        tick(min(now - last, Self.longestTick))
        last = now
      }
    }
  }

  private func updateStatus() {
    guard !isEnded else { return }
    if isHost { absent = players.filter { $0 != .host && peers[$0] == nil } }
    let isComplete = members.count > 1 && absent.isEmpty && (isHost || peers[.host] != nil)
    let wasConnected = status == .connected
    if isComplete != wasConnected { status = isComplete ? .connected : .waiting }
    if wasConnected, !isComplete { match?.disconnected() }
  }

  private func lostConnection(to player: Player) {
    peers[player] = nil
    updateStatus()
    announceTable()
    changed()
  }

  private func end(with error: PeerError?) {
    guard !isEnded else { return }
    status = .ended(error)
    let links = peers.values.map(\.link) + [greeting].compactMap(\.self)
    Task { for link in links { await link.close() } }
    peers = [:]
    greeting = nil
    configuration.store?.delete()
    configuration.stopConnecting()
    ticker?.cancel()
    attempt?.cancel()
    pause?.cancel()
    changed()
  }

  // MARK: Messages

  /// Tells a guest what is being played, then sends the current position.
  private func announceMatch(to player: Player) {
    guard let match, let peer = peers[player] else { return }
    let start = Start(
      match: match.id, game: match.game, firstPlayer: match.firstPlayer,
      players: match.players.count)
    guard let data = try? JSONEncoder().encode(start) else { return }
    peer.outbox.yield((.start, data))
    match.connected(to: player)
  }

  private func send(_ event: Event, about match: UUID, to peer: Peer? = nil) {
    guard let message = encoded(event, about: match) else { return }
    for peer in peer.map({ [$0] }) ?? Array(peers.values) { peer.outbox.yield((.event, message)) }
  }

  private func encoded(_ event: Event, about match: UUID) -> Data? {
    (try? JSONEncoder().encode(event)).flatMap {
      try? JSONEncoder().encode(GameMessage(match: match, body: $0))
    }
  }

  private func receive(_ envelope: Envelope, from player: Player) throws {
    let decoder = JSONDecoder()
    switch envelope.kind {
    case .roster:
      if isHost {
        receive(try decoder.decode(Suggestion.self, from: envelope.payload), from: player)
      } else {
        try receive(try decoder.decode(Roster.self, from: envelope.payload))
      }
      return
    case .start:
      let start = try decoder.decode(Start.self, from: envelope.payload)
      let definition = try definition(of: start.game)
      guard !isHost, start.players == members.count,
        definition.tableSizes.contains(start.players), players.contains(start.firstPlayer)
      else { throw PeerError.malformedMessage }
      guard start.match != match?.id else { return }
      match = definition.join(
        MatchSetup(
          id: start.match, firstPlayer: start.firstPlayer, players: start.players, me: role),
        channel(for: start.match))
      suggestions = [:]
      return save()
    default: break
    }

    let message = try decoder.decode(GameMessage.self, from: envelope.payload)
    if envelope.kind == .event, let event = try? decoder.decode(Event.self, from: message.body) {
      switch (event, isHost) {
      case (.menu, false):
        match = nil
        save()
      case (.full, false): end(with: .tableFull)
      // A request about an earlier match arrived too late to matter.
      case (.quit, true): if message.match == match?.id { quitMatch() }
      case (.rematch, true): if message.match == match?.id { rematch() }
      default: throw PeerError.malformedMessage
      }
      return
    }
    guard let match, message.match == match.id else { return }
    try match.receive(envelope.kind, message.body, from: player)
  }

  private func save() {
    unsaved = .zero
    guard let store = configuration.store, let id, let opponent, !isEnded else { return }
    let saved = match.map {
      SavedMatch(
        id: $0.id, game: $0.game, firstPlayer: $0.firstPlayer, players: $0.players.count,
        hostState: $0.hostState)
    }
    try? store.save(
      SavedSession(
        id: id, role: role, code: code.text, opponent: opponent,
        members: members.count > 2 ? members : nil, match: saved,
        lastFinished: lastFinished))
  }
}
