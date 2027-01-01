import GameCore
import LiarsDiceRules
import PeerKit
import SwiftUI

struct LiarsDiceView: View {
  let match: Match<LiarsDiceRules>
  let opponent: String
  @State private var hasRolled = false

  var body: some View {
    if let view = match.view {
      GamePage(spacing: 24) {
        Group {
          if let reveal = view.reveal {
            RevealView(reveal: reveal, me: match.me, opponent: opponent)
            if match.outcome == nil { nextRound(view) }
          } else if view.round == 1, !hasRolled {
            rollButton("Shake or tap to roll") { hasRolled = true }
          } else {
            playing(view)
          }
        }
        .padding(.horizontal, Spacing.text)
      }
      .sensoryFeedback(.impact(weight: .heavy), trigger: view.reveal) { $1 != nil }
      .onChange(of: view.bid) { _, bid in
        guard let bid, view.turn == match.me else { return }
        AccessibilityNotification.Announcement("\(opponent) bids \(bid.name)").post()
      }
      .onChange(of: view.reveal) { _, reveal in
        guard let reveal, match.outcome == nil else { return }
        AccessibilityNotification.Announcement(reveal.summary(me: match.me, opponent: opponent))
          .post()
      }
    } else {
      ProgressView()
    }
  }

  // MARK: Bidding

  @ViewBuilder private func playing(_ view: LiarsDiceRules.PlayerView) -> some View {
    let isMyTurn = view.turn == match.me && !match.isMovePending
    Text(isMyTurn ? "Your turn" : "\(opponent)’s turn")
      .font(.headline)
      .accessibilityIdentifier("status")
    VStack(spacing: 8) {
      Text("\(opponent)’s dice")
        .foregroundStyle(.palette(.secondaryText))
      DiceRow(dice: Array(repeating: nil, count: view.opponentDiceCount))
        .accessibilityElement()
        .accessibilityLabel("\(opponent) has \(view.opponentDiceCount) covered dice")
    }
    VStack(spacing: 4) {
      Text("Current bid")
        .foregroundStyle(.palette(.secondaryText))
      Text(view.bid?.name ?? "None yet")
        .font(.largeTitle.bold())
        .accessibilityIdentifier("bid")
    }
    CoveredDice(dice: view.myDice)
      .id(view.round)
      .playArea()
    if isMyTurn {
      BidPicker(
        current: view.bid, totalDice: view.totalDice,
        onBid: { match.play(.bid($0)) }, onCall: { match.play(.callLiar) }
      )
      .id(view.bid)
    }
  }

  // MARK: Between rounds

  @ViewBuilder private func nextRound(_ view: LiarsDiceRules.PlayerView) -> some View {
    if view.isReady {
      ProgressView("Waiting for \(opponent) to roll…")
    } else {
      rollButton("Shake or tap to roll again") {
        if !match.isMovePending { match.play(.nextRound) }
      }
    }
  }

  private func rollButton(_ title: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Label(title, systemImage: "dice")
        .padding(8)
    }
    .buttonStyle(.gameProminent)
    .accessibilityIdentifier("roll")
    .onShake(action)
  }
}

/// The player's own dice, visible only while a finger is on them.
///
/// A button, because the page can still be scrolled from it, unlike from a long press.
private struct CoveredDice: View {
  let dice: [Int]

  var body: some View {
    Button {
    } label: {
      EmptyView()
    }
    .buttonStyle(CoveredDiceStyle(dice: dice))
  }
}

private struct CoveredDiceStyle: ButtonStyle {
  let dice: [Int]

  func makeBody(configuration: Configuration) -> some View {
    // Both the picture and the spoken value come from this.
    let shown: [Int?] = dice.map { configuration.isPressed ? $0 : nil }
    return VStack(spacing: 8) {
      DiceRow(dice: shown)
      Text("Hold to look at your dice")
        .font(.footnote)
        .foregroundStyle(.palette(.secondaryText))
    }
    .padding()
    .frame(maxWidth: .infinity)
    .background(Color(.surface), in: .rect(cornerRadius: 20))
    .contentShape(.rect)
    .accessibilityElement()
    .accessibilityIdentifier("my-dice")
    .accessibilityLabel("Your \(dice.count) dice")
    .accessibilityValue(shown.contains(nil) ? "covered" : spoken(shown))
    // With VoiceOver, nobody can read the screen over the player's shoulder.
    .accessibilityAction(named: "Hear your dice") {
      AccessibilityNotification.Announcement(spoken(dice)).post()
    }
  }

  private func spoken(_ dice: [Int?]) -> String {
    dice.compactMap { $0.map(String.init) }.joined(separator: ", ")
  }
}

private struct BidPicker: View {
  let current: LiarsDiceRules.Bid?
  let totalDice: Int
  let onBid: (LiarsDiceRules.Bid) -> Void
  let onCall: () -> Void
  @State private var count: Int
  @State private var face: Int

