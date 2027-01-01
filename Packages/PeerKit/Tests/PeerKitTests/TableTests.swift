import BlackjackRules
import CrazyEightsRules
import DominoesRules
import DotsAndBoxesRules
import Foundation
import GameCore
import LiarsDiceRules
import PokerRules
import PoolRules
import ScopaRules
import Testing
import WavelengthRules

@testable import PeerKit

/// Connects one host with any number of guests, who are told apart by a number.
@MainActor
final class TableMeeting {
  typealias Waiting = CheckedContinuation<any ByteTransport, any Error>
  private var host: Waiting?
  private var guests: [(number: Int, continuation: Waiting)] = []
  private var ends: [Int: FakeTransport] = [:]
  private(set) var connections = 0
  /// Guests who are out of reach.
  var isAway: Set<Int> = [] {
    didSet { meet() }
  }
  var isHostWaiting: Bool { host != nil }

  /// Number 0 is the host.
  func connect(_ number: Int) async throws -> any ByteTransport {
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        if Task.isCancelled { return continuation.resume(throwing: CancellationError()) }
        if number == 0 { host = continuation } else { guests.append((number, continuation)) }
        meet()
      }
    } onCancel: {
      Task { @MainActor in
        if number == 0 {
          self.host?.resume(throwing: CancellationError())
          self.host = nil
        } else if let index = self.guests.firstIndex(where: { $0.number == number }) {
          self.guests.remove(at: index).continuation.resume(throwing: CancellationError())
        }
      }
    }
  }

  func drop(_ number: Int) { ends[number]?.drop() }

  private func meet() {
    guard let host, let index = guests.firstIndex(where: { !isAway.contains($0.number) }) else {
      return
    }
    let guest = guests.remove(at: index)
    self.host = nil
    let (first, second) = FakeTransport.pair()
    ends[guest.number] = second
    connections += 1
    host.resume(returning: first)
    guest.continuation.resume(returning: second)
  }
}

/// A host and its guests, all in this process.
@MainActor
final class RoundTable {
  let meeting = TableMeeting()
  private(set) var sessions: [Session] = []
  private(set) var folders: [URL] = []
  private let definitions: [GameDefinition]

  init(
    _ definitions: [GameDefinition] = [
      GameDefinition(.liarsDice, rules: LiarsDiceRules.self),
      GameDefinition(.checkers, rules: CounterRules.self),
    ]
  ) {
    self.definitions = definitions
  }

  var host: Session { sessions[0] }

  func configuration(_ number: Int, folder: URL) -> Session.Configuration {
    var configuration = Session.Configuration(
      games: definitions, store: SessionStore(folder: folder),
      tallies: TallyStore(folder: folder),
      connect: { [meeting] in try await meeting.connect(number) })
    configuration.maxPlayers = 4
    configuration.retryDelay = .milliseconds(1)
    configuration.tickInterval = .milliseconds(5)
    configuration.randomFirstPlayer = { _ in .host }
    configuration.randomSeed = { 2_026 }
    return configuration
  }

  @discardableResult
  func add() -> Session {
    let number = sessions.count
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let session = Session(
      role: number == 0 ? .host : .guest, code: Phone.code,
      me: PlayerIdentity(id: UUID(), name: "P\(number)"),
      configuration: configuration(number, folder: folder))
    sessions.append(session)
    folders.append(folder)
    session.start()
    return session
  }

  /// Opens a saved session again, as after the app was closed.
  func relaunch(_ number: Int, from folder: URL) throws {
    guard case .loaded(let saved) = SessionStore(folder: folder).load() else { throw TimedOut() }
    let session = try Session(
      saved: saved, me: sessions[number].me,
      configuration: configuration(number, folder: folder))
    sessions[number] = session
    session.start()
  }

  /// A host and guests, who know each other.
  func seat(_ count: Int) async throws {
    for number in 0..<count {
      add()
      if number > 0 { try await everyoneKnows(number + 1) }
    }
  }

