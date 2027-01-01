import GameCore
import PeerKit
import PokerRules
import SwiftUI

struct PokerView: View {
  let match: Match<PokerRules>
  let seats: Seats
  @Environment(\.page) private var page

  var body: some View {
    if let view = match.view, view.handNumber > 0 {
      // The buttons must fit below the others, also on a small iPhone.
      GamePage(spacing: seats.isPair ? 14 : 7) {
        Group {
          Text("Hand \(view.handNumber) · Blinds \(view.smallBlind)/\(2 * view.smallBlind)")
            .font(.footnote)
            .foregroundStyle(.palette(.secondaryText))
            .accessibilityIdentifier("blinds")
          if seats.isPair {
            seat(match.me.other, view)
          } else {
            OthersGrid(seats: seats, turn: view.turn) { small($0, view) }
          }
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
            BettingControls(view: view) { match.play($0) }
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
    return VStack(spacing: 8) {
      HStack {
        Text(isMe ? "You" : seats.name(player))
          .fontWeight(view.turn == player ? .bold : .regular)
        if view.button == player { dealerButton.padding(.vertical, -4) }
        Spacer()
        Text("\(view.stacks[player] ?? 0) chips")
          .monospacedDigit()
          .accessibilityIdentifier(isMe ? "my-chips" : "opponent-chips")
      }
      hand(player, view, width: page.isLarge || !seats.isPair ? 50 * page.scale : 64)
      Text(note(player, view) ?? " ")
        .font(.subheadline.monospacedDigit())
        .accessibilityHidden(note(player, view) == nil)
    }
  }

  /// One of several others.
  private func small(_ player: Player, _ view: PokerRules.PlayerView) -> some View {
    VStack(spacing: 6) {
      Text("\(view.stacks[player] ?? 0) chips")
        .font(.footnote.monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityIdentifier("chips-\(player.rawValue)")
      hand(player, view, width: 32 * page.scale).fixedSize()
      HStack(spacing: 4) {
        if view.button == player { dealerButton }
        Text(note(player, view) ?? " ")
          .font(.footnote.monospacedDigit())
          .lineLimit(1)
          .minimumScaleFactor(0.7)
          .accessibilityHidden(note(player, view) == nil)
      }
      .frame(minHeight: 26)
    }
  }

  /// Like the button on a real table.
  private var dealerButton: some View {
    Text("D")
      .font(.caption.bold())
      .padding(6)
      .background(Circle().fill(.palette(.surface)))
      .overlay { Circle().strokeBorder(.palette(.secondaryText)) }
      .accessibilityLabel("Dealer")
  }

  private func hand(
    _ player: Player, _ view: PokerRules.PlayerView, width: CGFloat
  ) -> some View {
    let shown = player == match.me ? view.myCards : view.result?.hands[player]
    return HStack(spacing: width / 8) {
      ForEach(0..<2, id: \.self) { index in
        FlippingCardView(
          card: shown.flatMap { $0.indices.contains(index) ? $0[index] : nil },
          width: width, delay: Double(index) * 0.15)
      }
    }
    .opacity(!seats.isPair && view.folded.contains(player) ? 0.4 : 1)
    // Whoever has no chips left gets no cards.
    .opacity(view.dealt.contains(player) ? 1 : 0)
    .accessibilityHidden(!view.dealt.contains(player))
    // New cards are dealt, and not turned over.
    .id(view.handNumber)
  }

  /// What matters about a player right now. With two, the status says the rest.
  private func note(_ player: Player, _ view: PokerRules.PlayerView) -> String? {
    if !seats.isPair {
      if !view.dealt.contains(player) { return "Out" }
      if view.folded.contains(player) { return "Folded" }
      if let won = view.result?.winnings[player] { return "Wins \(won)" }
      if view.stacks[player] == 0, view.result == nil { return "All in" }
    }
    let bet = view.bets[player] ?? 0
    return bet > 0 ? "Bet \(bet)" : nil
  }

  private var boardWidth: CGFloat? {
    if !seats.isPair { return 240 * page.scale }
    return page.isLarge ? 280 * page.scale : nil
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
      .frame(maxWidth: boardWidth)
      Text("Pot \(view.result?.pot ?? view.pot)")
        .font(.title3.bold().monospacedDigit())
        .accessibilityIdentifier("pot")
    }
  }

  @ViewBuilder private func nextHand(_ view: PokerRules.PlayerView) -> some View {
    if view.isReady {
      ProgressView("Waiting for \(seats.waitingName)…")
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
      if seats.isPair, result.winner == nil { return "Split pot of \(result.pot)" }
      let winners = ([match.me] + seats.others).compactMap { player in
        result.winnings[player].map { won in
          let name = player == match.me ? "You win" : "\(seats.name(player)) wins"
          let value = result.values?[player].map { " with \($0.category.name)" } ?? ""
          return "\(name) \(won)\(value)."
        }
      }
      let fold = result.values == nil ? lastMove(view).map { ["\($0)."] } ?? [] : []
      return (fold + winners).joined(separator: " ")
    }
    if match.isMovePending {
      return seats.isPair ? seats.turn(of: match.me.other) : " "
    }
    guard let turn = view.turn else { return " " }
    // With two, the last move before the other player’s turn is always this player’s.
    guard view.lastPlayer != match.me, let last = lastMove(view) else {
      return seats.turn(of: turn)
    }
    return "\(last). \(seats.turn(of: turn))"
  }

  /// Like "Robin called".
  private func lastMove(_ view: PokerRules.PlayerView) -> String? {
    guard let player = view.lastPlayer, let move = view.lastMove else { return nil }
    let name = player == match.me ? "You" : seats.name(player)
    return switch move {
    case .fold: "\(name) folded"
    case .check: "\(name) checked"
    case .call: "\(name) called"
    case .raise(let total): "\(name) bet \(total)"
    case .nextHand: nil
    }
  }
}

private struct BettingControls: View {
  let view: PokerRules.PlayerView
  let onMove: (PokerRules.Move) -> Void
  @State private var amount = 0.0

  var body: some View {
    VStack(spacing: 12) {
      // Not by height, or a page that is a little too high would get even higher.
      ViewThatFits(in: .horizontal) {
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
    let isFirstBet = view.bets.values.allSatisfy { $0 == 0 }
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
