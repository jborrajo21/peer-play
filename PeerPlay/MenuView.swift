import GameCore
import SwiftUI

struct MenuView: View {
  var body: some View {
    NavigationStack {
      List(Game.allCases, id: \.self) { game in
        LabeledContent(game.title, value: "Unavailable")
          .foregroundStyle(.secondary)
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier("game-\(game.rawValue)")
      }
      .navigationTitle("PeerPlay")
    }
  }
}
