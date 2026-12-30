import GameCore
import Observation
import PeerKit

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

  var isMeeting: Bool {
    switch phase {
    case .hosting, .joining: true
    case .choosing, .failed: false
    }
  }

  private func connect(_ role: Player, _ code: OnlineCode, _ relay: RelayAddress) {
    work?.cancel()
    work = Task { [weak self] in
      while !Task.isCancelled {
        do {
          let transport = try await RelayConnector.connect(to: relay, code: code, role: role)
          guard !Task.isCancelled, let self else { return transport.close() }
          cancel()
          return onConnect(role, code, transport)
        } catch PeerError.disconnected {
          // The connection to the relay broke while waiting, as when the app was in the
          // background to send the code. The room is still there.
          try? await Task.sleep(for: .seconds(1))
        } catch {
          guard !Task.isCancelled else { return }
          self?.phase = .failed(error as? PeerError ?? .offline)
          return
        }
      }
    }
  }
}
