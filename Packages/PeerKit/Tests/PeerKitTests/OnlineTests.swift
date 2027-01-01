import CryptoKit
import Foundation
import GameCore
import JavaScriptCore
import Network
import Testing

@testable import PeerKit

private let code = OnlineCode("ABCD-EFGH-JKLM")!

private func pair(_ relay: RelayAddress, _ code: OnlineCode) async throws -> (
  any ByteTransport, any ByteTransport
) {
  async let host = RelayConnector.connect(to: relay, code: code, role: .host)
  async let guest = RelayConnector.connect(to: relay, code: code, role: .guest)
  return try await (host, guest)
}

/// The relay for a test: one on this Mac, or the real one that scripts/check-relay.sh runs.
private struct TestRelay {
  private let local: LocalRelay?
  let address: RelayAddress
  /// Its own for each test, because all of them may share one relay.
  let code = OnlineCode.random()

  init() async throws {
    if let text = ProcessInfo.processInfo.environment["PEERPLAY_RELAY"] {
      (local, address) = (nil, try #require(RelayAddress(text)))
    } else {
      let relay = try LocalRelay(recordsMessages: true)
      (local, address) = (relay, try await relay.start())
    }
  }

  var seen: Data? { local?.seen }
  func stop() { local?.stop() }
}

@Suite(.timeLimit(.minutes(1))) struct OnlineCodeTests {
  @Test("S16-01: codes survive how people type them, and wrong ones are refused")
  func typing() {
    #expect(OnlineCode(" abcd efgh–jklm ") == code)
    #expect(code.text == "ABCD-EFGH-JKLM")
    // Too short, too long, letters that look alike, and digits of other scripts.
    for wrong in [
      "", "ABCD-EFGH-JKL", "ABCD-EFGH-JKLMN", "ABCD-EFGH-JKL0", "ABCD-EFGH-JKLI", "١٢٣٤٥٦٧٨٩٢٣٤",
    ] {
      #expect(OnlineCode(wrong) == nil, "\(wrong)")
    }
    for _ in 0..<1_000 {
      let random = OnlineCode.random()
      #expect(OnlineCode(random.text) == random)
      #expect(SessionCode(random.text) == .online(random))
    }
    #expect(Set((0..<1_000).map { _ in OnlineCode.random().text }).count == 1_000)
    #expect(SessionCode("123456") == PairingCode("123456").map(SessionCode.nearby))
    #expect(SessionCode("12345") == nil)
  }

  @Test("S16-01: a code always leads to the same room and key, and another one to others")
  func secrets() {
    let secrets = code.secrets()
    #expect(secrets.room == "3a37a3b00052ff70bc82a51d105e7510")
    #expect(secrets == code.secrets())
    let other = OnlineCode("ABCD-EFGH-JKLN")!.secrets()
    #expect(other.room != secrets.room && other.key != secrets.key)
    // The key cannot be read from the room.
    let key = secrets.key.withUnsafeBytes { $0.map { String($0, radix: 16) }.joined() }
    #expect(!key.contains(secrets.room))
  }

  @Test("S16-06: only real addresses are accepted, and only encrypted ones on the internet")
  func addresses() {
    #expect(RelayAddress("relay.example.com")?.url.absoluteString == "wss://relay.example.com/")
    #expect(RelayAddress("ws://127.0.0.1:99")?.url.absoluteString == "ws://127.0.0.1:99/")
    for wrong in ["", " ", "relay", "ws://relay.example.com", "a.b/c", "user@a.b", "$(RELAY_HOST)"]
    {
      #expect(RelayAddress(wrong) == nil, "\(wrong)")
    }
  }
}

@Suite(.timeLimit(.minutes(1))) struct SealedChannelTests {
  private let key = SymmetricKey(size: .bits256)
  private let first = SealedChannel.greeting()
  private let second = SealedChannel.greeting()

  private func channels() -> (SealedChannel, SealedChannel) {
    (
      SealedChannel(key: key, me: .host, mine: first, theirs: second),
      SealedChannel(key: key, me: .guest, mine: second, theirs: first)
    )
  }

  @Test("S16-03: changed, repeated, missing, swapped and returned messages are refused")
  func attacks() throws {
    let messages = (0..<4).map { Data("message \($0)".utf8) }
    var (host, guest) = channels()
    let sealed = try messages.map { try host.seal($0) }
    #expect(try sealed.map { try guest.open($0) } == messages)

    func isRefused(_ data: Data, after count: Int = 0) throws -> Bool {
      var (_, guest) = channels()
      for index in 0..<count { _ = try guest.open(sealed[index]) }
      return (try? guest.open(data)) == nil
    }
    #expect(try !isRefused(sealed[1], after: 1))
    #expect(try isRefused(sealed[1], after: 2))  // repeated
    #expect(try isRefused(sealed[1]))  // the one before is missing
    for index in sealed[0].indices {
      var changed = sealed[0]
      changed[index] ^= 1
      #expect(try isRefused(changed))
    }
    #expect(try isRefused(Data()) && isRefused(sealed[0].dropLast()))
    // The host's own message, sent back to it.
    var (sameHost, _) = channels()
    #expect(throws: PeerError.malformedMessage) { try sameHost.open(sealed[0]) }
    // A message from an earlier connection.
    var later = SealedChannel(key: key, me: .guest, mine: SealedChannel.greeting(), theirs: first)
    #expect(throws: PeerError.malformedMessage) { try later.open(sealed[0]) }
  }
}

@Suite(.timeLimit(.minutes(1))) struct RelayTests {
  @Test("S16-02: 1,000 messages arrive in order in both directions, and the relay cannot read them")
  func messages() async throws {
    let relay = try await TestRelay()
    defer { relay.stop() }
    let (host, guest) = try await pair(relay.address, relay.code)
    for number in 0..<1_000 {
      host.send(Data("secret host \(number);".utf8))
      guest.send(Data("secret guest \(number);".utf8))
    }
    for (transport, sender) in [(host, "guest"), (guest, "host")] {
      var text = ""
      let expected = (0..<1_000).map { "secret \(sender) \($0);" }.joined()
      for await event in transport.events {
        guard case .received(let data) = event else { break }
        text += String(decoding: data, as: UTF8.self)
        if text.count >= expected.count { break }
      }
      #expect(text == expected)
    }
    if let seen = relay.seen {
      #expect(seen.count > 30_000)
      #expect(seen.range(of: Data("secret".utf8)) == nil)
    }

    // Closing delivers everything that was sent before, and the other phone notices.
    let last = (0..<30).map { Data("last \($0)".utf8) }
    for data in last { host.send(data) }
    host.close()
    var rest: [TransportEvent] = []
    for await event in guest.events { rest.append(event) }
    #expect(rest.dropLast() == last.map { .received($0) }[...])
  }

  @Test("S16-04: a phone that comes back replaces its old connection, whoever is first")
  func comingBack() async throws {
    let relay = try await TestRelay()
    defer { relay.stop() }
    let (address, code) = (relay.address, relay.code)
    let (host, guest) = try await pair(address, code)
    // The guest comes back before the relay noticed that it had gone.
    let again = Task { try await RelayConnector.connect(to: address, code: code, role: .guest) }
    for transport in [host, guest] {
      var events: [TransportEvent] = []
      for await event in transport.events { events.append(event) }
      #expect(events.count == 1)
    }
    let newHost = try await RelayConnector.connect(to: address, code: code, role: .host)
    let newGuest = try await again.value
    newHost.send(Data("hello".utf8))
    for await event in newGuest.events {
      #expect(event == .received(Data("hello".utf8)))
      break
    }
  }

  @Test("S16-03: someone with another code never meets them")
  func otherCode() async throws {
    let relay = try await TestRelay()
    defer { relay.stop() }
    let (address, code) = (relay.address, relay.code)
    let stranger = Task {
      try await RelayConnector.connect(to: address, code: .random(), role: .guest)
    }
    let host = Task { try await RelayConnector.connect(to: address, code: code, role: .host) }
    try await Task.sleep(for: .seconds(1))
    let guest = try await RelayConnector.connect(to: address, code: code, role: .guest)
    _ = try await host.value
    stranger.cancel()
    await #expect(throws: CancellationError.self) { try await stranger.value }
    guest.close()
  }

  @Test("S16-04: a connection stays open while nobody says anything")
  func quiet() async throws {
    let relay = try await TestRelay()
    defer { relay.stop() }
    func connect(_ role: Player) async throws -> any ByteTransport {
      try await RelayConnector.connect(
        to: relay.address, code: relay.code, role: role, pingInterval: .milliseconds(600))
    }
    // First alone, and then together.
    let first = Task { try await connect(.host) }
    try await Task.sleep(for: .seconds(2))
    let guest = try await connect(.guest)
    let host = try await first.value
    try await Task.sleep(for: .seconds(2))
    host.send(Data("still here".utf8))
    guest.send(Data("me too".utf8))
    for (transport, text) in [(guest, "still here"), (host, "me too")] {
      for await event in transport.events {
        #expect(event == .received(Data(text.utf8)))
        break
      }
    }
    host.close()
    guest.close()
  }

  @Test("S16-04: a phone that waits alone notices that its connection is dead")
  func deadWhileWaiting() async throws {
    let relay = try LocalRelay(answersPings: false)
    defer { relay.stop() }
    let address = try await relay.start()
    let clock = ContinuousClock()
    let start = clock.now
    await #expect(throws: PeerError.disconnected) {
      _ = try await RelayConnector.connect(
        to: address, code: code, role: .host, pingInterval: .milliseconds(400))
    }
    #expect(clock.now - start < .seconds(5))
  }

