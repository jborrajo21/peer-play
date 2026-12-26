import Foundation
import GameCore
import Testing

@testable import PeerKit

@MainActor @Suite(.timeLimit(.minutes(2))) struct SessionTests {
  let meeting = Meeting()

  private func connectedPhones(first: Player = .host) async throws -> (Phone, Phone) {
    let host = try Phone(.host, at: meeting, first: first)
    let guest = try Phone(.guest, at: meeting)
    host.session.start()
    guest.session.start()
    try await bothConnected(host, guest)
    return (host, guest)
  }

  private func bothConnected(_ host: Phone, _ guest: Phone) async throws {
    guard
      await eventually({
        host.session.status == .connected && guest.session.status == .connected
      })
    else { throw TimedOut() }
  }

  private func startMatch(_ host: Phone, _ guest: Phone) async throws {
    host.session.startMatch(of: .checkers)
    guard await eventually({ guest.match?.view != nil }) else { throw TimedOut() }
  }

  private func finish(_ host: Phone, _ guest: Phone) async {
    async let first: Void = host.playToTheEnd()
    async let second: Void = guest.playToTheEnd()
    _ = await (first, second)
  }

  @Test("S2-01: a complete game finishes with matching views")
  func completeGame() async throws {
    let (host, guest) = try await connectedPhones()
    try await startMatch(host, guest)
    await finish(host, guest)
    #expect(host.match?.outcome != nil)
    #expect(host.match?.outcome == guest.match?.outcome)
    #expect(host.match?.view == guest.match?.view)
  }

  @Test("S2-02: refused guest moves leave the host's state unchanged")
  func refusedMoves() async throws {
    let (host, guest) = try await connectedPhones()
    try await startMatch(host, guest)
    let before = host.match?.rulesState
    guest.match?.play(.init(add: 1))  // out of turn
    #expect(await eventually { guest.match?.rejections == 1 })
    #expect(host.match?.rulesState == before)

    host.match?.play(.init(add: 1))
    #expect(await eventually { guest.match?.view?.turn == .guest })
    let after = host.match?.rulesState
    guest.match?.play(.init(add: 9))  // not allowed
    #expect(await eventually { guest.match?.rejections == 2 })
    #expect(host.match?.rulesState == after)

    // The guest can still make a proper move.
    guest.match?.play(.init(add: 2))
    #expect(await eventually { host.match?.view?.total == 3 })
    #expect(guest.match?.isMovePending == false || host.match?.view?.turn == .host)
  }

  @Test("S2-03: a drop at any message ends in the same state as no drop")
  func dropAnywhere() async throws {
    func play(breakAt index: Int?) async throws -> (CounterRules.State?, connections: Int) {
      let meeting = Meeting()
      meeting.breakAt = index
      let host = try Phone(.host, at: meeting)
      let guest = try Phone(.guest, at: meeting)
      host.session.start()
      guest.session.start()
      // A drop during the first hello ends that phone's attempt to join; players pair again.
      guard
        await eventually(
          within: .seconds(5),
          {
            host.session.status == .connected && guest.session.status == .connected
              || guest.session.status == .ended(.disconnected)
              || host.session.status == .ended(.disconnected)
          })
      else { throw TimedOut() }
      if case .ended = guest.session.status { return (nil, 1) }
      if case .ended = host.session.status { return (nil, 1) }
      host.session.startMatch(of: .checkers)
      if host.match == nil {
        try await bothConnected(host, guest)
        host.session.startMatch(of: .checkers)
      }
      await finish(host, guest)
      #expect(host.match?.view == guest.match?.view, "views differ after a drop at \(index ?? 0)")
      return (host.match?.rulesState, meeting.connections)
    }

    let expected = try await play(breakAt: nil).0
    #expect(expected != nil)
    var reconnected = 0
    for index in 1...30 {
      let (state, connections) = try await play(breakAt: index)
      if index > 2 { #expect(state == expected, "different result after a drop at \(index)") }
      if state != nil, connections == 2 { reconnected += 1 }
    }
    #expect(reconnected >= 15)
  }

  @Test("S2-04: repeated and old sequence numbers are applied once")
  func repeatedMessages() async throws {
    let (left, right) = FakeTransport.pair()
    let link = PeerLink(transport: left, sessionID: UUID())
    try await link.start()
    func frame(_ sequence: Int, _ kind: Envelope.Kind) throws -> Data {
      try Framing.encode(
        Envelope(
          sessionID: UUID(), sequence: sequence, kind: kind, payload: Data([UInt8(sequence)])))
    }
    right.send(try frame(0, .hello))
    for sequence in [1, 1, 2, 1, 2, 3] { right.send(try frame(sequence, .move)) }
    right.send(try frame(4, .bye))
    var received: [Int] = []
    for await event in link.events {
      if case .message(let envelope) = event { received.append(envelope.sequence) }
    }
    #expect(received == [1, 2, 3])
  }

  @Test("S2-05: returning with an unknown session is refused")
  func unknownSession() async throws {
    let (host, guest) = try await connectedPhones()
    try await startMatch(host, guest)
    let before = host.match?.rulesState
    meeting.isBlocked = true
    meeting.drop()
    #expect(await eventually { host.session.status == .waiting })

    // The same player returns, but to a different session.
    let store = guest.store
    guard case .loaded(let saved) = store.load() else {
      Issue.record("the guest saved nothing")
      return
    }
    guest.session.leave()
    let other = SavedSession(
      id: UUID(), role: .guest, code: saved.code, opponent: saved.opponent, match: saved.match)
    try store.save(other)
    let stranger = try Phone(.guest, at: meeting, folder: guest.folder, resume: true)
    stranger.session.start()
    meeting.isBlocked = false
    #expect(await eventually { stranger.session.status == .ended(.unknownSession) })
    #expect(host.session.status == .waiting)
    #expect(host.match?.rulesState == before)
  }

  @Test("S2-06: a host recreated from its file resumes with the same state")
  func hostRelaunch() async throws {
    let hostIdentity = PlayerIdentity(id: UUID(), name: "Host")
    let host = try Phone(.host, at: meeting, me: hostIdentity)
    let guest = try Phone(.guest, at: meeting)
    host.session.start()
    guest.session.start()
    try await bothConnected(host, guest)
    try await startMatch(host, guest)
    host.match?.play(.init(add: 3))
    #expect(await eventually { guest.match?.view?.turn == .guest })
    guest.match?.play(.init(add: 2))
    #expect(await eventually { host.match?.view?.total == 5 })
    let before = host.match?.rulesState

    // The app is killed: nothing more is written, and the connection breaks.
    let copy = host.folder.appendingPathExtension("copy")
    try FileManager.default.copyItem(at: host.folder, to: copy)
    meeting.isBlocked = true
    meeting.drop()
    host.session.leave()
    let relaunched = try Phone(.host, at: meeting, me: hostIdentity, folder: copy, resume: true)
    #expect(relaunched.match?.rulesState == before)
    relaunched.session.start()
    meeting.isBlocked = false
    try await bothConnected(relaunched, guest)
    await finish(relaunched, guest)
    #expect(relaunched.match?.outcome == guest.match?.outcome)
  }

  @Test("S2-07: damaged and older files are discarded")
  func badFiles() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let store = SessionStore(folder: folder)
    #expect(store.load() == .nothing)
    let file = folder.appendingPathComponent("session.json")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for contents in ["", "{", "[]", #"{"format":0,"value":{}}"#, #"{"format":1,"value":{}}"#] {
      try Data(contents.utf8).write(to: file)
      #expect(store.load() == .discarded)
      #expect(store.load() == .nothing)
    }
    let saved = SavedSession(
      id: UUID(), role: .host, code: "123456", opponent: .init(id: UUID(), name: "A"), match: nil)
    try store.save(saved)
    #expect(store.load() == .loaded(saved))
    // The same contents under an older format number are not trusted.
    let old = try String(contentsOf: file, encoding: .utf8)
      .replacingOccurrences(of: #""format":1"#, with: #""format":0"#)
    try Data(old.utf8).write(to: file)
    #expect(store.load() == .discarded)
  }

  @Test("S2-08: time stands still while disconnected")
  func timers() async throws {
    let (host, guest) = try await connectedPhones()
    try await startMatch(host, guest)
    host.session.tick(.seconds(2))
    #expect(host.match?.rulesState?.elapsed == .seconds(2))
    meeting.isBlocked = true
    meeting.drop()
    #expect(await eventually { host.session.status == .waiting })
    host.session.tick(.seconds(5))
    #expect(host.match?.rulesState?.elapsed == .seconds(2))
    meeting.isBlocked = false
    try await bothConnected(host, guest)
    host.session.tick(.seconds(1))
    #expect(host.match?.rulesState?.elapsed == .seconds(3))
  }

  @Test("S2-14: names and IDs are exchanged, and the ID outlives renames and relaunches")
  func identities() async throws {
    let suite = "test.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let first = IdentityStore(defaults: defaults).load(defaultName: "iPhone")
    #expect(first.name == "iPhone")
    let renamed = IdentityStore(defaults: defaults).rename(first, to: "  Ana  ")
    let relaunched = IdentityStore(defaults: defaults).load(defaultName: "iPhone")
    #expect(renamed == relaunched)
    #expect(relaunched == PlayerIdentity(id: first.id, name: "Ana"))
    #expect(IdentityStore(defaults: defaults).rename(relaunched, to: "  ") == relaunched)

    let host = try Phone(.host, at: meeting, me: relaunched)
    let guest = try Phone(.guest, at: meeting)
    host.session.start()
    guest.session.start()
    try await bothConnected(host, guest)
    #expect(guest.session.opponent == relaunched)
    #expect(host.session.opponent?.name == "guest")
  }

  @Test(
    "S2-15: the first player is random, then alternates on rematches", arguments: Player.allCases)
  func firstPlayers(first: Player) async throws {
    let (host, guest) = try await connectedPhones(first: first)
    try await startMatch(host, guest)
    var expected = first
    for round in 1...4 {
      #expect(host.match?.firstPlayer == expected)
      #expect(guest.match?.firstPlayer == expected)
      await finish(host, guest)
      let finished = host.match?.id
      // Either player can ask for the rematch.
      (round.isMultiple(of: 2) ? host : guest).session.rematch()
      #expect(
        await eventually {
          host.match?.id != finished && guest.match?.id == host.match?.id
            && guest.match?.view != nil
        })
      expected = expected.other
    }
    let draws = (0..<200).map { _ in
      Session.Configuration(games: [], store: nil, tallies: nil, connect: { throw TimedOut() })
        .randomFirstPlayer()
    }
    #expect(Set(draws) == Set(Player.allCases))
  }

  @Test("S2-16: a finished match counts once on each phone, and a quit match never")
  func talliesOnce() async throws {
    let (host, guest) = try await connectedPhones()
    try await startMatch(host, guest)
    // A match abandoned by the guest counts for nobody.
    guest.session.quitMatch()
    #expect(await eventually { host.match == nil && guest.match == nil })
    #expect(host.session.tally(in: .checkers) == Tally())

    try await startMatch(host, guest)
    await finish(host, guest)
    let hostWon = host.match?.outcome == .win(.host)
    let won = Tally(wins: 1)
    let lost = Tally(losses: 1)
    func check() {
      #expect(host.session.tally(in: .checkers) == (hostWon ? won : lost))
      #expect(guest.session.tally(in: .checkers) == (hostWon ? lost : won))
    }
    check()

    // Reconnecting sends the finished position again.
    meeting.drop()
    #expect(await eventually { meeting.connections == 2 })
    try await bothConnected(host, guest)
    check()

    // So does relaunching the host.
    let guestID = try #require(host.session.opponent?.id)
    let relaunched = try Phone(.host, at: Meeting(), folder: host.folder, resume: true)
    #expect(relaunched.match?.outcome != nil)
    relaunched.session.start()
    #expect(relaunched.tallies.tally(against: guestID, in: .checkers) == (hostWon ? won : lost))
  }

  @Test("S2-17: tallies are separate per opponent and game, and are kept")
  func separateTallies() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let (ana, bo) = (UUID(), UUID())
    let store = TallyStore(folder: folder)
    try store.record(.win(.host), for: .host, match: UUID(), game: .chess, against: ana)
    try store.record(.win(.guest), for: .host, match: UUID(), game: .chess, against: ana)
    try store.record(.draw, for: .guest, match: UUID(), game: .checkers, against: ana)
    try store.record(.win(.guest), for: .guest, match: UUID(), game: .chess, against: bo)
    try store.record(.teamWin, for: .guest, match: UUID(), game: .reactor, against: bo)
    let reopened = TallyStore(folder: folder)
    #expect(reopened.tally(against: ana, in: .chess) == Tally(wins: 1, losses: 1))
    #expect(reopened.tally(against: ana, in: .checkers) == Tally(draws: 1))
    #expect(reopened.tally(against: bo, in: .chess) == Tally(wins: 1))
    #expect(reopened.tally(against: bo, in: .reactor) == Tally())
  }

  @Test func leavingEndsTheSessionForBoth() async throws {
    let (host, guest) = try await connectedPhones()
    #expect(guest.store.load() != .nothing)
    guest.session.leave()
    #expect(await eventually { host.session.status == .ended(nil) })
    #expect(guest.session.status == .ended(nil))
    #expect(host.store.load() == .nothing && guest.store.load() == .nothing)
  }

  @Test func retryingNowSkipsTheAttemptInProgress() async throws {
    let (host, guest) = try await connectedPhones()
    meeting.isBlocked = true
    meeting.drop()
    #expect(await eventually { host.session.status == .waiting })
    host.session.retryNow()
    meeting.isBlocked = false
    try await bothConnected(host, guest)
  }
}
