import PeerKit
import SwiftUI

struct PairingView: View {
  @State private var model: PairingModel
  @State private var chosenHost: NearbyHost?
  @Environment(\.scenePhase) private var scenePhase

  init(app: AppModel) {
    _model = State(
      initialValue: PairingModel(playerName: app.me.name) { role, code, session, transport, host in
        app.startSession(
          role: role, code: .nearby(code), id: session, transport: transport, host: host)
      })
  }

  var body: some View {
    List {
      if model.wifiSeemsOff {
        Label("Switch Wi-Fi on in Settings. You don’t need to join a network.", systemImage: "wifi")
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier("wifi-off")
      }
      content
    }
    .readableRows()
    .navigationTitle("Connect")
    .navigationBarTitleDisplayMode(.inline)
    .task { await model.watchWiFi() }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { model.appBecameActive() }
      if phase == .background { model.appEnteredBackground() }
    }
    .onChange(of: model.isPairing) { _, isPairing in
      UIApplication.shared.isIdleTimerDisabled = isPairing
    }
    .onChange(of: model.phase) { _, phase in
      switch phase {
      case .failed(let error):
        chosenHost = nil
        AccessibilityNotification.Announcement(error.title).post()
      default: break
      }
    }
    .sheet(item: $chosenHost) { host in
      CodeEntry(host: host) { model.join(host, code: $0) }
    }
    .onDisappear {
      model.cancel()
      UIApplication.shared.isIdleTimerDisabled = false
    }
  }

  @ViewBuilder private var content: some View {
    switch model.phase {
    case .choosing: choices
    case .hosting(let code): hosting(code)
    case .browsing(let hosts): browsing(hosts)
    case .connecting:
      ProgressView("Connecting…")
      Button("Cancel", role: .cancel, action: model.cancel)
    case .failed(let error): failure(error)
    }
  }

  private var choices: some View {
    Section {
      Button("Host a match", action: model.startHosting)
      Button("Join a match", action: model.startBrowsing)
    } footer: {
      Text(
        "One device hosts and up to three others join. Wi-Fi must be switched on, but no network is needed."
      )
    }
  }

  private func hosting(_ code: PairingCode) -> some View {
    Section {
      Text(code.digits)
        .font(.largeTitle.monospacedDigit().bold())
        .frame(maxWidth: .infinity)
        .accessibilityLabel(code.digits.map(String.init).joined(separator: " "))
        .accessibilityIdentifier("pairing-code")
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
      WaitingRow()
      Button("Cancel", role: .cancel, action: model.cancel)
    } footer: {
      Text("On the other devices, tap Join a match, choose this device and type the code.")
    }
  }

  private func browsing(_ hosts: [NearbyHost]) -> some View {
    Section {
      ForEach(hosts) { host in
        Button(host.name) { chosenHost = host }
      }
      ProgressView("Looking for devices nearby…")
      Button("Cancel", role: .cancel, action: model.cancel)
    } footer: {
      Text(
        "On the other device, tap Host a match. Keep both devices close, with Wi-Fi switched on.")
    }
  }

  private func failure(_ error: PeerError) -> some View {
    Section {
      VStack(alignment: .leading, spacing: 8) {
        Text(error.title).font(.headline)
        Text(error.advice)
      }
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("pairing-error")
      if error == .permissionDenied, let url = URL(string: UIApplication.openSettingsURLString) {
        Link("Open Settings", destination: url)
      }
      Button("Try again", action: model.tryAgain)
      Button("Cancel", role: .cancel, action: model.cancel)
    }
  }
}

/// A small window for the host's code. Not an alert, whose Join button was reported to do nothing
/// on iPadOS 17.
private struct CodeEntry: View {
  let host: NearbyHost
  let onJoin: (PairingCode) -> Void
  @State private var typedCode = ""
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 16) {
          CodeField(code: $typedCode, label: "Code on \(host.name)", onSubmit: join)
            .padding(.vertical, 12)
            .background(Color(.surface), in: .rect(cornerRadius: 14))
          Text("It’s shown on \(host.name).")
            .font(.subheadline)
            .foregroundStyle(.palette(.secondaryText))
          Button(action: join) { Text("Join").frame(maxWidth: .infinity) }
            .buttonStyle(.gameProminent)
            .disabled(PairingCode(typedCode) == nil)
            .accessibilityIdentifier("join-button")
        }
        .padding(24)
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity)
      }
      .scrollBounceBehavior(.basedOnSize)
      .background(Color(.background))
      .navigationTitle("Enter the code")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel", role: .cancel) { dismiss() }
        }
      }
    }
    .presentationDetents([.height(280), .large])
  }

  private func join() {
    guard let code = PairingCode(typedCode) else { return }
    dismiss()
    onJoin(code)
  }
}

/// Shown to the host, nearby and online.
struct WaitingRow: View {
  var body: some View {
    HStack(spacing: 12) {
      ProgressView()
      Text("Waiting for the other player…").foregroundStyle(.secondary)
    }
    .accessibilityElement(children: .combine)
    // The line below starts where the row does, and not at the text.
    .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
  }
}

extension PeerError {
  var title: String {
    switch self {
    case .permissionDenied: "Local network access is off"
    case .versionMismatch: "Update the app"
    case .wrongCode: "That code didn’t match"
    case .tableFull: "There is no free seat"
    case .timedOut: "Couldn’t reach the other device"
    case .disconnected: "The other device disconnected"
    case .unknownSession: "That match is no longer available"
    case .offline: "Can’t play online right now"
    case .messageTooLarge, .malformedMessage, .network: "The connection failed"
    }
  }

  /// Online, distance and Wi-Fi do not matter.
  func advice(isOnline: Bool) -> String {
    guard isOnline else { return advice }
    return switch self {
    case .versionMismatch, .unknownSession, .offline, .tableFull: advice
    case .timedOut, .disconnected, .messageTooLarge, .malformedMessage, .network, .wrongCode,
      .permissionDenied:
      "Check the internet connection of both devices, then connect again."
    }
  }

  var advice: String {
    switch self {
    case .permissionDenied:
      "PeerPlay needs it to find the other device. In Settings, turn on Local Network for PeerPlay."
    case .versionMismatch:
      "The devices have different versions of PeerPlay. Install the same version on both."
    case .wrongCode: "Check the six digits on the other device and try again."
    case .unknownSession: "Connect again to start a new one."
    case .tableFull: "Up to four can play, and nobody can join during a match."
    case .timedOut: "Keep both devices close, unlocked and with Wi-Fi switched on."
    case .offline: "Check this device’s internet connection, then try again."
    case .disconnected, .messageTooLarge, .malformedMessage, .network:
      "Check that Wi-Fi is switched on for both devices, then try again."
    }
  }
}
