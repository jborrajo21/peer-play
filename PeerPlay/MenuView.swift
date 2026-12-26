import GameCore
import PeerKit
import SwiftUI

struct RootView: View {
  let app: AppModel

  var body: some View {
    Group {
      if let session = app.session {
        SessionView(app: app, session: session)
          .id(ObjectIdentifier(session))
      } else {
        MenuView(app: app)
      }
    }
    .tint(Color(.accent))
    .fontDesign(.rounded)
    .onChange(of: app.keepsScreenOn, initial: true) { _, keepsScreenOn in
      UIApplication.shared.isIdleTimerDisabled = keepsScreenOn
    }
  }
}

struct MenuView: View {
  let app: AppModel

  var body: some View {
    NavigationStack {
      List {
        Section {
          if let saved = app.saved {
            Button("Resume with \(saved.opponent.name)", action: app.resumeSavedSession)
            Button(
              "Forget that session", role: .destructive, action: app.forgetSavedSession)
          }
          if app.discardedSave {
            Text("Your saved match couldn’t be opened, so it was removed.")
          }
          NavigationLink("Connect to a phone") { PairingView(app: app) }
        }
        Section("Games") {
          GameList(games: app.games.map(\.game))
        }
      }
      .navigationTitle("PeerPlay")
      .toolbar {
        NavigationLink {
          SettingsView(app: app)
        } label: {
          Label("Settings", systemImage: "gearshape")
        }
      }
    }
  }
}

struct SettingsView: View {
  let app: AppModel
  @State private var name = ""

  var body: some View {
    Form {
      Section {
        TextField("Your name", text: $name)
          .accessibilityIdentifier("player-name")
          .submitLabel(.done)
          .onSubmit(save)
      } header: {
        Text("Your name")
      } footer: {
        Text("The other player sees this name. Changing it keeps your results.")
      }
    }
    .navigationTitle("Settings")
    .onAppear { name = app.me.name }
    .onDisappear(perform: save)
  }

  private func save() {
    app.rename(to: name)
    name = app.me.name
  }
}
