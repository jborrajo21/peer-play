import PeerKit
import SwiftUI

struct PairingView: View {
  @State private var model = PairingModel()
  @State private var chosenHost: NearbyHost?
  @State private var typedCode = ""
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    List {
      if model.wifiSeemsOff {
        Label("Switch Wi-Fi on in Settings. You don’t need to join a network.", systemImage: "wifi")
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier("wifi-off")
      }
      content
    }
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
      case .connected: AccessibilityNotification.Announcement("Connected").post()
      case .failed(let error): AccessibilityNotification.Announcement(error.title).post()
      default: break
      }
    }
    .onDisappear {
      model.cancel()
      UIApplication.shared.isIdleTimerDisabled = false
    }
    .alert("Enter the code", isPresented: isEnteringCode, presenting: chosenHost) { host in
      TextField("6 digits", text: $typedCode)
        .keyboardType(.numberPad)
      Button("Join") {
        if let code = PairingCode(typedCode) { model.join(host, code: code) }
      }
      .disabled(PairingCode(typedCode) == nil)
      Button("Cancel", role: .cancel) {}
    } message: { _ in
      Text("It’s shown on the other phone.")
    }
  }

  private var isEnteringCode: Binding<Bool> {
    Binding(get: { chosenHost != nil }, set: { if !$0 { chosenHost = nil } })
  }

  @ViewBuilder private var content: some View {
    switch model.phase {
    case .choosing: choices
    case .hosting(let code): hosting(code)
    case .browsing(let hosts): browsing(hosts)
    case .connecting:
      ProgressView("Connecting…")
      Button("Cancel", role: .cancel, action: model.cancel)
    case .connected: connected
    case .failed(let error): failure(error)
    }
  }

  private var choices: some View {
    Section {
      Button("Host a match", action: model.startHosting)
      Button("Join a match", action: model.startBrowsing)
    } footer: {
      Text(
        "One phone hosts and the other joins. Wi-Fi must be switched on, but no network is needed.")
    }
  }

  private func hosting(_ code: PairingCode) -> some View {
    Section {
      Text(code.digits)
        .font(.largeTitle.monospacedDigit().bold())
        .frame(maxWidth: .infinity)
        .accessibilityLabel(code.digits.map(String.init).joined(separator: " "))
        .accessibilityIdentifier("pairing-code")
      ProgressView("Waiting for the other player…")
      Button("Cancel", role: .cancel, action: model.cancel)
    } footer: {
      Text("On the other phone, tap Join a match, choose this phone and type the code.")
    }
  }

  private func browsing(_ hosts: [NearbyHost]) -> some View {
    Section {
      ForEach(hosts) { host in
        Button(host.name) {
          typedCode = ""
          chosenHost = host
        }
      }
      ProgressView("Looking for phones nearby…")
      Button("Cancel", role: .cancel, action: model.cancel)
    } footer: {
      Text("On the other phone, tap Host a match. Keep both phones close, with Wi-Fi switched on.")
    }
  }

  private var connected: some View {
    Section {
      Label("Connected", systemImage: "checkmark.circle.fill")
        .accessibilityIdentifier("connected")
      Button(model.isMeasuring ? "Testing…" : "Test the connection") {
        Task { await model.measurePings() }
      }
      .disabled(model.isMeasuring)
      if let report = model.pingReport {
        LabeledContent("Median", value: milliseconds(report.median))
        LabeledContent("Worst", value: milliseconds(report.worst))
        LabeledContent("In order", value: report.arrivedInOrder ? "Yes" : "No")
      }
      if model.pingFailed { Text("The test didn’t finish.") }
      Button("Disconnect", role: .destructive, action: model.cancel)
    } footer: {
      Text("The test sends 1,000 short messages and takes about 10 seconds.")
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

  private func milliseconds(_ duration: Duration) -> String {
    duration.formatted(.units(allowed: [.milliseconds], fractionalPart: .show(length: 1)))
  }
}

extension PeerError {
  var title: String {
    switch self {
    case .permissionDenied: "Local network access is off"
    case .versionMismatch: "Update the app"
    case .wrongCode: "That code didn’t match"
    case .timedOut: "Couldn’t reach the other phone"
    case .disconnected: "The other phone disconnected"
    case .messageTooLarge, .malformedMessage, .network: "The connection failed"
    }
  }

  var advice: String {
    switch self {
    case .permissionDenied:
      "PeerPlay needs it to find the other phone. In Settings, turn on Local Network for PeerPlay."
    case .versionMismatch:
      "The phones have different versions of PeerPlay. Install the same version on both."
    case .wrongCode: "Check the six digits on the other phone and try again."
    case .timedOut: "Keep both phones close, unlocked and with Wi-Fi switched on."
    case .disconnected, .messageTooLarge, .malformedMessage, .network:
      "Check that Wi-Fi is switched on for both phones, then try again."
    }
  }
}
