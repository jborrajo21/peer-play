import Foundation
import os

/// An in-memory connection, so both players can run in one process.
public final class FakeTransport: ByteTransport {
  private struct State {
    var peer: FakeTransport?
    var isClosed = false
    var lastDelivery: Task<Void, Never>?
    var lastArrival = ContinuousClock.now
  }

  public let events: AsyncStream<TransportEvent>
  private let continuation: AsyncStream<TransportEvent>.Continuation
  private let delay: @Sendable () -> Duration
  private let state = OSAllocatedUnfairLock(initialState: State())

  private init(delay: @escaping @Sendable () -> Duration) {
    (events, continuation) = AsyncStream.makeStream()
    self.delay = delay
  }

  /// Two connected ends. `delay` is asked once per delivery. Several can be on their way at the
  /// same time, and they always arrive in order.
  public static func pair(
    delay: @escaping @Sendable () -> Duration = { .zero }
  ) -> (FakeTransport, FakeTransport) {
    let first = FakeTransport(delay: delay)
    let second = FakeTransport(delay: delay)
    first.state.withLock { $0.peer = second }
    second.state.withLock { $0.peer = first }
    return (first, second)
  }

  public func send(_ data: Data) {
    deliver(.received(data))
  }

  public func close() {
    deliver(.closed(nil))
    finish(with: nil)
  }

  /// Breaks the connection at once, losing anything still on its way.
  public func drop() {
    let peer = state.withLock { $0.peer }
    finish(with: .disconnected)
    peer?.finish(with: .disconnected)
  }

  private func deliver(_ event: TransportEvent) {
    let wait = delay()
    state.withLock { state in
      guard !state.isClosed, let peer = state.peer else { return }
      let previous = state.lastDelivery
      let arrival = max(state.lastArrival, .now + wait)
      state.lastArrival = arrival
      state.lastDelivery = Task {
        await previous?.value
        if wait > .zero { try? await Task.sleep(until: arrival, clock: .continuous) }
        peer.receive(event)
      }
    }
  }

  private func receive(_ event: TransportEvent) {
    switch event {
    case .received:
      state.withLock { state in
        if !state.isClosed { continuation.yield(event) }
      }
    case .closed(let error):
      finish(with: error)
    }
  }

  private func finish(with error: PeerError?) {
    let wasOpen = state.withLock { state in
      defer {
        state.isClosed = true
        state.peer = nil
      }
      return !state.isClosed
    }
    guard wasOpen else { return }
    continuation.yield(.closed(error))
    continuation.finish()
  }
}
