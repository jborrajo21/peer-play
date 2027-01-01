import GameCore
import LiarsDiceRules
import PeerKit
import SwiftUI

struct LiarsDiceView: View {
  let match: Match<LiarsDiceRules>
  let seats: Seats
  @State private var hasRolled = false

  var body: some View {
    if let view = match.view {
      GamePage(spacing: 24) {
        Group {
          if let reveal = view.reveal {
            RevealView(reveal: reveal, seats: seats)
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
        guard let bid, let bidder = view.bidder, bidder != match.me else { return }
        AccessibilityNotification.Announcement("\(seats.name(bidder)) bids \(bid.name)").post()
      }
      .onChange(of: view.reveal) { _, reveal in
        guard let reveal, match.outcome == nil else { return }
        AccessibilityNotification.Announcement(reveal.summary(seats)).post()
      }
    } else {
      ProgressView()
    }
  }

  /// Whose turn it is after this player's bid.
  private func nextPlayer(_ view: LiarsDiceRules.PlayerView) -> Player {
    seats.players.following(match.me).first { view.diceCounts[$0, default: 0] > 0 } ?? view.turn
  }

  // MARK: Bidding

  @ViewBuilder private func playing(_ view: LiarsDiceRules.PlayerView) -> some View {
    let isMyTurn = view.turn == match.me && !match.isMovePending
    Text(
      match.isMovePending
        ? seats.turn(of: nextPlayer(view)) : seats.turn(of: view.turn)
    )
    .font(.headline)
    .accessibilityIdentifier("status")
    if seats.isPair {
      ForEach(seats.others, id: \.self) { player in
        VStack(spacing: 8) {
          Text("\(seats.name(player))’s dice")
            .foregroundStyle(.palette(.secondaryText))
          covered(player, view)
        }
      }
    } else {
      OthersGrid(seats: seats, turn: view.turn) { covered($0, view) }
    }
    VStack(spacing: 4) {
      Text(
        view.bidder.map { $0 == match.me ? "Your bid" : "\(seats.name($0))’s bid" }
          ?? "Current bid"
      )
      .foregroundStyle(.palette(.secondaryText))
      Text(view.bid?.name ?? "None yet")
        .font(.largeTitle.bold())
        .accessibilityIdentifier("bid")
    }
    if view.myDice.isEmpty {
      Text("You are out of dice")
        .foregroundStyle(.palette(.secondaryText))
        .playArea()
    } else {
      CoveredDice(dice: view.myDice)
        .id(view.round)
        .playArea()
    }
    if isMyTurn {
      BidPicker(
        current: view.bid, totalDice: view.totalDice,
        onBid: { match.play(.bid($0)) }, onCall: { match.play(.callLiar) }
      )
      .id(view.bid)
    }
  }

  private func covered(_ player: Player, _ view: LiarsDiceRules.PlayerView) -> some View {
    let count = view.diceCounts[player] ?? 0
    return DiceRow(dice: Array(repeating: nil, count: count))
      .accessibilityElement()
      .accessibilityLabel("\(seats.name(player)) has \(count) covered dice")
  }

  // MARK: Between rounds

  @ViewBuilder private func nextRound(_ view: LiarsDiceRules.PlayerView) -> some View {
    let isOut = view.myDice.count - (view.reveal?.loser == match.me ? 1 : 0) <= 0
    if view.isReady || isOut {
      ProgressView(
        "Waiting for \(seats.isPair ? seats.name(match.me.other) : "the others") to roll…")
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
  let seats: Seats

  var body: some View {
    VStack(spacing: 20) {
      Text(reveal.summary(seats))
        .font(.headline)
        .multilineTextAlignment(.center)
        .accessibilityIdentifier("reveal")
      ForEach(seats.others + [seats.me], id: \.self) { player in
        if reveal.hands[player]?.isEmpty == false {
          hand(
            of: player, title: player == seats.me ? "Your dice" : "\(seats.name(player))’s dice")
        }
      }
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
  func summary(_ seats: Seats) -> String {
    let bidderName = bidder == seats.me ? "You" : seats.name(bidder)
    let loserText =
      loser == seats.me ? "You lose a die" : "\(seats.name(loser)) loses a die"
    return "\(bidderName) bid \(bid.name). There were \(actualCount). \(loserText)."
  }
}