  /// Starts at the lowest bid that is allowed.
  init(
    current: LiarsDiceRules.Bid?, totalDice: Int,
    onBid: @escaping (LiarsDiceRules.Bid) -> Void, onCall: @escaping () -> Void
  ) {
    (self.current, self.totalDice, self.onBid, self.onCall) = (current, totalDice, onBid, onCall)
    let canRaiseFace = (current?.face ?? 0) < 6
    let lowest = canRaiseFace ? current?.count ?? 1 : (current?.count ?? 0) + 1
    _count = State(initialValue: min(lowest, max(1, totalDice)))
    _face = State(initialValue: canRaiseFace ? (current?.face ?? 0) + 1 : 1)
  }

  var body: some View {
    let bid = LiarsDiceRules.Bid(count: count, face: face)
    let isLegal = LiarsDiceRules.isLegal(bid, after: current, totalDice: totalDice)
    VStack(spacing: 16) {
      Stepper("Dice: \(count)", value: $count, in: 1...max(1, totalDice))
      Picker("Face", selection: $face) {
        ForEach(1..<7) { Text("\($0)").tag($0) }
      }
      .pickerStyle(.segmented)
      HStack {
        if current != nil {
          Button("Call liar", role: .destructive, action: onCall)
            .buttonStyle(.game)
        }
        Button("Bid \(bid.name)") { onBid(bid) }
          .buttonStyle(.gameProminent)
          .disabled(!isLegal)
          .accessibilityIdentifier("place-bid")
      }
      if !isLegal {
        Text(
          current == LiarsDiceRules.Bid(count: totalDice, face: 6)
            ? "No bid is higher. You must call."
            : "Bid more dice, or the same number with a higher face."
        )
        .font(.footnote)
      }
    }
  }
}

private struct RevealView: View {
  let reveal: LiarsDiceRules.Reveal
  let me: Player
  let opponent: String

  var body: some View {
    VStack(spacing: 20) {
      Text(reveal.summary(me: me, opponent: opponent))
        .font(.headline)
        .multilineTextAlignment(.center)
        .accessibilityIdentifier("reveal")
      hand(of: me.other, title: "\(opponent)’s dice")
      hand(of: me, title: "Your dice")
    }
  }

  private func hand(of player: Player, title: String) -> some View {
    let dice = reveal.hands[player] ?? []
    return VStack(spacing: 8) {
      Text(title)
        .foregroundStyle(.palette(.secondaryText))
      DiceRow(dice: dice, highlighted: reveal.bid.face)
    }
    .accessibilityElement()
    .accessibilityLabel(title)
    .accessibilityValue(dice.map(String.init).joined(separator: ", "))
  }
}

/// Dice in a row; nil ones are covered.
private struct DiceRow: View {
  let dice: [Int?]
  var highlighted: Int?
  @Environment(\.page) private var page

  var body: some View {
    HStack(spacing: 8) {
      ForEach(dice.indices, id: \.self) { index in
        let die = dice[index]
        let isHighlighted = die != nil && die == highlighted
        DieView(value: die, isHighlighted: isHighlighted)
          .frame(maxWidth: 58 * page.scale)
          // Larger as well as coloured.
          .scaleEffect(isHighlighted ? 1.1 : 1)
      }
    }
  }
}

/// A white die with dark pips, or a plain one that hides its value.
private struct DieView: View {
  let value: Int?
  let isHighlighted: Bool

  /// Where pips go in a grid of three by three, counted from the top left.
  private static let pips: [Int: Set<Int>] = [
    1: [4], 2: [2, 6], 3: [2, 4, 6], 4: [0, 2, 6, 8], 5: [0, 2, 4, 6, 8], 6: [0, 2, 3, 5, 6, 8],
  ]

  var body: some View {
    GeometryReader { proxy in
      let size = proxy.size.width
      let shape = RoundedRectangle(cornerRadius: size * 0.22)
      ZStack {
        if let value {
          shape.fill(.white)
          shape.strokeBorder(
            isHighlighted ? Color(.accent) : .black.opacity(0.25),
            lineWidth: isHighlighted ? 3 : 1)
          Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(0..<3, id: \.self) { row in
              GridRow {
                ForEach(0..<3, id: \.self) { column in
                  let isShown = Self.pips[value]?.contains(row * 3 + column) == true
                  Circle().fill(.black).padding(size * 0.035).opacity(isShown ? 1 : 0)
                }
              }
            }
          }
          .padding(size * 0.14)
        } else {
          shape.fill(.palette(.cover))
          shape.inset(by: size * 0.12)
            .stroke(.palette(.onCover).opacity(0.5), lineWidth: 1.5)
        }
      }
    }
    .aspectRatio(1, contentMode: .fit)
  }
}

extension LiarsDiceRules.Bid {
  /// Like "3 fours".
  var name: String {
    let faces = ["one", "two", "three", "four", "five", "six"]
    guard (1...6).contains(face) else { return "\(count)" }
    let word = faces[face - 1]
    return "\(count) \(count == 1 ? word : word == "six" ? "sixes" : word + "s")"
  }
}

extension LiarsDiceRules.Reveal {
  func summary(me: Player, opponent: String) -> String {
    let bidderName = bidder == me ? "You" : opponent
    let loserText = loser == me ? "You lose a die" : "\(opponent) loses a die"
    return "\(bidderName) bid \(bid.name). There were \(actualCount). \(loserText)."
  }
}
