import Foundation
import GameCore
import Observation
import PeerKit

@MainActor @Observable
final class PairingModel {
  enum Phase: Equatable {
    case choosing
    case hosting(PairingCode)
    case browsing([NearbyHost])
    case connecting
    case failed(PeerError)
  }

  private(set) var phase = Phase.choosing
  private(set) var wifiSeemsOff = false

  /// Called with the first connection, which becomes a session. The host is still listening.
  private let onConnect: (Player, PairingCode, UUID?, any ByteTransport, PeerHost?) -> Void
  private let playerName: String
  private var retry: (() -> Void)?
  private var isSuspended = false
  private var host: PeerHost?
  private var browser: PeerBrowser?
  private var work: Task<Void, Never>?

  init(
    playerName: String,
    onConnect: @escaping (Player, PairingCode, UUID?, any ByteTransport, PeerHost?) -> Void
  ) {
    self.playerName = playerName
    self.onConnect = onConnect
  }

  func startHosting() {
    host(with: .random(), session: UUID())
  }

  private func host(with code: PairingCode, session: UUID) {
    reset()
    retry = { [weak self] in self?.host(with: code, session: session) }
    guard !simulateDenial() else { return }
    phase = .hosting(code)
    do {
      let host = try PeerHost(code: code, reach: .nearby(name: playerName, session: session))
      self.host = host
      host.start()
      work = Task { [weak self] in
        for await event in host.events {
          guard let self, !Task.isCancelled else { return }
          switch event {
          case .ready: phase = .hosting(code)
          case .failed(let error): phase = .failed(error)
          case .connected(let transport):
            finish(.host, code, session, transport)
            return
          }
        }
      }
    } catch {
      phase = .failed(.network(error.localizedDescription))
    }
  }

  func startBrowsing() {
    reset()
    retry = { [weak self] in self?.startBrowsing() }
    guard !simulateDenial() else { return }
    phase = .browsing([])
    let browser = PeerBrowser()
    self.browser = browser
    browser.start()
    work = Task { [weak self] in
      for await event in browser.events {
        guard let self, !Task.isCancelled else { return }
        switch event {
        case .ready: if case .failed = phase { phase = .browsing([]) }
        case .found(let hosts): phase = .browsing(hosts)
        case .failed(let error): phase = .failed(error)
        }
      }
    }
  }

  func join(_ host: NearbyHost, code: PairingCode) {
    // Browsing goes on until connected, which keeps peer-to-peer Wi-Fi awake.
    let browser = browser
    self.browser = nil
    reset()
    self.browser = browser
    retry = { [weak self] in self?.startBrowsing() }
    phase = .connecting
    work = Task { [weak self] in
      do {
        let transport = try await PeerConnector.connect(to: host, code: code)
        guard !Task.isCancelled else { return }
        self?.finish(.guest, code, nil, transport)
      } catch {
        guard !Task.isCancelled else { return }
        self?.phase = .failed(error as? PeerError ?? .disconnected)
      }
    }
  }

  func cancel() {
    reset()
    phase = .choosing
  }

  func tryAgain() {
    retry?()
  }

  var isPairing: Bool {
    switch phase {
    case .hosting, .browsing, .connecting: true
    case .choosing, .failed: false
    }
  }

  /// iOS breaks listeners and browsers when it suspends the app, so stop them first.
  func appEnteredBackground() {
    switch phase {
    case .hosting, .browsing:
      isSuspended = true
      work?.cancel()
      host?.stop()
      browser?.stop()
    default: break
    }
  }

  /// Carries on where `appEnteredBackground` stopped, with the same code. Also tries again
  /// after a refusal, because the player may have come back from Settings.
  func appBecameActive() {
    if isSuspended || phase == .failed(.permissionDenied) { tryAgain() }
  }

  func watchWiFi() async {
    while !Task.isCancelled {
      wifiSeemsOff = Simulation.current == .wifiOff || WiFiRadio.seemsOff
      try? await Task.sleep(for: .seconds(2))
    }
  }

  private func finish(
    _ role: Player, _ code: PairingCode, _ session: UUID?, _ transport: any ByteTransport
  ) {
    let host = host
    self.host = nil
    reset()
    phase = .choosing
    onConnect(role, code, session, transport, host)
  }

  private func reset() {
    work?.cancel()
    host?.stop()
    browser?.stop()
    (work, host, browser, retry) = (nil, nil, nil, nil)
    isSuspended = false
  }

  private func simulateDenial() -> Bool {
    guard Simulation.current == .permissionDenied else { return false }
    phase = .failed(.permissionDenied)
    return true
  }
}
