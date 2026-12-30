import PeerKit
import SwiftUI

/// Hosts or joins a match over the internet.
struct OnlineView: View {
  let app: AppModel
  @State private var model: OnlineModel
  @State private var typed = ""
  @Environment(\.scenePhase) private var scenePhase
  @FocusState private var isTyping: Bool

  init(app: AppModel) {
    self.app = app
    _model = State(
      initialValue: OnlineModel { role, code, transport in
        app.startSession(role: role, code: .online(code), id: nil, transport: transport)
      })
  }

  var body: some View {
    List {
      if let relay = app.relay {
        content(relay)
      } else {
        Section {
          Text("This copy of PeerPlay isn’t set up for playing online.")
            .accessibilityIdentifier("online-unavailable")
        }
      }
    }
    .navigationTitle("Play online")
    .navigationBarTitleDisplayMode(.inline)
    .onChange(of: model.isMeeting) { _, isMeeting in
      UIApplication.shared.isIdleTimerDisabled = isMeeting
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .background { model.appEnteredBackground() }
      if phase == .active { model.appBecameActive() }
    }
    .onChange(of: model.phase) { _, phase in
      if case .failed(let error) = phase {
        AccessibilityNotification.Announcement(error.title).post()
      }
    }
    .onDisappear {
      model.cancel()
      UIApplication.shared.isIdleTimerDisabled = false
    }
  }

  @ViewBuilder private func content(_ relay: RelayAddress) -> some View {
    switch model.phase {
    case .choosing: choices(relay)
    case .hosting(let code): hosting(code)
    case .joining:
      Section {
        waiting
        Button("Cancel", role: .cancel, action: model.cancel)
      } footer: {
        Text("They need to be waiting with this code: \(typed.uppercased())")
      }
    case .failed(let error):
      Section {
        VStack(alignment: .leading, spacing: 8) {
          Text(error.title).font(.headline)
          Text(error.advice(isOnline: true))
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("online-error")
        Button("Try again", action: model.tryAgain)
        Button("Cancel", role: .cancel, action: model.cancel)
      }
    }
  }

  @ViewBuilder private func choices(_ relay: RelayAddress) -> some View {
    Section {
      Button("Host a match") { model.host(on: relay) }
    } footer: {
      Text("You get a code to send to the other player.")
    }
    Section {
      TextField("ABCD-EFGH-JKLM", text: $typed)
        .font(.body.monospaced())
        .textInputAutocapitalization(.characters)
        .autocorrectionDisabled()
        .focused($isTyping)
        .submitLabel(.done)
        .accessibilityLabel("Code from the other player")
        .accessibilityIdentifier("online-code-field")
      Button("Join a match") {
        guard let code = OnlineCode(typed) else { return }
        isTyping = false
        model.join(code, on: relay)
      }
      .disabled(OnlineCode(typed) == nil)
    } footer: {
      Text(
        "For the six games with turns. Your moves and names are encrypted between the two phones."
      )
    }
  }

  private func hosting(_ code: OnlineCode) -> some View {
    Section {
      Text(code.text)
        .font(.title.monospaced().bold())
        .minimumScaleFactor(0.5)
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .accessibilityLabel(code.text.map(String.init).joined(separator: " "))
        .accessibilityIdentifier("online-code")
      ShareLink("Send the code", item: code.text)
      waiting
      Button("Cancel", role: .cancel, action: model.cancel)
    } footer: {
      Text(
        "The other player opens Play online, enters the code and taps Join a match. "
          + "Keep PeerPlay open until they have joined.")
    }
  }

  private var waiting: some View {
    HStack(spacing: 12) {
      ProgressView()
      Text("Waiting for the other player…").foregroundStyle(.secondary)
    }
    .accessibilityElement(children: .combine)
  }
}
