import Foundation
import Network

public enum PeerHostEvent: Sendable {
  case ready(port: UInt16)
  case connected(NetworkTransport)
  case failed(PeerError)
}

/// Advertises this phone and accepts guests who know the code.
public final class PeerHost: Sendable {
  public enum Reach: Sendable {
    /// The session ID lets a guest recognise this host when reconnecting.
    case nearby(name: String, session: UUID)
    /// This device only, without Bonjour. For tests, because it needs no permission.
    case localhost
  }

  public let events: AsyncStream<PeerHostEvent>
  private let continuation: AsyncStream<PeerHostEvent>.Continuation
  private let listener: NWListener
  private let queue = DispatchQueue(label: "PeerHost")

  var parameters: NWParameters { listener.parameters }
  var port: NWEndpoint.Port? { listener.port }

  public init(code: PairingCode, reach: Reach) throws {
    let parameters = PeerParameters.secured(by: code)
    if case .localhost = reach {
      parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
    }
    listener = try NWListener(using: parameters)
    if case .nearby(let name, let session) = reach {
      listener.service = NWListener.Service(
        name: name, type: PeerService.bonjourType,
        txtRecord: NWTXTRecord([PeerService.sessionKey: session.uuidString]))
    }
    (events, continuation) = AsyncStream.makeStream()
  }

  public func start() {
    listener.stateUpdateHandler = { [continuation, listener] state in
      switch state {
      case .ready: continuation.yield(.ready(port: listener.port?.rawValue ?? 0))
      case .waiting(let error):
        // Anything else may pass, for example while the network changes.
        if PeerError(error) == .permissionDenied { continuation.yield(.failed(.permissionDenied)) }
      case .failed(let error):
        continuation.yield(.failed(PeerError(error)))
      case .cancelled: continuation.finish()
      default: break
      }
    }
    listener.newConnectionHandler = { [continuation, queue] connection in
      connection.stateUpdateHandler = { state in
        switch state {
        case .ready: continuation.yield(.connected(NetworkTransport(ready: connection)))
        // A guest with the wrong code: the host simply keeps waiting.
        case .failed, .waiting: connection.cancel()
        default: break
        }
      }
      connection.start(queue: queue)
    }
    listener.start(queue: queue)
  }

  /// Stops advertising. Connections already accepted stay open.
  public func stop() {
    listener.cancel()
  }
}