  @Test("S16-06: a relay that cannot be reached is reported quickly")
  func offline() async throws {
    let clock = ContinuousClock()
    let start = clock.now
    await #expect(throws: PeerError.offline) {
      _ = try await RelayConnector.connect(
        to: try #require(RelayAddress("ws://127.0.0.1:1")), code: code, role: .host)
    }
    #expect(clock.now - start < .seconds(5))

    // Something that takes the connection and then says nothing.
    let silent = try NWListener(using: .tcp)
    silent.newConnectionHandler = { $0.start(queue: .global()) }
    let ports = AsyncStream<UInt16> { continuation in
      silent.stateUpdateHandler = { state in
        if case .ready = state, let port = silent.port { continuation.yield(port.rawValue) }
      }
    }
    silent.start(queue: .global())
    defer { silent.cancel() }
    let port = try #require(await ports.first { _ in true })
    await #expect(throws: PeerError.offline) {
      _ = try await RelayConnector.connect(
        to: try #require(RelayAddress("ws://127.0.0.1:\(port)")), code: code, role: .host,
        timeout: .seconds(1))
    }
    #expect(clock.now - start < .seconds(8))
  }

  /// `relay/room.js` runs on the real relay, and `RelayRoom` in the tests.
  @Test("S16-07: the real relay's rules do the same as the ones used in tests")
  func sameRules() throws {
    let file = URL(filePath: #filePath).appending(path: "../../../../../relay/room.js").standardized
    let script = try String(contentsOf: file, encoding: .utf8)
      .replacingOccurrences(of: "export function", with: "function")
    let context = try #require(JSContext())
    context.evaluateScript(script)
    func call(_ name: String, _ members: [RelayRoom<Int>.Member], _ last: Any) throws -> JSValue {
      let sockets = members.map {
        ["role": $0.role.rawValue, "paired": $0.isPaired] as [String: Any]
      }
      let result = context.objectForKeyedSubscript(name).call(withArguments: [sockets, last])
      #expect(context.exception == nil)
      return try #require(result)
    }

    var generator = SplitMix64(seed: 16)
    var room = RelayRoom<Int>()
    var pairs = 0
    for id in 0..<3_000 {
      let before = room.members
      if before.isEmpty || generator.next(below: 3) > 0 {
        let role = generator.next(below: 2) == 0 ? Player.host : .guest
        let plan = try call("join", before, role.rawValue)
        let result = room.join(id, as: role)
        let closed = plan.forProperty("close").toArray() as? [Int]
        let index = Int(plan.forProperty("pair").toInt32())
        #expect(closed?.map { before[$0].id } == result.closed)
        #expect((index < 0 ? nil : before[index].id) == result.partner)
        if result.partner != nil { pairs += 1 }
      } else {
        let index = generator.next(below: before.count)
        let closed = try call("leave", before, index).toArray() as? [Int]
        #expect(closed?.map { before[$0].id } == room.leave(before[index].id))
      }
      #expect(room.members.count <= 2)
      for (index, member) in room.members.enumerated() {
        let other = Int(try call("target", room.members, index).toInt32())
        #expect((other < 0 ? nil : room.members[other].id) == room.partner(of: member.id))
      }
    }
    #expect(pairs > 200)
  }
}

