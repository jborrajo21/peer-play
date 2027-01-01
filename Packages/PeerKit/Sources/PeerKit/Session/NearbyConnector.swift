import Foundation

/// Waits for guests, one after the other, under the same code. Stays visible to the next one
/// while the last one is being welcomed.
@MainActor
public final class NearbyListener {
  private let code: PairingCode
  private let reach: PeerHost.Reach
  private var host: PeerHost?

  public convenience init(code: PairingCode, name: String, session: UUID) {
    self.init(code: code, reach: .nearby(name: name, session: session))
  }

  /// Goes on with a host that has accepted its first guest. Others may be on their way to it.
  public init(code: PairingCode, name: String, session: UUID, continuing host: PeerHost?) {
    (self.code, reach, self.host) = (code, .nearby(name: name, session: session), host)
  }

  init(code: PairingCode, reach: PeerHost.Reach, continuing host: PeerHost? = nil) {
    (self.code, self.reach, self.host) = (code, reach, host)
  }

  var port: UInt16? { host?.port?.rawValue }

  /// The next guest who knows the code. Cancelling also stops listening.
  public func next() async throws -> any ByteTransport {
    let host = try host ?? PeerHost(code: code, reach: reach)
    if self.host == nil {
      self.host = host
      host.start()
    }
    for await event in host.events {
      switch event {
      case .ready: break
      case .connected(let transport):
        if Task.isCancelled { transport.close() } else { return transport }
      case .failed(let error):
        stop()
        throw error
      }
    }
    stop()
    throw CancellationError()
  }

  public func stop() {
    host?.stop()
    host = nil
  }
}

/// Finds the host of an existing session again.
public enum NearbyConnector {
  public static func join(session: UUID, code: PairingCode) async throws -> any ByteTransport {
    let browser = PeerBrowser()
    browser.start()
    defer { browser.stop() }
    for await event in browser.events {
      switch event {
      case .ready: break
      case .found(let hosts):
        // A relaunched host can appear twice for a while: once as it was, and once as it is.
        // Each attempt picks one at random and gives up soon.
        guard let host = hosts.filter({ $0.session == session }).randomElement() else { continue }
        return try await PeerConnector.connect(to: host, code: code, timeout: .seconds(6))
      case .failed(let error): throw error
      }
    }
    throw CancellationError()
  }
}
