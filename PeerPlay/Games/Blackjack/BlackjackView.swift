import BlackjackRules
import GameCore
import PeerKit
import SwiftUI

struct BlackjackView: View {
  let match: Match<BlackjackRules>
  let seats: Seats
  @Environment(\.page) private var page

  var body: some View {
    if let view = match.view, view.round > 0 {
      GamePage(spacing: 24) {
        Group {
          Text("Round \(view.round) · First to \(BlackjackRules.pointsToWin) points")
            .font(.footnote)
            .foregroundStyle(.palette(.secondaryText))
          VStack(spacing: 28) {
            if seats.isPair {
              hand(match.me.other, view)
            } else {
              OthersGrid(seats: seats, turn: nil) { small($0, view) }
            }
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

  /// The second card of the others is face down until everyone is done.
  private func cards(of player: Player, _ view: BlackjackRules.PlayerView) -> [Card?] {
    player == match.me
      ? view.myCards : view.result?.hands[player] ?? [view.firstCards[player], nil]
  }

  private func row(
    _ player: Player, _ view: BlackjackRules.PlayerView, width largest: CGFloat, gap: CGFloat
  ) -> some View {
    let cards = cards(of: player, view)
    return GeometryReader { proxy in
      let count = Double(cards.count)
      let width = min(largest, (proxy.size.width - gap * (count - 1)) / count)
      HStack(spacing: gap) {
        ForEach(cards.indices, id: \.self) { index in
          FlippingCardView(card: cards[index], width: width)
            .transition(.scale(scale: 0.8).combined(with: .opacity))
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .frame(height: largest * 1.4)
    .animation(.snappy, value: cards.count)
    // New cards are dealt, and not turned over.
    .id(view.round)
  }

  /// One of several others.
  private func small(_ player: Player, _ view: BlackjackRules.PlayerView) -> some View {
    VStack(spacing: 6) {
      Text(points(view.scores[player] ?? 0))
        .font(.footnote.monospacedDigit())
      row(player, view, width: 40 * page.scale, gap: 4)
      Text(total(player, view))
        .font(.footnote.bold().monospacedDigit())
        .multilineTextAlignment(.center)
        .lineLimit(2, reservesSpace: true)
        .minimumScaleFactor(0.8)
        .accessibilityIdentifier("total-\(player.rawValue)")
    }
  }

  private func hand(_ player: Player, _ view: BlackjackRules.PlayerView) -> some View {
    let isMe = player == match.me
    return VStack(spacing: 10) {
      HStack {
        Text(isMe ? "You" : seats.name(player))
        Spacer()
        Text(points(view.scores[player] ?? 0))
          .monospacedDigit()
          .accessibilityIdentifier(isMe ? "my-points" : "opponent-points")
      }
      row(player, view, width: 72 * page.scale, gap: 8)
      Text(total(player, view))
        .font(.title3.bold().monospacedDigit())
        .accessibilityIdentifier(isMe ? "my-total" : "opponent-total")
    }
  }

  private func points(_ count: Int) -> String { count == 1 ? "1 point" : "\(count) points" }

  private func total(_ player: Player, _ view: BlackjackRules.PlayerView) -> String {
    let isMe = player == match.me
    guard let cards = isMe ? view.myCards : view.result?.hands[player] else {
      return view.done.contains(player) ? "Done" : "Still playing"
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
      ProgressView("Waiting for \(seats.waitingName)…")
    } else {
      Button("Next round") { match.play(.nextRound) }
        .buttonStyle(.gameProminent)
        .disabled(match.isMovePending)
        .accessibilityIdentifier("next-round")
    }
  }

  private func status(_ view: BlackjackRules.PlayerView) -> String {
    guard let result = view.result else {
      let name = seats.waitingName
      if !view.isDone { return "Get closer to 21 than \(name)" }
      return "\(seats.isPair ? "\(name) is" : "The others are") still playing"
    }
    guard let winner = result.winner else {
      guard result.hands.values.allSatisfy({ HandTotal($0).isBust }) else {
        return "A tie. No points."
      }
      return "\(seats.isPair ? "Both" : "All") over 21. No points."
    }
    return
      "\(winner == match.me ? "You get" : "\(seats.name(winner)) gets") \(points(result.points))."
  }
}
