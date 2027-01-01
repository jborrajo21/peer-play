import BlackjackRules
import GameCore
import PeerKit
import SwiftUI

struct BlackjackView: View {
  let match: Match<BlackjackRules>
  let opponent: String
  @Environment(\.page) private var page

  var body: some View {
    if let view = match.view, view.round > 0 {
      GamePage(spacing: 24) {
        Group {
          Text("Round \(view.round) · First to \(BlackjackRules.pointsToWin) points")
            .font(.footnote)
            .foregroundStyle(.palette(.secondaryText))
          VStack(spacing: 28) {
            hand(match.me.other, view)
            hand(match.me, view)
          }
          .playArea()
          Text(status(view))
            .font(.headline)
            .multilineTextAlignment(.center)
            .lineLimit(2...)
            .accessibilityIdentifier("status")
          controls(view)
        }
        .padding(.horizontal, Spacing.text)
      }
      .sensoryFeedback(.impact, trigger: view.myCards.count)
      .onChange(of: status(view)) { _, status in
        guard match.outcome == nil else { return }
        AccessibilityNotification.Announcement(status).post()
      }
      .onChange(of: view.myCards) { before, cards in
        // Not for a new round, whose cards can be read in peace.
        guard cards.count == before.count + 1, view.result == nil, let card = cards.last else {
          return
        }
        AccessibilityNotification.Announcement("\(card.name). \(total(match.me, view))").post()
      }
    } else {
      ProgressView("Dealing…")
    }
  }

  // MARK: Hands

  private func hand(_ player: Player, _ view: BlackjackRules.PlayerView) -> some View {
    let isMe = player == match.me
    // The other player's second card is face down until both are done.
    let cards: [Card?] =
      isMe ? view.myCards : view.result?.hands[player] ?? [view.opponentFirstCard, nil]
    return VStack(spacing: 10) {
      HStack {
        Text(isMe ? "You" : opponent)
        Spacer()
        Text(points(view.scores[player] ?? 0))
          .monospacedDigit()
          .accessibilityIdentifier(isMe ? "my-points" : "opponent-points")
      }
      GeometryReader { proxy in
        let gap = 8.0
        let count = Double(cards.count)
        let width = min(72 * page.scale, (proxy.size.width - gap * (count - 1)) / count)
        HStack(spacing: gap) {
          ForEach(cards.indices, id: \.self) { index in
            FlippingCardView(card: cards[index], width: width)
              .transition(.scale(scale: 0.8).combined(with: .opacity))
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      .frame(height: 72 * page.scale * 1.4)
      .animation(.snappy, value: cards.count)
      // New cards are dealt, and not turned over.
      .id(view.round)
      Text(total(player, view))
        .font(.title3.bold().monospacedDigit())
        .accessibilityIdentifier(isMe ? "my-total" : "opponent-total")
    }
  }

  private func points(_ count: Int) -> String { count == 1 ? "1 point" : "\(count) points" }

  private func total(_ player: Player, _ view: BlackjackRules.PlayerView) -> String {
    let isMe = player == match.me
    guard let cards = isMe ? view.myCards : view.result?.hands[player] else {
      return view.opponentIsDone ? "Done" : "Still playing"
    }
    let hand = HandTotal(cards)
    let hasDoubled = view.result?.doubled.contains(player) ?? view.hasDoubled
    let value =
      hand.isBlackjack ? "Blackjack" : hand.isBust ? "\(hand.total), too many" : "\(hand.total)"
    return hasDoubled ? "\(value) · Doubled" : value
  }

  // MARK: Controls

  @ViewBuilder private func controls(_ view: BlackjackRules.PlayerView) -> some View {
    if view.result != nil {
      if match.outcome == nil { nextRound(view) }
    } else if !view.isDone {
      ViewThatFits {
        HStack { buttons(view) }
        VStack { buttons(view) }
      }
      .buttonStyle(.game)
      .disabled(match.isMovePending)
    }
  }

  @ViewBuilder private func buttons(_ view: BlackjackRules.PlayerView) -> some View {
    Button("Double") { match.play(.double) }
      .disabled(!view.canDouble)
      .accessibilityHint("One more card, for one more point")
    Button("Stand") { match.play(.stand) }
    Button("Hit") { match.play(.hit) }
      .buttonStyle(.gameProminent)
      .disabled(!view.canHit)
  }

  @ViewBuilder private func nextRound(_ view: BlackjackRules.PlayerView) -> some View {
    if view.isReady {
      ProgressView("Waiting for \(opponent)…")
    } else {
      Button("Next round") { match.play(.nextRound) }
        .buttonStyle(.gameProminent)
        .disabled(match.isMovePending)
        .accessibilityIdentifier("next-round")
    }
  }

  private func status(_ view: BlackjackRules.PlayerView) -> String {
    guard let result = view.result else {
      return view.isDone ? "\(opponent) is still playing" : "Get closer to 21 than \(opponent)"
    }
    guard let winner = result.winner else {
      let isBust = HandTotal(result.hands[match.me] ?? []).isBust
      return isBust ? "Both over 21. No points." : "A tie. No points."
    }
    return "\(winner == match.me ? "You get" : "\(opponent) gets") \(points(result.points))."
  }
}
