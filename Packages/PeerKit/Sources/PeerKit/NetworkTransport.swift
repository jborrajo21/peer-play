import Foundation
import Network
import os

/// A connection to another phone over peer-to-peer Wi-Fi.
public final class NetworkTransport: ByteTransport {
  public let events: AsyncStream<TransportEvent>
  private let continuation: AsyncStream<TransportEvent>.Continuation
  private let connection: NWConnection
  private let isFinished = OSAllocatedUnfairLock(initialState: false)

  /// Takes over a connection that is already in the ready state.
  init(ready connection: NWConnection) {
    self.connection = connection
    (events, continuation) = AsyncStream.makeStream()
    connection.stateUpdateHandler = { [weak self] state in
      switch state {
      case .failed(let error): self?.finish(with: PeerError(error))
      case .cancelled: self?.finish(with: nil)
      default: break
      }
    }
    receive()
  }

  public func send(_ data: Data) {
    connection.send(
      content: data,
      completion: .contentProcessed { [weak self] error in
        if let error { self?.finish(with: PeerError(error)) }
      })
  }

  public func close() {
    let connection = connection
    connection.send(
      content: nil, contentContext: .finalMessage, isComplete: true,
      completion: .contentProcessed { _ in connection.cancel() })
    // If the other phone has gone, the send above may never complete.
    DispatchQueue.global().asyncAfter(deadline: .now() + 2) { connection.cancel() }
  }

  private func receive() {
    connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) {
      [weak self] data, _, isComplete, error in
      guard let self else { return }
      if let data, !data.isEmpty { continuation.yield(.received(data)) }
      if let error {
        finish(with: PeerError(error))
      } else if isComplete {
        finish(with: nil)
      } else {
        receive()
      }
    }
  }

  private func finish(with error: PeerError?) {
    let isFirst = isFinished.withLock { finished in
      defer { finished = true }
      return !finished
    }
    guard isFirst else { return }
    continuation.yield(.closed(error))
    continuation.finish()
    connection.cancel()
  }
}
