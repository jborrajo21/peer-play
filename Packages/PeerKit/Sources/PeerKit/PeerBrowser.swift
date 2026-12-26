import Foundation
import Network

public struct NearbyHost: Hashable, Identifiable, Sendable {
  public let name: String
  public let session: UUID?
  let endpoint: NWEndpoint
  public var id: Self { self }
}

public enum PeerBrowserEvent: Sendable {
  case ready
  case found([NearbyHost])
  case failed(PeerError)
}

/// Lists phones nearby that are hosting.
public final class PeerBrowser: Sendable {
  public let events: AsyncStream<PeerBrowserEvent>
  private let continuation: AsyncStream<PeerBrowserEvent>.Continuation
  private let browser: NWBrowser

  var parameters: NWParameters { browser.parameters }

  public init() {
    browser = NWBrowser(
      for: .bonjourWithTXTRecord(type: PeerService.bonjourType, domain: nil),
      using: PeerParameters.browsing())
    (events, continuation) = AsyncStream.makeStream()
  }

  public func start() {
    browser.stateUpdateHandler = { [continuation] state in
      switch state {
      case .ready: continuation.yield(.ready)
      case .waiting(let error):
        // Anything else may pass, for example while the network changes.
        if PeerError(error) == .permissionDenied { continuation.yield(.failed(.permissionDenied)) }
      case .failed(let error):
        continuation.yield(.failed(PeerError(error)))
      case .cancelled: continuation.finish()
      default: break
      }
    }
    browser.browseResultsChangedHandler = { [continuation] results, _ in
      continuation.yield(.found(Self.hosts(in: results.map { ($0.endpoint, $0.metadata) })))
    }
    browser.start(queue: DispatchQueue(label: "PeerBrowser"))
  }

  public func stop() {
    browser.cancel()
  }

  static func hosts(in results: [(NWEndpoint, NWBrowser.Result.Metadata)]) -> [NearbyHost] {
    results.compactMap { endpoint, metadata in
      guard case .service(let name, _, _, _) = endpoint else { return nil }
      var session: UUID?
      if case .bonjour(let record) = metadata {
        session = record[PeerService.sessionKey].flatMap(UUID.init)
      }
      return NearbyHost(name: name, session: session, endpoint: endpoint)
    }
    .sorted { $0.name < $1.name }
  }
}