@MainActor private final class Reach {
  var isOnline = false
  var session: Session?
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct OnlineSessionTests {
  private func phone(
    _ role: Player, _ relay: RelayAddress, me: PlayerIdentity, folder: URL, resume: Bool = false
  ) throws -> Session {
    var configuration = Session.Configuration(
      games: [GameDefinition(.checkers, rules: CounterRules.self)],
      store: SessionStore(folder: folder), tallies: TallyStore(folder: folder)
    ) { try await RelayConnector.connect(to: relay, code: code, role: role) }
    configuration.retryDelay = .milliseconds(10)
    configuration.randomFirstPlayer = { _ in .host }
    configuration.randomSeed = { 99 }
    if resume, case .loaded(let saved) = SessionStore(folder: folder).load() {
      return try Session(saved: saved, me: me, configuration: configuration)
    }
    return Session(role: role, code: .online(code), me: me, configuration: configuration)
  }

  @Test("S16-04: a game survives lost connections and a restart, with every move counted once")
  func wholeGame() async throws {
    let relay = try LocalRelay()
    defer { relay.stop() }
    let address = try await relay.start()
    let folders = (0..<2).map { _ in URL.temporaryDirectory.appending(path: UUID().uuidString) }
    let people = ["Ana", "Ben"].map { PlayerIdentity(id: UUID(), name: $0) }
    let host = try phone(.host, address, me: people[0], folder: folders[0])
    var guest = try phone(.guest, address, me: people[1], folder: folders[1])
    host.start()
    guest.start()
    #expect(await eventually { host.status == .connected && guest.status == .connected })
    host.startMatch(of: .checkers)

    var breaks = 0
    var turns = 0
    #expect(
      await eventually(within: .seconds(40)) {
        for session in [host, guest] where session.status == .connected {
          guard let match = session.match as? Match<CounterRules>, let view = match.view,
            match.outcome == nil, view.turn == match.me, !match.isMovePending
          else { continue }
          match.play(.init(add: 1))
          turns += 1
          // Every few moves the connection breaks, right after a move was sent.
          if turns.isMultiple(of: 4) {
            breaks += 1
            relay.disconnectAll()
          }
        }
        return (host.match?.outcome != nil) && (guest.match?.outcome != nil)
      })
    #expect(breaks > 1)
    #expect(host.match?.outcome == guest.match?.outcome)

    // The guest's app is closed and opened again.
    await guest.link?.drop()
    guest = try phone(.guest, address, me: people[1], folder: folders[1], resume: true)
    #expect(guest.code == .online(code))
    guest.start()
    #expect(await eventually { host.status == .connected && guest.status == .connected })
    guest.leave()
    #expect(await eventually { host.status == .ended(nil) })
  }

