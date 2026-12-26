import GameCore
import SwiftUI

struct MenuView: View {
  var body: some View {
    NavigationStack {
      List {
        NavigationLink("Connect to a phone") { PairingView() }
        Section("Games") {
          ForEach(Game.allCases, id: \.self) { game in
            LabeledContent(game.title, value: "Unavailable")
              .accessibilityElement(children: .combine)
              .accessibilityIdentifier("game-\(game.rawValue)")
          }
        }
      }
      .navigationTitle("PeerPlay")
    }
  }
}