  func everyoneKnows(_ count: Int) async throws {
    let everyone = sessions.filter { $0.status != .ended(nil) && $0.status != .ended(.tableFull) }
    try #require(
      await eventually {
        everyone.allSatisfy { $0.status == .connected && $0.members.count == count }
      })
  }

  func leave() { for session in sessions { session.leave() } }
}

/// Plays a match and a rematch at a table of `count`, and breaks a connection in each.
@MainActor
func playAtTable<Rules: GameRules>(
  of count: Int, _ game: Game, _ rules: Rules.Type, dropAfter movesBeforeDrop: Int,
  bot: (Rules.PlayerView, Player, inout SplitMix64) -> Rules.Move?
) async throws -> [Outcome] {
  let table = RoundTable([GameDefinition(game, rules: rules)])
  try await table.seat(count)
  defer { table.leave() }
  func match(_ session: Session) -> Match<Rules>? { session.match as? Match<Rules> }
  table.host.startMatch(of: game)

  var generator = SplitMix64(seed: 5)
  var outcomes: [Outcome] = []
  for round in 1...2 {
    let id = try #require(match(table.host)?.id)
    try #require(
      await eventually {
        table.sessions.allSatisfy { match($0)?.id == id && match($0)?.view != nil }
      })
    #expect(table.sessions.map { match($0)?.me } == Player.table(of: count))
    #expect(match(table.host)?.firstPlayer == Player.table(of: count)[round - 1])
    var moves = 0
    let connections = table.meeting.connections
    let isFinished = await eventually(within: .seconds(60)) {
      for session in table.sessions {
        guard session.status == .connected, let match = match(session), match.outcome == nil,
          !match.isMovePending, let view = match.view,
          let move = bot(view, match.me, &generator)
        else { continue }
        match.play(move)
        moves += 1
        if moves == movesBeforeDrop { table.meeting.drop(round) }
      }
      return table.sessions.allSatisfy { match($0)?.outcome != nil }
    }
    try #require(isFinished, "round \(round) of \(count) players did not finish")
    #expect(table.meeting.connections == connections + 1)
    let outcome = try #require(match(table.host)?.outcome)
    #expect(table.sessions.allSatisfy { match($0)?.outcome == outcome })
    outcomes.append(outcome)
    // Anyone can ask for another game.
    if round == 1 {
      table.sessions[count - 1].rematch()
      try #require(await eventually { match(table.host)?.id != id })
    }
  }
  return outcomes
}

