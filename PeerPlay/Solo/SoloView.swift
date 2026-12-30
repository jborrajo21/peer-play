import GameCore
import PeerKit
import SwiftUI

/// Chooses a level and a game to play against the computer.
struct SoloView: View {
  @Bindable var app: AppModel

  var body: some View {
    List {
      if let saved = app.savedSolo, let match = saved.match {
        Section {
          Button("Continue \(match.game.title)", action: app.resumeSavedSolo)
          Button("Forget that game", role: .destructive, action: app.forgetSavedSolo)
        } footer: {
          Text("Starting another game also ends this one.")
        }
      }
      if app.discardedSolo {
        Text("Your saved game couldn’t be opened, so it was removed.")
      }
      Section {
        Picker("Level", selection: $app.soloDifficulty) {
          ForEach(Difficulty.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("level")
      } header: {
        Text("Level")
      } footer: {
        Text("Each level keeps its own results.")
      }
      Section("Games") {
        ForEach(SoloGame.games, id: \.self) { game in
          Button {
            app.startSolo(game)
          } label: {
            GameRow(game: game, value: app.soloTally(in: game).text)
          }
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier("solo-\(game.rawValue)")
        }
      }
    }
    .navigationTitle("Play alone")
    .navigationBarTitleDisplayMode(.inline)
  }
}

extension Difficulty {
  var title: String {
    switch self {
    case .easy: "Easy"
    case .medium: "Medium"
    case .hard: "Hard"
    }
  }
}
