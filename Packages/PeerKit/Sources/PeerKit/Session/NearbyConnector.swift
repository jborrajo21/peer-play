import Foundation

/// Finds the other phone of an existing session again.
public enum NearbyConnector {
  public static func host(
    code: PairingCode, name: String, session: UUID
  ) async throws -> any ByteTransport {
    let host = try PeerHost(code: code, reach: .nearby(name: name, session: session))
    host.start()
    defer { host.stop() }
    for await event in host.events {
      switch event {
      case .ready: break
      case .connected(let transport): return transport
      case .failed(let error): throw error
      }
    }
    throw CancellationError()
  }

  public static func join(session: UUID, code: PairingCode) async throws -> any ByteTransport {
    let browser = PeerBrowser()
    browser.start()
    defer { browser.stop() }
    for await event in browser.events {
      switch event {
      case .ready: break
      case .found(let hosts):
        guard let host = hosts.first(where: { $0.session == session }) else { continue }
        return try await PeerConnector.connect(to: host, code: code)
      case .failed(let error): throw error
      }
    }
    throw CancellationError()
  }
}
