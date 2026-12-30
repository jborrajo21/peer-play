import GameCore
import PeerKit
import SwiftUI

/// A game on the home page. Tapping it asks for a level and starts it against the computer, unless
/// it needs two people.
struct HomeGameRow: View {
  let app: AppModel
  let game: Game
  @State private var isChoosingLevel = false

  var body: some View {
    Group {
      if !app.games.contains(where: { $0.game == game }) {
        GameRow(game: game, value: "Unavailable")
      } else if SoloGame.games.contains(game) {
        Button {
          isChoosingLevel = true
        } label: {
          GameRow(game: game, value: nil)
        }
        .foregroundStyle(Color.primary)
        .accessibilityHint("Plays against the computer")
        .confirmationDialog(
          "\(game.title) against the computer", isPresented: $isChoosingLevel,
          titleVisibility: .visible
        ) {
          if savedGame == game { Button("Continue", action: app.resumeSavedSolo) }
          ForEach(Difficulty.allCases, id: \.self) { level in
            Button(level.title) { app.startSolo(game, against: level) }
          }
        } message: {
          Text(message)
        }
      } else {
        GameRow(game: game, value: "Connect to play")
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("game-\(game.rawValue)")
  }

  /// The game that was open when the app was closed.
  private var savedGame: Game? { app.savedSolo?.match?.game }

  private var message: String {
    var lines = ["How strong should it be?"]
    if let savedGame { lines.append("A new game ends your open game of \(savedGame.title).") }
    for level in Difficulty.allCases {
      if let results = app.soloTally(in: game, against: level).text {
        lines.append("\(level.title): \(results)")
      }
    }
    return lines.joined(separator: "\n")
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
