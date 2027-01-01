import GameCore
import PeerKit
import PokerRules
import SwiftUI

struct PokerView: View {
  let match: Match<PokerRules>
  let opponent: String
  @Environment(\.page) private var page

  var body: some View {
    if let view = match.view, view.handNumber > 0 {
      GamePage(spacing: 14) {
        Group {
          Text("Hand \(view.handNumber) · Blinds \(view.smallBlind)/\(2 * view.smallBlind)")
            .font(.footnote)
            .foregroundStyle(.palette(.secondaryText))
            .accessibilityIdentifier("blinds")
          seat(match.me.other, view)
          table(view).playArea()
          seat(match.me, view)
          Text(status(view))
            .font(.headline)
            .multilineTextAlignment(.center)
            .lineLimit(2...)
            .accessibilityIdentifier("status")
          if view.result != nil {
            if match.outcome == nil { nextHand(view) }
          } else if view.turn == match.me, !match.isMovePending {
            BettingControls(view: view, me: match.me) { match.play($0) }
              // Starts again at the lowest raise for each decision.
              .id([view.handNumber, view.board.count, view.toCall])
          }
        }
        .padding(.horizontal, Spacing.text)
      }
      .sensoryFeedback(.impact, trigger: view.board.count)
      .onChange(of: status(view)) { _, status in
        guard view.turn == match.me || view.result != nil, match.outcome == nil else { return }
        AccessibilityNotification.Announcement(status).post()
      }
    } else {
      ProgressView("Dealing…")
    }
  }

  // MARK: Table

  private func seat(_ player: Player, _ view: PokerRules.PlayerView) -> some View {
    let isMe = player == match.me
    let shown = isMe ? view.myCards : view.result?.hands?[player]
    let bet = view.bets[player] ?? 0
    return VStack(spacing: 8) {
      HStack {
        Text(isMe ? "You" : opponent)
          .fontWeight(view.turn == player ? .bold : .regular)
        if view.button == player {
          // Like the button on a real table.
          Text("D")
            .font(.caption.bold())
            .padding(6)
            .background(Circle().fill(.palette(.surface)))
            .overlay { Circle().strokeBorder(.palette(.secondaryText)) }
            .accessibilityLabel("Dealer")
        }
        Spacer()
        Text("\(view.stacks[player] ?? 0) chips")
          .monospacedDigit()
          .accessibilityIdentifier(isMe ? "my-chips" : "opponent-chips")
      }
      HStack(spacing: 8) {
        ForEach(0..<2, id: \.self) { index in
          FlippingCardView(
            card: shown.flatMap { $0.indices.contains(index) ? $0[index] : nil },
            width: page.isLarge ? 50 * page.scale : 64,
            delay: Double(index) * 0.15)
        }
      }
      // New cards are dealt, and not turned over.
      .id(view.handNumber)
      Text(bet > 0 ? "Bet \(bet)" : " ")
        .font(.subheadline.monospacedDigit())
        .accessibilityHidden(bet == 0)
    }
  }

  private func table(_ view: PokerRules.PlayerView) -> some View {
    VStack(spacing: 8) {
      HStack(spacing: 6) {
        ForEach(0..<5, id: \.self) { index in
          if view.board.indices.contains(index) {
            CardView(card: view.board[index])
              .transition(.scale(scale: 0.8).combined(with: .opacity))
          } else {
            RoundedRectangle(cornerRadius: 8)
              .strokeBorder(.palette(.line), lineWidth: 1.5)
              .aspectRatio(1 / 1.4, contentMode: .fit)
              .accessibilityHidden(true)
          }
        }
      }
      .frame(maxWidth: page.isLarge ? 280 * page.scale : nil)
      Text("Pot \(view.result?.pot ?? view.pot)")
        .font(.title3.bold().monospacedDigit())
        .accessibilityIdentifier("pot")
    }
  }

  @ViewBuilder private func nextHand(_ view: PokerRules.PlayerView) -> some View {
    if view.isReady {
      ProgressView("Waiting for \(opponent)…")
    } else {
      Button("Next hand") { match.play(.nextHand) }
        .buttonStyle(.gameProminent)
        .disabled(match.isMovePending)
        .accessibilityIdentifier("next-hand")
    }
  }

  // MARK: Text

  private func status(_ view: PokerRules.PlayerView) -> String {
    if let result = view.result {
      guard let winner = result.winner else { return "Split pot of \(result.pot)" }
      let name = winner == match.me ? "You win" : "\(opponent) wins"
      guard let value = result.values?[winner] else {
        let loser = winner == match.me ? "\(opponent) folded" : "You folded"
        return "\(loser). \(name) \(result.pot)."
      }
      return "\(name) \(result.pot) with \(value.category.name)."
    }
    guard view.turn == match.me, !match.isMovePending else { return "\(opponent)’s turn" }
    switch view.lastMove {
    case .check: return "\(opponent) checked. Your turn"
    case .call: return "\(opponent) called. Your turn"
    case .raise(let total): return "\(opponent) bet \(total). Your turn"
    default: return "Your turn"
    }
  }
}

private struct BettingControls: View {
  let view: PokerRules.PlayerView
  let me: Player
  let onMove: (PokerRules.Move) -> Void
  @State private var amount = 0.0

  var body: some View {
    VStack(spacing: 12) {
      ViewThatFits {
        HStack { buttons }
        VStack { buttons }
      }
      // A slider needs somewhere to go.
      if let limits = view.raiseLimits, limits.lowerBound < limits.upperBound {
        Slider(value: $amount, in: 0...1) {
          Text("Bet size")
        } minimumValueLabel: {
          Text("\(limits.lowerBound)")
        } maximumValueLabel: {
          Text("All in")
        }
        .accessibilityValue("\(total(limits))")
      }
    }
    .buttonStyle(.game)
    .font(.body.monospacedDigit())
  }

  @ViewBuilder private var buttons: some View {
    if view.toCall > 0 {
      Button("Fold", role: .destructive) { onMove(.fold) }
      Button("Call \(view.toCall)") { onMove(.call) }
    } else {
      Button("Check") { onMove(.check) }
    }
    if let limits = view.raiseLimits {
      Button(title(limits)) { onMove(.raise(to: total(limits))) }
        .buttonStyle(.gameProminent)
        .accessibilityIdentifier("raise")
    }
  }

  /// Rounded to tens, except at both ends. Small bets get most of the slider.
  private func total(_ limits: ClosedRange<Int>) -> Int {
    if amount >= 1 { return limits.upperBound }
    let range = Double(limits.upperBound - limits.lowerBound)
    let raw = limits.lowerBound + Int(range * amount * amount)
    return min(max(raw / 10 * 10, limits.lowerBound), limits.upperBound)
  }

  private func title(_ limits: ClosedRange<Int>) -> String {
    let total = total(limits)
    if total == limits.upperBound { return "All in" }
    let isFirstBet = (view.bets[me.other] ?? 0) == 0
    return isFirstBet ? "Bet \(total)" : "Raise to \(total)"
  }
}

extension HandValue.Category {
  var name: String {
    switch self {
    case .highCard: "a high card"
    case .pair: "a pair"
    case .twoPair: "two pair"
    case .threeOfAKind: "three of a kind"
    case .straight: "a straight"
    case .flush: "a flush"
    case .fullHouse: "a full house"
    case .fourOfAKind: "four of a kind"
    case .straightFlush: "a straight flush"
    }
  }
}
