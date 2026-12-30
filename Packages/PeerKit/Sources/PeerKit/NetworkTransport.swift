import Foundation
import Network
import os

/// A connection to another phone over peer-to-peer Wi-Fi.
public final class NetworkTransport: ByteTransport {
  public let events: AsyncStream<TransportEvent>
  private let continuation: AsyncStream<TransportEvent>.Continuation
  private let connection: NWConnection
  private let isFinished = OSAllocatedUnfairLock(initialState: false)
  private let isClosing = OSAllocatedUnfairLock(initialState: false)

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

  /// A connection that nobody took must not leave the other phone waiting.
  deinit {
    if !isClosing.withLock({ $0 }) { connection.cancel() }
  }

  public func send(_ data: Data) {
    connection.send(
      content: data,
      completion: .contentProcessed { [weak self] error in
        guard let self, let error else { return }
        // The other phone may have said goodbye first. Leave time to read it.
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { [weak self] in
          self?.finish(with: PeerError(error))
        }
      })
  }

  public func close() {
    let connection = connection
    isClosing.withLock { $0 = true }
    connection.send(
      content: nil, contentContext: .finalMessage, isComplete: true, completion: .idempotent)
    // Closing with unread data would destroy what was just sent, before the other phone reads
    // it. So read on until that phone has closed its side too.
    Self.drain(connection)
    // If it has gone, that may never happen.
    DispatchQueue.global().asyncAfter(deadline: .now() + 2) { connection.cancel() }
  }

  private static func drain(_ connection: NWConnection) {
    connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) {
      _, _, isComplete, error in
      if isComplete || error != nil { connection.cancel() } else { drain(connection) }
    }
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
