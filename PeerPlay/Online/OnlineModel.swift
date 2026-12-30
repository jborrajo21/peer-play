import GameCore
import Observation
import PeerKit
import os

/// Meets another player over the internet.
@MainActor @Observable
final class OnlineModel {
  enum Phase: Equatable {
    case choosing
    /// Waits for the other player, who needs this code.
    case hosting(OnlineCode)
    case joining(OnlineCode)
    case failed(PeerError)
  }

  private(set) var phase = Phase.choosing
  private let onConnect: (Player, OnlineCode, any ByteTransport) -> Void
  private var work: Task<Void, Never>?
  private var retry: (() -> Void)?
  private var wasInBackground = false

  init(onConnect: @escaping (Player, OnlineCode, any ByteTransport) -> Void) {
    self.onConnect = onConnect
  }

  func host(on relay: RelayAddress) {
    host(with: .random(), on: relay)
  }

  /// Trying again keeps the code, because the other player may already have it.
  private func host(with code: OnlineCode, on relay: RelayAddress) {
    phase = .hosting(code)
    retry = { [weak self] in self?.host(with: code, on: relay) }
    connect(.host, code, relay)
  }

  func join(_ code: OnlineCode, on relay: RelayAddress) {
    phase = .joining(code)
    retry = { [weak self] in self?.join(code, on: relay) }
    connect(.guest, code, relay)
  }

  func tryAgain() { retry?() }

  func cancel() {
    work?.cancel()
    (work, retry, phase) = (nil, nil, .choosing)
  }

  func appEnteredBackground() { wasInBackground = true }

  /// The connection is probably dead after a while in the background, as when the player sent
  /// the code. Connecting again with the same code replaces it.
  func appBecameActive() {
    if wasInBackground, isMeeting { retry?() }
    wasInBackground = false
  }

  var isMeeting: Bool {
    switch phase {
    case .hosting, .joining: true
    case .choosing, .failed: false
    }
  }

  private func connect(_ role: Player, _ code: OnlineCode, _ relay: RelayAddress) {
    work?.cancel()
    work = Task { [weak self] in
      let lastReached = OSAllocatedUnfairLock<ContinuousClock.Instant?>(initialState: nil)
      while !Task.isCancelled {
        do {
          let transport = try await RelayConnector.connect(to: relay, code: code, role: role) {
            lastReached.withLock { $0 = .now }
          }
          guard !Task.isCancelled, let self else { return transport.close() }
          cancel()
          return onConnect(role, code, transport)
        } catch {
          guard !Task.isCancelled else { return }
          // A connection that breaks while waiting is no news to the player, unless it stays
          // broken. The room is still there.
          let wasReached = lastReached.withLock { $0 }.map { .now - $0 < .seconds(60) } ?? false
          guard error as? PeerError == .disconnected || wasReached else {
            self?.phase = .failed(error as? PeerError ?? .offline)
            return
          }
          try? await Task.sleep(for: .seconds(1))
        }
      }
    }
  }
}
