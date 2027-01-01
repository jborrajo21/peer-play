import CrazyEightsRules
import GameCore
import PeerKit
import SwiftUI

struct CrazyEightsView: View {
  let match: Match<CrazyEightsRules>
  let opponent: String
  /// The eight being played, while its suit is chosen.
  @State private var eight: Card?
  @Environment(\.page) private var page

  var body: some View {
    if let view = match.view {
      GamePage(spacing: 20) {
        Text(opponentText(view))
          .foregroundStyle(.palette(.secondaryText))
          .accessibilityIdentifier("opponent-cards")
        table(view).playArea()
        VStack(spacing: 4) {
          Text(status(view))
            .font(.headline)
            .accessibilityIdentifier("status")
          Text(lastAction(view) ?? " ")
            .font(.subheadline)
            .foregroundStyle(.palette(.secondaryText))
        }
        .multilineTextAlignment(.center)
        HStack {
          Button("Draw a card") { match.play(.draw) }
            .disabled(!view.canDraw || match.isMovePending)
            .accessibilityIdentifier("draw")
          Button("Pass") { match.play(.pass) }
            .disabled(!view.canPass || match.isMovePending)
            .accessibilityIdentifier("pass")
        }
        .buttonStyle(.game)
        HandView(
          cards: view.myHand,
          isPlayable: { canPlay($0, in: view) },
          onTap: { card in
            if card.rank == .eight { eight = card } else { match.play(.play(card, suit: nil)) }
          }
        )
        .padding(.horizontal, Spacing.text)
        // Two rows of cards must fit below the others.
        .frame(maxWidth: page.isLarge ? 320 * page.scale : nil)
      }
      .confirmationDialog(
        "Choose the next suit", isPresented: isChoosingSuit, titleVisibility: .visible
      ) {
        ForEach(Suit.allCases, id: \.self) { suit in
          Button(suit.name) {
            if let eight { match.play(.play(eight, suit: suit)) }
            eight = nil
          }
        }
      }
      .sensoryFeedback(.impact, trigger: view.topCard)
      .onChange(of: view.myHand) { old, new in
        guard new.count > old.count, let card = new.last else { return }
        AccessibilityNotification.Announcement("You drew the \(card.name)").post()
      }
      .onChange(of: view.turn) { _, turn in
        eight = nil
        guard turn == match.me, match.outcome == nil else { return }
        let text = [lastAction(view), "Your turn"].compactMap { $0 }.joined(separator: ". ")
        AccessibilityNotification.Announcement(text).post()
      }
    } else {
      ProgressView()
    }
  }

  private var pileWidth: CGFloat { page.isLarge ? 80 * page.scale : 104 }

  private var isChoosingSuit: Binding<Bool> {
    Binding(get: { eight != nil }, set: { if !$0 { eight = nil } })
  }

  private func table(_ view: CrazyEightsRules.PlayerView) -> some View {
    HStack(alignment: .top, spacing: 24) {
      VStack(spacing: 6) {
        CardView(card: nil, width: pileWidth)
          .opacity(view.drawPileCount == 0 ? 0.25 : 1)
        Text("\(view.drawPileCount) left")
          .font(.footnote)
          .foregroundStyle(.palette(.secondaryText))
      }
      .accessibilityElement()
      .accessibilityLabel("Draw pile, \(view.drawPileCount) cards")
      VStack(spacing: 6) {
        CardView(card: view.topCard, width: pileWidth)
        // Always shown, because after an eight the card does not tell.
        Label("Follow \(view.suit.name)", systemImage: view.suit.symbolName)
          .font(.footnote.bold())
      }
      .accessibilityElement()
      .accessibilityLabel("Top card \(view.topCard.name). Follow \(view.suit.name)")
      .accessibilityIdentifier("top-card")
    }
  }

  private func canPlay(_ card: Card, in view: CrazyEightsRules.PlayerView) -> Bool {
    view.turn == match.me && !match.isMovePending && match.outcome == nil
      && CrazyEightsRules.isPlayable(card, on: view.topCard, suit: view.suit)
  }

  private func opponentText(_ view: CrazyEightsRules.PlayerView) -> String {
    "\(opponent) has \(view.opponentCardCount) \(view.opponentCardCount == 1 ? "card" : "cards")"
  }

  private func status(_ view: CrazyEightsRules.PlayerView) -> String {
    if match.outcome != nil { return "Game over" }
    return view.turn == match.me ? "Your turn" : "\(opponent)’s turn"
  }

  /// What the other player just did.
  private func lastAction(_ view: CrazyEightsRules.PlayerView) -> String? {
    guard view.turn == match.me, !view.hasDrawn else { return nil }
    switch view.lastAction {
    case .played(let card) where card.rank == .eight:
      return "\(opponent) played the \(card.name) and chose \(view.suit.name)"
    case .played(let card): return "\(opponent) played the \(card.name)"
    case .drew, .passed: return "\(opponent) passed"
    case nil: return nil
    }
  }
}
