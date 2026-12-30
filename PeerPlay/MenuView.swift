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
    .accessibilityHidden(app.isReviewing)
    .overlay {
      if app.isReviewing, let review = app.chessReview {
        ChessReviewView(app: app, model: review)
          .transition(.move(edge: .bottom))
      }
    }
    .animation(.snappy, value: app.isReviewing)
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
          NameField(app: app)
        } footer: {
          Text("The other player sees this name. Changing it keeps your results.")
        }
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
          if app.showsOnline {
            NavigationLink("Play online") { OnlineView(app: app) }
          }
          Button {
            app.isChoosingSolo = true
          } label: {
            // Looks like the row above, but the app decides whether its page is open.
            LabeledContent {
              Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            } label: {
              Text("Play against the computer").foregroundStyle(Color.primary)
            }
          }
        }
        Section("Games") {
          GameList(games: app.games.map(\.game))
        }
      }
      .navigationTitle("PeerPlay")
      .navigationDestination(isPresented: Bindable(app).isChoosingSolo) { SoloView(app: app) }
      .scrollDismissesKeyboard(.interactively)
    }
  }
}

/// The player's name, changed right where it is shown.
private struct NameField: View {
  let app: AppModel
  @State private var name = ""
  @State private var nameBefore = ""
  @FocusState private var isEditing: Bool

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: "person.crop.circle.fill")
        .font(.title2)
        .foregroundStyle(.palette(.accent))
        .accessibilityHidden(true)
      TextField("Your name", text: $name)
        .font(.headline)
        .focused($isEditing)
        .submitLabel(.done)
        .textContentType(.nickname)
        .accessibilityLabel("Your name")
        .accessibilityIdentifier("player-name")
      Button("Change your name", systemImage: isEditing ? "checkmark" : "pencil") {
        isEditing.toggle()
      }
      .labelStyle(.iconOnly)
      .frame(minWidth: 44, minHeight: 44)
      .contentShape(.rect)
      .buttonStyle(.borderless)
      .accessibilityLabel(isEditing ? "Save your name" : "Change your name")
      .accessibilityIdentifier("edit-name")
    }
    .onAppear { name = app.me.name }
    // At once, because the next tap may already connect to the other phone.
    .onChange(of: name) { app.rename(to: name) }
    // An empty name brings back the one from before.
    .onChange(of: isEditing) {
      if isEditing {
        nameBefore = app.me.name
      } else {
        let isEmpty = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if isEmpty { app.rename(to: nameBefore) }
        name = app.me.name
      }
    }
  }
}
