import Foundation
import Testing

@testable import PeerKit

/// Collects events until the link closes.
private func allEvents(of link: PeerLink) async -> [PeerLinkEvent] {
  var events: [PeerLinkEvent] = []
  for await event in link.events { events.append(event) }
  return events
}

private func frame(_ body: String) -> Data {
  Data(withUnsafeBytes(of: UInt32(body.utf8.count).bigEndian, Array.init)) + Data(body.utf8)
}

@Suite(.timeLimit(.minutes(1))) struct PeerLinkTests {
  @Test func linksExchangeHellosThenMessages() async throws {
    let (left, right) = FakeTransport.pair(delay: { .milliseconds(1) })
    let host = PeerLink(transport: left, sessionID: UUID())
    let guest = PeerLink(transport: right, sessionID: UUID())
    try await host.start(hello: Data("host".utf8))
    try await guest.start(hello: Data("guest".utf8))

    var events = host.events.makeAsyncIterator()
    guard case .ready(let hello) = await events.next() else {
      Issue.record("expected ready")
      return
    }
    #expect(hello.payload == Data("guest".utf8))

    try await guest.send(.move, payload: Data([1]))
    try await guest.send(.move, payload: Data([2]))
    await guest.close()
    var payloads: [Data] = []
    while let event = await events.next() {
      if case .message(let envelope) = event { payloads.append(envelope.payload) }
      if case .closed(let error) = event { #expect(error == nil) }
    }
    #expect(payloads == [Data([1]), Data([2])])
    await #expect(throws: PeerError.disconnected) { try await guest.send(.move) }
  }

  @Test("S1-03: a length above the limit closes the connection before the body arrives")
  func oversizedFrame() async throws {
    let (left, right) = FakeTransport.pair()
    let link = PeerLink(transport: left, sessionID: UUID())
    try await link.start()
    right.send(Data([0x7F, 0xFF, 0xFF, 0xFF]))
    #expect(await allEvents(of: link) == [.closed(.messageTooLarge(0x7FFF_FFFF))])
    // The other side sees the hello and then the close.
    var last: TransportEvent?
    for await event in right.events { last = event }
    #expect(last == .closed(nil))
  }

  @Test(
    "S1-04: malformed messages close the connection with a typed error",
    arguments: [
      "", "not json", "[1]", "{}",
      #"{"protocolVersion":\#(Envelope.currentVersion),"kind":"nonsense"}"#,
    ])
  func malformed(body: String) async throws {
    let (left, right) = FakeTransport.pair()
    let link = PeerLink(transport: left, sessionID: UUID())
    try await link.start()
    right.send(frame(body))
    #expect(await allEvents(of: link) == [.closed(.malformedMessage)])
  }

  @Test("S1-05: both sides report a version mismatch")
  func versionMismatch() async throws {
    let (left, right) = FakeTransport.pair()
    let old = PeerLink(transport: left, sessionID: UUID(), version: 1)
    let new = PeerLink(transport: right, sessionID: UUID(), version: 2)
    try await old.start()
    try await new.start()
    #expect(await allEvents(of: old) == [.closed(.versionMismatch(theirs: 2))])
    #expect(await allEvents(of: new) == [.closed(.versionMismatch(theirs: 1))])
  }

  @Test func aSecondHelloOrAMissingHelloIsMalformed() async throws {
    let (left, right) = FakeTransport.pair()
    let link = PeerLink(transport: left, sessionID: UUID())
    try await link.start()
    right.send(try Framing.encode(Envelope(sessionID: UUID(), sequence: 0, kind: .move)))
    #expect(await allEvents(of: link) == [.closed(.malformedMessage)])
  }

  @Test func silenceAfterTheHelloIsADisconnect() async throws {
    let (left, right) = FakeTransport.pair()
    let link = PeerLink(transport: left, sessionID: UUID(), heartbeat: .milliseconds(20))
    try await link.start()
    right.send(try Framing.encode(Envelope(sessionID: UUID(), sequence: 0, kind: .hello)))
    #expect(await allEvents(of: link).last == .closed(.disconnected))
  }

  @Test func heartbeatsKeepAQuietConnectionOpen() async throws {
    let (left, right) = FakeTransport.pair()
    let host = PeerLink(transport: left, sessionID: UUID(), heartbeat: .milliseconds(200))
    let guest = PeerLink(transport: right, sessionID: UUID(), heartbeat: .milliseconds(200))
    try await host.start()
    try await guest.start()
    // Twelve heartbeats. Shorter ones fail when other tests keep every core busy for a moment.
    try await Task.sleep(for: .milliseconds(2_400))
    try await host.send(.event)
    await host.close()
    #expect(await allEvents(of: guest).last == .closed(nil))
  }

  @Test func aPhoneThatNeverSaysHelloTimesOut() async throws {
    let (left, _right) = FakeTransport.pair()
    let link = PeerLink(transport: left, sessionID: UUID())
    try await link.start(timeout: .milliseconds(50))
    #expect(await allEvents(of: link) == [.closed(.timedOut)])
    _right.close()
  }

  @Test func droppingTheConnectionIsReportedAsDisconnected() async throws {
    let (left, right) = FakeTransport.pair()
    let link = PeerLink(transport: left, sessionID: UUID())
    try await link.start()
    right.drop()
    #expect(await allEvents(of: link) == [.closed(.disconnected)])
  }
}