  @Test("S16-04: two phones that lose each other before the first hello meet again")
  func lostBeforeHello() async throws {
    let relay = try LocalRelay()
    defer { relay.stop() }
    let address = try await relay.start()
    let host = try phone(
      .host, address, me: PlayerIdentity(id: UUID(), name: "Ana"),
      folder: .temporaryDirectory.appending(path: UUID().uuidString))
    host.start()
    // Someone connects, and is gone before saying hello.
    let gone = try await RelayConnector.connect(to: address, code: code, role: .guest)
    gone.close()
    for await _ in gone.events {}
    #expect(host.status == .waiting)

    let guest = try phone(
      .guest, address, me: PlayerIdentity(id: UUID(), name: "Ben"),
      folder: .temporaryDirectory.appending(path: UUID().uuidString))
    guest.start()
    #expect(await eventually { host.status == .connected && guest.status == .connected })
    guest.leave()
  }

  @Test("S16-06: once the phone is online again, it no longer says that it is offline")
  func onlineAgain() async throws {
    let relay = try LocalRelay()
    defer { relay.stop() }
    let address = try await relay.start()
    let nowhere = try #require(RelayAddress("ws://127.0.0.1:1"))
    let state = Reach()
    var configuration = Session.Configuration(games: [], store: nil, tallies: nil) {
      try await RelayConnector.connect(
        to: state.isOnline ? address : nowhere, code: code, role: .host
      ) {
        Task { @MainActor in state.session?.reachedRelay() }
      }
    }
    configuration.retryDelay = .milliseconds(10)
    let session = Session(
      role: .host, code: .online(code), me: PlayerIdentity(id: UUID(), name: "Ana"),
      configuration: configuration)
    state.session = session
    session.start()
    #expect(await eventually { session.lastProblem == .offline })
    state.isOnline = true
    #expect(await eventually { session.lastProblem == nil && session.status == .waiting })
    session.leave()
  }

  @Test("S16-05: only the games without real-time play are played online")
  func games() {
    #expect(
      Set(Game.allCases).subtracting(Game.online) == [
        .airHockey, .pingPong, .tiltMaze, .reactor, .wavelength,
      ])
  }
}
