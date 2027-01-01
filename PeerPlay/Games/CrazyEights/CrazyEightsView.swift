import CrazyEightsRules
import GameCore
import PeerKit
import SwiftUI

struct CrazyEightsView: View {
  let match: Match<CrazyEightsRules>
  let seats: Seats
  /// The eight being played, while its suit is chosen.
  @State private var eight: Card?
  @Environment(\.page) private var page

  var body: some View {
    if let view = match.view {
      GamePage(spacing: seats.isPair ? 20 : 14) {
        if seats.isPair {
          Text(cardsText(match.me.other, view))
            .foregroundStyle(.palette(.secondaryText))
            .accessibilityIdentifier("opponent-cards")
        } else {
          OthersGrid(seats: seats, turn: match.outcome == nil ? view.turn : nil) { player in
            HStack(spacing: 8) {
              CardView(card: nil, width: 22 * page.scale)
              Text("\(view.cardCounts[player] ?? 0)").font(.title3.bold().monospacedDigit())
            }
            .accessibilityElement()
            .accessibilityLabel(cardsText(player, view))
          }
          .padding(.horizontal, Spacing.text)
        }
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
        .frame(maxWidth: page.isLarge || !seats.isPair ? 320 * page.scale : nil)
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
        guard match.outcome == nil else { return }
        let text = [lastAction(view), turn == match.me ? "Your turn" : nil].compactMap { $0 }
          .joined(separator: ". ")
        guard !text.isEmpty else { return }
        AccessibilityNotification.Announcement(text).post()
      }
    } else {
      ProgressView()
    }
  }

  private var pileWidth: CGFloat {
    if !seats.isPair { return 68 * page.scale }
    return page.isLarge ? 80 * page.scale : 104
  }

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

  private func cardsText(_ player: Player, _ view: CrazyEightsRules.PlayerView) -> String {
    let count = view.cardCounts[player] ?? 0
    return "\(seats.name(player)) has \(count) \(count == 1 ? "card" : "cards")"
  }

  private func status(_ view: CrazyEightsRules.PlayerView) -> String {
    if match.outcome != nil { return "Game over" }
    return seats.turn(of: view.turn)
  }

  /// What another player just did.
  private func lastAction(_ view: CrazyEightsRules.PlayerView) -> String? {
    guard let player = view.lastPlayer, player != match.me,
      !seats.isPair || view.turn == match.me
    else { return nil }
    let name = seats.name(player)
    switch view.lastAction {
    case .played(let card) where card.rank == .eight:
      return "\(name) played the \(card.name) and chose \(view.suit.name)"
    case .played(let card): return "\(name) played the \(card.name)"
    case .drew: return "\(name) drew a card"
    case .passed: return "\(name) passed"
    case nil: return nil
    }
  }
}
