import Foundation
import Observation
import PeerKit
import UIKit

@MainActor @Observable
final class PairingModel {
  enum Phase: Equatable {
    case choosing
    case hosting(PairingCode)
    case browsing([NearbyHost])
    case connecting
    case connected
    case failed(PeerError)
  }

  private(set) var phase = Phase.choosing
  private(set) var wifiSeemsOff = false
  private(set) var pingReport: PingReport?
  private(set) var pingFailed = false
  private(set) var isMeasuring = false

  private var retry: (() -> Void)?
  private var isSuspended = false
  private var host: PeerHost?
  private var browser: PeerBrowser?
  private var link: PeerLink?
  private var work: Task<Void, Never>?

  func startHosting() {
    host(with: .random())
  }

  private func host(with code: PairingCode) {
    reset()
    retry = { [weak self] in self?.host(with: code) }
    guard !simulateDenial() else { return }
    phase = .hosting(code)
    do {
      let host = try PeerHost(code: code, reach: .nearby(name: UIDevice.current.name))
      self.host = host
      host.start()
      work = Task { [weak self] in
        for await event in host.events {
          guard let self, !Task.isCancelled else { return }
          switch event {
          case .ready: phase = .hosting(code)
          case .failed(let error): phase = .failed(error)
          case .connected(let transport):
            await use(transport)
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
        await self?.use(transport)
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
    case .choosing, .connected, .failed: false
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

  func measurePings() async {
    guard let link, !isMeasuring else { return }
    isMeasuring = true
    pingFailed = false
    pingReport = nil
    let report = try? await link.measurePings()
    isMeasuring = false
    guard self.link === link else { return }
    pingReport = report
    pingFailed = report == nil
  }

  private func use(_ transport: NetworkTransport) async {
    guard !Task.isCancelled else {
      transport.close()
      return
    }
    host?.stop()
    browser?.stop()
    phase = .connecting
    let link = PeerLink(transport: transport, sessionID: UUID())
    self.link = link
    try? await link.start()
    for await event in link.events {
      guard !Task.isCancelled else { return }
      switch event {
      case .ready: phase = .connected
      case .message: break
      case .closed(let error): phase = .failed(error ?? .disconnected)
      }
    }
  }

  private func reset() {
    work?.cancel()
    host?.stop()
    browser?.stop()
    if let link { Task { await link.close() } }
    (work, host, browser, link, retry, pingReport) = (nil, nil, nil, nil, nil, nil)
    pingFailed = false
    isSuspended = false
  }

  private func simulateDenial() -> Bool {
    guard Simulation.current == .permissionDenied else { return false }
    phase = .failed(.permissionDenied)
    return true
  }
}
