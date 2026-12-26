import Foundation
import Network
import os

public enum PeerConnector {
  static func parameters(code: PairingCode) -> NWParameters {
    PeerParameters.secured(by: code)
  }

  public static func connect(
    to host: NearbyHost, code: PairingCode, timeout: Duration = .seconds(15)
  ) async throws -> NetworkTransport {
    try await connect(to: host.endpoint, code: code, timeout: timeout)
  }

  static func connect(
    to endpoint: NWEndpoint, code: PairingCode, timeout: Duration
  ) async throws -> NetworkTransport {
    let connection = NWConnection(to: endpoint, using: parameters(code: code))
    let result = AsyncThrowingStream<NetworkTransport, any Error>.makeStream()
    connection.stateUpdateHandler = { state in
      switch state {
      case .ready:
        result.continuation.yield(NetworkTransport(ready: connection))
        result.continuation.finish()
      case .failed(let error):
        result.continuation.finish(throwing: PeerError(error))
      case .waiting(let error):
        if connection.currentPath?.unsatisfiedReason == .localNetworkDenied {
          result.continuation.finish(throwing: PeerError.permissionDenied)
        } else if PeerError(error) == .wrongCode {
          result.continuation.finish(throwing: PeerError.wrongCode)
        }
      // Otherwise the other phone may still be waking up, so wait for the timeout.
      default: break
      }
    }
    let timer = Task {
      try await Task.sleep(for: timeout)
      result.continuation.finish(throwing: PeerError.timedOut)
    }
    defer { timer.cancel() }
    connection.start(queue: DispatchQueue(label: "PeerConnection"))
    do {
      for try await transport in result.stream { return transport }
      throw CancellationError()
    } catch {
      connection.cancel()
      throw error
    }
  }
}
