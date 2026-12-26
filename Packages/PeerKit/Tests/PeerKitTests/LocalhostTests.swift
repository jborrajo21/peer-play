import Foundation
import Network
import Testing

@testable import PeerKit

private let code = PairingCode("123456")!

private func listen(code: PairingCode) async throws -> (PeerHost, NWEndpoint) {
  let host = try PeerHost(code: code, reach: .localhost)
  host.start()
  for await event in host.events {
    switch event {
    case .ready(let port):
      return (host, .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!))
    case .failed(let error): throw error
    case .connected: break
    }
  }
  throw PeerError.disconnected
}

@Suite(.timeLimit(.minutes(1))) struct LocalhostTests {
  @Test("S1-06: the right code connects and a wrong code fails quickly")
  func pairingCode() async throws {
    let (host, endpoint) = try await listen(code: code)
    defer { host.stop() }

    let clock = ContinuousClock()
    let start = clock.now
    await #expect(throws: PeerError.wrongCode) {
      _ = try await PeerConnector.connect(
        to: endpoint, code: PairingCode("654321")!, timeout: .seconds(15))
    }
    #expect(clock.now - start < .seconds(5))

    // The failed attempt must not stop the host from accepting the right code.
    let guest = try await PeerConnector.connect(to: endpoint, code: code, timeout: .seconds(5))
    guest.send(Data("hi".utf8))
    guest.close()
    for await event in host.events {
      guard case .connected(let transport) = event else { continue }
      var received = Data()
      for await event in transport.events {
        if case .received(let data) = event { received += data }
      }
      #expect(received == Data("hi".utf8))
      return
    }
    Issue.record("the host never saw the guest")
  }

  @Test("S1-07: 1,000 pings return in order over TLS, with times reported")
  func pings() async throws {
    let (host, endpoint) = try await listen(code: code)
    defer { host.stop() }
    let guest = PeerLink(
      transport: try await PeerConnector.connect(to: endpoint, code: code, timeout: .seconds(5)),
      sessionID: UUID())
    try await guest.start()
    var hostLink: PeerLink?
    for await event in host.events {
      guard case .connected(let transport) = event else { continue }
      hostLink = PeerLink(transport: transport, sessionID: UUID())
      break
    }
    try await hostLink?.start()

    var events = guest.events.makeAsyncIterator()
    guard case .ready = await events.next() else {
      Issue.record("the guest never became ready")
      return
    }
    let report = try await guest.measurePings(count: 1_000, interval: .milliseconds(1))
    print("Localhost pings: median \(report.median), worst \(report.worst)")
    #expect(report.count == 1_000)
    #expect(report.arrivedInOrder)
    #expect(report.median > .zero && report.median <= report.worst)
    await guest.close()
  }

  @Test func aConnectionNobodyTakesIsClosed() async throws {
    var host: PeerHost? = try await { try await listen(code: code) }().0
    let port = try #require(host?.port)
    let guest = try await PeerConnector.connect(
      to: .hostPort(host: "127.0.0.1", port: port), code: code, timeout: .seconds(5))
    host?.stop()
    host = nil
    var last: TransportEvent?
    for await event in guest.events { last = event }
    #expect(last != nil)
  }

  @Test func aGoodbyeIsReadEvenWhileSending() async throws {
    let (host, endpoint) = try await listen(code: code)
    defer { host.stop() }
    var accepted = host.events.makeAsyncIterator()
    for _ in 0..<20 {
      let guest = PeerLink(
        transport: try await PeerConnector.connect(to: endpoint, code: code, timeout: .seconds(5)),
        sessionID: UUID())
      guard case .connected(let transport) = await accepted.next() else {
        Issue.record("not accepted")
        return
      }
      let link = PeerLink(transport: transport, sessionID: UUID())
      try await link.start()
      try await guest.start()
      let sender = Task {
        while (try? await link.send(.event, payload: Data(count: 2_000))) != nil {
          await Task.yield()
        }
      }
      for await event in guest.events {
        if case .message = event { break }
      }
      await guest.close()
      var last: PeerLinkEvent?
      for await event in link.events { last = event }
      #expect(last == .closed(nil))
      await sender.value
    }
  }

  @Test func connectingToNothingTimesOut() async throws {
    let (host, endpoint) = try await listen(code: code)
    host.stop()
    await #expect(throws: PeerError.self) {
      _ = try await PeerConnector.connect(to: endpoint, code: code, timeout: .milliseconds(300))
    }
  }

  @Test("S1-08: listener, browser and connection use peer-to-peer Wi-Fi without delay")
  func parameters() throws {
    let host = try PeerHost(code: code, reach: .localhost)
    for parameters in [
      host.parameters, PeerBrowser().parameters, PeerConnector.parameters(code: code),
    ] {
      #expect(parameters.includePeerToPeer)
      let tcp = parameters.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options
      #expect(tcp?.noDelay == true)
    }
  }

  @Test func browserListsOnlyNamedServicesInOrder() {
    func service(_ name: String) -> NWEndpoint {
      .service(name: name, type: PeerService.bonjourType, domain: "local.", interface: nil)
    }
    let session = UUID()
    let hosts = PeerBrowser.hosts(in: [
      (service("Bo"), .none), (.hostPort(host: "127.0.0.1", port: 1), .none),
      (service("Ann"), .bonjour(NWTXTRecord(["session": session.uuidString]))),
    ])
    #expect(hosts.map(\.name) == ["Ann", "Bo"])
    #expect(hosts.map(\.session) == [session, nil])
  }

  @Test func deniedPermissionHasItsOwnError() {
    #expect(PeerError(.dns(-65570)) == .permissionDenied)
    #expect(PeerError(.posix(.ENETDOWN)) != .permissionDenied)
    #expect(PeerError(.tls(errSSLPeerBadRecordMac)) == .wrongCode)
    #expect(PeerError(.tls(errSSLClosedAbort)) != .wrongCode)
  }

  @Test func pairingCodesAreSixDigits() {
    #expect(PairingCode("12345") == nil)
    #expect(PairingCode("12345a") == nil)
    #expect(PairingCode("٣٣٣٣٣٣") == nil)
    for _ in 0..<1_000 { #expect(PairingCode(PairingCode.random().digits) != nil) }
    #expect(PairingCode("000001")!.key != PairingCode("000002")!.key)
  }
}