@MainActor @Suite(.timeLimit(.minutes(2))) struct TableTests {
  let table = RoundTable()

  @Test("S26-03: up to four join with the same code, and a fifth is told that the table is full")
  func joining() async throws {
    try await table.seat(4)
    defer { table.leave() }
    for (number, session) in table.sessions.enumerated() {
      #expect(session.role == Player.allCases[number])
      #expect(session.members.map(\.name) == ["P0", "P1", "P2", "P3"])
      #expect(session.name(of: .third) == "P2")
    }
    #expect(!table.host.hasFreeSeats)
    let fifth = table.add()
    #expect(await eventually { fifth.status == .ended(.tableFull) })
    try await table.everyoneKnows(4)

    // Somebody leaves, but during a match nobody else can come.
    table.sessions[3].leave()
    try await table.everyoneKnows(3)
    table.host.startMatch(of: .liarsDice)
    let match = table.host.match?.id
    let late = table.add()
    #expect(await eventually { late.status == .ended(.tableFull) })
    #expect(table.host.match?.id == match && table.host.status == .connected)
    table.host.quitMatch()
    let fourth = table.add()
    try await table.everyoneKnows(4)
    #expect(fourth.role == .fourth)
  }

  @Test("S26-03: the host goes on listening while it welcomes a guest")
  func listensWhileWelcoming() async throws {
    var configuration = Session.Configuration(
      games: [GameDefinition(.liarsDice, rules: LiarsDiceRules.self)], store: nil, tallies: nil,
      connect: { [table] in try await table.meeting.connect(0) })
    configuration.maxPlayers = 4
    var stops = 0
    configuration.stopConnecting = { stops += 1 }
    let host = Session(
      role: .host, code: Phone.code, me: PlayerIdentity(id: UUID(), name: "Host"),
      configuration: configuration)
    host.start()
    // This one never says who it is.
    let silent = try await table.meeting.connect(1)
    #expect(await eventually { !table.meeting.isHostWaiting })
    try await Task.sleep(for: .milliseconds(100))
    #expect(stops == 0)
    silent.close()
    host.leave()
    #expect(stops == 1)
  }

  @Test("S26-03: a guest who comes too late is refused and the others play on")
  func tooLate() async throws {
    try await table.seat(3)
    defer { table.leave() }
    table.host.startMatch(of: .liarsDice)
    // While someone is missing, the host listens, and a stranger could take the place.
    table.meeting.isAway = [1]
    table.meeting.drop(1)
    #expect(await eventually { table.host.status == .waiting })
    let late = table.add()
    #expect(await eventually { late.status == .ended(.tableFull) })
    table.meeting.isAway = []
    try await table.everyoneKnows(3)
    #expect(table.host.match?.outcome == nil && table.host.match != nil)
  }

  @Test(
    "S26-04: a match and a rematch finish at a table of 3 and 4 over links that break",
    arguments: [3, 4])
  func liarsDice(count: Int) async throws {
    let outcomes = try await playAtTable(
      of: count, .liarsDice, LiarsDiceRules.self, dropAfter: 12
    ) { view, me, _ in
      if view.reveal != nil {
        return view.isReady || view.myDice.isEmpty ? nil : .nextRound
      }
      guard view.turn == me else { return nil }
      guard let bid = view.bid else { return .bid(.init(count: 1, face: 3)) }
      if bid.count * 2 > view.totalDice || bid.count == view.totalDice { return .callLiar }
      return .bid(.init(count: bid.count + 1, face: bid.face))
    }
    #expect(outcomes.count == 2)
  }

  @Test("S26-05: everyone waits for one who is missing, who gets the same seat back")
  func waiting() async throws {
    try await table.seat(4)
    defer { table.leave() }
    table.host.startMatch(of: .liarsDice)
    let id = try #require(table.host.match?.id)
    #expect(await eventually { table.sessions.allSatisfy { $0.match?.id == id } })
    table.meeting.isAway = [2]
    table.meeting.drop(2)
    #expect(await eventually { table.sessions.allSatisfy { $0.status == .waiting } })
    for number in [0, 1, 3] { #expect(table.sessions[number].absent == [.third]) }

    // That phone is started again meanwhile.
    let copy = table.folders[2].appendingPathExtension("copy")
    try FileManager.default.copyItem(at: table.folders[2], to: copy)
    table.sessions[2].leave()
    try table.relaunch(2, from: copy)
    #expect(table.sessions[2].role == .third)
    table.meeting.isAway = []
    try await table.everyoneKnows(4)
    #expect(table.sessions.allSatisfy { $0.match?.id == id })
    let match = table.sessions[2].match as? Match<LiarsDiceRules>
    #expect(await eventually { match?.view?.myDice.count == 5 })
    #expect(match?.me == .third)
  }

  @Test("S26-05: a host that was closed finds all its guests again")
  func hostRelaunch() async throws {
    try await table.seat(3)
    defer { table.leave() }
    table.host.startMatch(of: .liarsDice)
    let before = try #require((table.host.match as? Match<LiarsDiceRules>)?.rulesState)
    let copy = table.folders[0].appendingPathExtension("copy")
    try FileManager.default.copyItem(at: table.folders[0], to: copy)
    table.meeting.isAway = [1, 2]
    table.meeting.drop(1)
    table.meeting.drop(2)
    #expect(await eventually { table.sessions.allSatisfy { $0.status == .waiting } })
    table.host.leave()
    try table.relaunch(0, from: copy)
    table.meeting.isAway = []
    try await table.everyoneKnows(3)
    #expect((table.host.match as? Match<LiarsDiceRules>)?.rulesState == before)
    #expect(table.host.players == [.host, .guest, .third])
  }

  @Test("S26-06: when a guest leaves, the match ends and the others stay together")
  func leaving() async throws {
    try await table.seat(4)
    defer { table.leave() }
    table.host.startMatch(of: .liarsDice)
    #expect(await eventually { table.sessions.allSatisfy { $0.match != nil } })
    table.sessions[1].leave()
    try await table.everyoneKnows(3)
    let rest = [0, 2, 3].map { table.sessions[$0] }
    #expect(await eventually { rest.allSatisfy { $0.match == nil } })
    #expect(rest.map(\.role) == [.host, .guest, .third])
    #expect(rest.allSatisfy { $0.departed?.name == "P1" })
    table.host.dismissDeparture()
    #expect(table.host.departed == nil)

    // They can play again at once, in their new seats.
    table.host.startMatch(of: .liarsDice)
    #expect(await eventually { rest.allSatisfy { $0.match?.players.count == 3 } })
    let matches = rest.compactMap { $0.match as? Match<LiarsDiceRules> }
    #expect(await eventually { matches.allSatisfy { $0.view != nil } })
    #expect(matches.map(\.me) == [.host, .guest, .third])

    // Without a host, nobody can go on.
    table.host.leave()
    #expect(await eventually { rest.allSatisfy { $0.status == .ended(nil) } })
  }

  @Test("S26-06: the host can go on without someone who is missing, who may come back later")
  func goingOn() async throws {
    try await table.seat(3)
    defer { table.leave() }
    table.host.startMatch(of: .liarsDice)
    #expect(!table.host.canGoOnWithoutAbsent)
    table.meeting.isAway = [1]
    table.meeting.drop(1)
    #expect(await eventually { table.sessions[2].status == .waiting })
    #expect(table.host.canGoOnWithoutAbsent && !table.sessions[2].canGoOnWithoutAbsent)
    table.host.goOnWithoutAbsent()
    #expect(
      await eventually {
        table.sessions[2].status == .connected && table.sessions[2].role == .guest
      }
    )
    #expect(table.host.status == .connected && table.host.match == nil)
    table.meeting.isAway = []
    try await table.everyoneKnows(3)
    #expect(table.sessions[1].role == .third && table.sessions[1].match == nil)

    // With only one guest there is nobody to go on with.
    table.sessions[2].leave()
    try await table.everyoneKnows(2)
    table.meeting.isAway = [1]
    table.meeting.drop(1)
    #expect(await eventually { table.host.status == .waiting })
    #expect(!table.host.canGoOnWithoutAbsent)
  }

  @Test("S26-07: only games for as many players start, and results are kept between two only")
  func gamesForTheTable() async throws {
    try await table.seat(3)
    defer { table.leave() }
    #expect(table.host.canPlay(.liarsDice) && !table.host.canPlay(.checkers))
    table.host.startMatch(of: .checkers)
    #expect(table.host.match == nil)
    #expect(table.host.tally(in: .liarsDice) == Tally())
    table.sessions[2].leave()
    try await table.everyoneKnows(2)
    #expect(table.host.canPlay(.checkers))
  }

  @Test("S26-07: a result is kept by the two who played, and not by others at the table")
  func results() async throws {
    try await table.seat(2)
    defer { table.leave() }
    func finish(_ count: Int) async throws {
      table.host.startMatch(of: .liarsDice)
      func match(_ session: Session) -> Match<LiarsDiceRules>? {
        session.match as? Match<LiarsDiceRules>
      }
      #expect(
        await eventually(within: .seconds(30)) {
          for session in table.sessions {
            guard let match = match(session), match.outcome == nil, !match.isMovePending,
              let view = match.view
            else { continue }
            if view.reveal != nil {
              if !view.isReady, !view.myDice.isEmpty { match.play(.nextRound) }
            } else if view.turn == match.me {
              match.play(view.bid == nil ? .bid(.init(count: 1, face: 3)) : .callLiar)
            }
          }
          return table.sessions.allSatisfy { match($0)?.outcome != nil }
        })
      table.host.quitMatch()
      #expect(await eventually { table.sessions.allSatisfy { $0.match == nil } })
    }
    func games(_ number: Int, against other: Int) -> Int {
      let tally = TallyStore(folder: table.folders[number])
        .tally(against: table.sessions[other].me.id, in: .liarsDice)
      return tally.wins + tally.losses + tally.draws
    }
    try await finish(2)
    #expect(games(0, against: 1) == 1 && games(1, against: 0) == 1)
    // The host's hello still carries that result, for a guest who missed it.
    table.add()
    try await table.everyoneKnows(3)
    #expect(games(2, against: 0) == 0)
    try await finish(3)
    #expect(games(0, against: 1) == 1 && games(0, against: 2) == 0)
    #expect(games(1, against: 0) == 1 && games(2, against: 0) == 0)
  }

  @Test("S26-08: everyone sees what a guest suggests, until it is taken back or a match starts")
  func suggesting() async throws {
    try await table.seat(3)
    defer { table.leave() }
    table.host.suggest(.liarsDice)
    #expect(table.host.suggestions.isEmpty)
    table.sessions[1].suggest(.liarsDice)
    table.sessions[2].suggest(.liarsDice)
    #expect(
      await eventually {
        table.sessions.allSatisfy {
          $0.suggestions == [.guest: .liarsDice, .third: .liarsDice]
        }
      })
    table.sessions[1].suggest(nil)
    #expect(
      await eventually {
        table.sessions.allSatisfy { $0.suggestions == [.third: .liarsDice] }
      })
    // It moves along when the seats change.
    table.sessions[1].leave()
    try await table.everyoneKnows(2)
    #expect(table.host.suggestions == [.guest: .liarsDice])
    table.host.startMatch(of: .liarsDice)
    #expect(
      await eventually {
        table.sessions[2].match != nil && table.sessions[2].suggestions.isEmpty
      })
    #expect(table.host.suggestions.isEmpty)
  }

  @Test("S26-03: the real listener accepts several guests, one after the other")
  func listener() async throws {
    let code = PairingCode("123456")!
    let listener = NearbyListener(code: code, reach: .localhost)
    let first = Task { try await listener.next() }
    #expect(await eventually { (listener.port ?? 0) != 0 })
    let port = try #require(listener.port)
    var guests: [NetworkTransport] = []
    for _ in 0..<3 {
      guests.append(
        try await PeerConnector.connect(
          to: .hostPort(host: "127.0.0.1", port: .init(rawValue: port)!), code: code,
          timeout: .seconds(5)))
    }
    var accepted = [try await first.value]
    for _ in 0..<2 { accepted.append(try await listener.next()) }
    for guest in guests { guest.send(Data("hi".utf8)) }
    for transport in accepted {
      for await event in transport.events {
        #expect(event == .received(Data("hi".utf8)))
        break
      }
    }
    // Cancelling stops it, and it can start again.
    let last = Task { try await listener.next() }
    try await Task.sleep(for: .milliseconds(50))
    last.cancel()
    await #expect(throws: CancellationError.self) { _ = try await last.value }
    #expect(listener.port == nil)
  }

  @Test("S27-04: a match and a rematch of Scopa finish at a table", arguments: [3, 4])
  func scopa(count: Int) async throws {
    let outcomes = try await playAtTable(of: count, .scopa, ScopaRules.self, dropAfter: 20) {
      view, me, _ in
      if view.result != nil { return view.isReady ? nil : .nextRound }
      return view.round > 0 && view.turn == me ? view.plays.first : nil
    }
    #expect(outcomes.count == 2)
  }

  @Test("S28-03: a match and a rematch of Crazy Eights finish at a table", arguments: [3, 4])
  func crazyEights(count: Int) async throws {
    let outcomes = try await playAtTable(
      of: count, .crazyEights, CrazyEightsRules.self, dropAfter: 12
    ) { view, me, generator in
      guard view.turn == me else { return nil }
      let playable = view.myHand.filter {
        CrazyEightsRules.isPlayable($0, on: view.topCard, suit: view.suit)
      }
      if let card = playable.first {
        let suit = card.rank == .eight ? Suit.allCases[generator.next(below: 4)] : nil
        return .play(card, suit: suit)
      }
      return view.canDraw ? .draw : view.canPass ? .pass : nil
    }
    #expect(outcomes.count == 2)
  }

  @Test("S29-03: a match and a rematch of Blackjack finish at a table", arguments: [3, 4])
  func blackjack(count: Int) async throws {
    let outcomes = try await playAtTable(
      of: count, .blackjack, BlackjackRules.self, dropAfter: 12
    ) { view, _, generator in
      if view.result != nil { return view.isReady ? nil : .nextRound }
      guard view.round > 0, !view.isDone else { return nil }
      return view.canHit && generator.chance(0.4) ? .hit : .stand
    }
    #expect(outcomes.count == 2)
  }

  @Test("S30-04: a match and a rematch of Dominoes finish at a table", arguments: [3, 4])
  func dominoes(count: Int) async throws {
    let outcomes = try await playAtTable(
      of: count, .dominoes, DominoesRules.self, dropAfter: 12
    ) { view, me, generator in
      if view.result != nil { return view.isReady ? nil : .nextRound }
      guard view.round > 0, view.turn == me else { return nil }
      return generator.pick(view.plays) ?? (view.pileCount > 0 ? .draw : .pass)
    }
    #expect(outcomes.count == 2)
  }

  @Test("S31-05: a match and a rematch of Poker finish at a table", arguments: [3, 4])
  func poker(count: Int) async throws {
    let outcomes = try await playAtTable(of: count, .poker, PokerRules.self, dropAfter: 12) {
      view, me, generator in
      if view.result != nil { return view.isReady ? nil : .nextHand }
      guard view.turn == me else { return nil }
      // Small bets at first, so that both matches last for many hands.
      if let limits = view.raiseLimits, generator.chance(0.3) {
        return .raise(to: view.handNumber < 8 ? limits.lowerBound : limits.upperBound)
      }
      return view.toCall > 0 ? .call : .check
    }
    #expect(outcomes.count == 2)
  }

  @Test("S32-03: a match and a rematch of Wavelength finish at a table", arguments: [3, 4])
  func wavelength(count: Int) async throws {
    let outcomes = try await playAtTable(
      of: count, .wavelength, WavelengthRules.self, dropAfter: 9
    ) { view, me, generator in
      if view.guess != nil { return view.isReady ? nil : .nextRound }
      if view.guide == me { return generator.pick(view.choices).map { .choose($0) } }
      guard view.guesser == me, view.scale != nil else { return nil }
      return .guess(Place(generator.next(below: 101)))
    }
    #expect(outcomes.count == 2)
  }

  @Test("S33-04: a match and a rematch of Dots and Boxes finish at a table", arguments: [3, 4])
  func dotsAndBoxes(count: Int) async throws {
    let outcomes = try await playAtTable(
      of: count, .dotsAndBoxes, DotsAndBoxesRules.self, dropAfter: 20
    ) { view, me, generator in
      let free = view.grid.lines.filter { !view.lines.contains($0) }
      return view.turn == me ? generator.pick(free).map { .init(line: $0) } : nil
    }
    #expect(outcomes.count == 2)
  }

  /// Real time has to pass during each shot, so all try to end it quickly by pocketing the 8.
  @Test("S34-03: a match and a rematch of Pool finish between two pairs", .timeLimit(.minutes(3)))
  func pool() async throws {
    let outcomes = try await playAtTable(of: 4, .pool, PoolRules.self, dropAfter: 2) {
      view, me, generator in
      guard view.turn == me, !view.isRolling else { return nil }
      if view.isBreak { return .shoot(.init(angle: -.pi / 2, power: 0.6), cueBall: nil) }
      var shots: [PoolTable.Shot] = []
      for _ in 0..<300 {
        shots.append(.init(angle: generator.fraction() * 6.28, power: generator.fraction()))
      }
      let quick = shots.first { PoolTable.run($0, on: view.balls).pocketed.contains(8) }
      return .shoot(quick ?? .init(angle: 0, power: 0), cueBall: nil)
    }
    #expect(outcomes.count == 2)
  }
}
