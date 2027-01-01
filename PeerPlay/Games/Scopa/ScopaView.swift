import GameCore
import PeerKit
import ScopaRules
import SwiftUI

struct ScopaView: View {
  let match: Match<ScopaRules>
  let seats: Seats
  @State private var choice = ScopaChoice()
  /// The table while the other player's card lies next to the cards that it takes.
  @State private var shownTable: [Card]?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.page) private var page

  var body: some View {
    if let view = match.view, view.round > 0 {
      GamePage(spacing: 16) {
        Group {
          Text("Round \(view.round) · First to \(ScopaRules.pointsToWin) points")
            .font(.footnote)
            .foregroundStyle(.palette(.secondaryText))
          HStack(alignment: .top, spacing: 12) {
            ForEach(sides, id: \.self) { side in
              score(side, view)
              if side != sides.last { Spacer(minLength: 0) }
            }
          }
          if let result = view.result, shownTable == nil {
            table(of: result, view).playArea()
          } else {
            table(view).playArea()
          }
          Text(status(view))
            .font(.headline)
            .multilineTextAlignment(.center)
            .accessibilityIdentifier("status")
          if view.result == nil || shownTable != nil {
            hand(view)
          } else if match.outcome == nil {
            nextRound(view)
          }
        }
        .padding(.horizontal, Spacing.text)
      }
      .sensoryFeedback(.impact, trigger: view.lastPlay)
      .onChange(of: view) { before, now in
        guard let play = now.lastPlay, play != before.lastPlay else { return }
        let isTaking = play.player != match.me && !play.taken.isEmpty
        shownTable = isTaking ? before.table + [play.card] : nil
      }
      .task(id: shownTable) {
        guard shownTable != nil, (try? await Task.sleep(for: .seconds(0.6))) != nil else { return }
        shownTable = nil
      }
      .onChange(of: view.lastPlay) { _, play in
        choice = .init()
        guard match.outcome == nil, view.result != nil || play?.player != match.me else { return }
        // After a new deal, nothing has been played yet.
        let text = [play.map(describe), status(view)].compactMap { $0 }.joined(separator: " ")
        AccessibilityNotification.Announcement(text).post()
      }
    } else {
      ProgressView("Dealing…")
    }
  }

  // MARK: Sides

  /// This player's side first, then the others in the order of their turns. Pairs play together
  /// when there are four.
  private var sides: [Player] {
    let all = ScopaRules.sides(of: seats.players)
    return [mySide] + all.following(mySide)
  }

  private var mySide: Player { ScopaRules.side(of: match.me, among: seats.players) }

  /// Like "You", "Robin", "You and Sam".
  private func name(_ side: Player) -> String {
    ([match.me] + seats.others)
      .filter { ScopaRules.side(of: $0, among: seats.players) == side }
      .map { $0 == match.me ? "You" : seats.name($0) }
      .formatted(.list(type: .and))
  }

  private func alignment(_ side: Player) -> HorizontalAlignment {
    side == mySide ? .leading : side == sides.last ? .trailing : .center
  }

  // MARK: Table

  private func score(_ side: Player, _ view: ScopaRules.PlayerView) -> some View {
    let isMe = side == mySide
    let taken = view.taken[side]?.count ?? 0
    let scopas = view.scopas[side] ?? 0
    return VStack(alignment: alignment(side), spacing: 2) {
      Text(name(side)).lineLimit(1).minimumScaleFactor(0.7)
      Text(points(view.scores[side] ?? 0))
        .font(.headline.monospacedDigit())
        .accessibilityIdentifier(
          isMe ? "my-points" : side == sides[1] ? "opponent-points" : "third-points")
      Text("\(taken) taken" + (scopas == 0 ? "" : " · \(count(scopas, "scopa"))"))
        .font(.footnote.monospacedDigit())
        .foregroundStyle(.palette(.secondaryText))
    }
    .accessibilityElement(children: .combine)
  }

  private func table(_ view: ScopaRules.PlayerView) -> some View {
    let cards = shownTable ?? view.table
    return ZStack {
      // Two rows are always there, so that the hand stays where it is.
      CentredGrid(columns: 5) {
        ForEach(0..<10, id: \.self) { _ in
          Color.clear.aspectRatio(1 / ScopaCardView.height, contentMode: .fit)
        }
      }
      // Behind the cards, because around them it would change the first card's place for VoiceOver.
      .contentShape(.rect)
      .onTapGesture { play(choice.tapTable(nil, in: view)) }
      .accessibilityHidden(true)
      CentredGrid(columns: cards.count > 10 ? 6 : 5) {
        ForEach(cards, id: \.self) { card in
          Button {
            play(choice.tapTable(card, in: view))
          } label: {
            ScopaCardView(card: card)
          }
          .buttonStyle(CardButtonStyle())
          .offset(y: choice.taking.contains(card) ? -8 : 0)
          .accessibilityLabel(card.scopaName)
          .accessibilityAddTraits(choice.taking.contains(card) ? .isSelected : [])
          .accessibilityIdentifier("table-\(card.scopaValue)-\(card.suit.rawValue)")
          .transition(.scale(scale: 0.8).combined(with: .opacity))
        }
      }
    }
    .allowsHitTesting(isMyTurn(view))
    .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: cards)
    .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: choice)
  }

  // MARK: Hand

  private func isMyTurn(_ view: ScopaRules.PlayerView) -> Bool {
    view.turn == match.me && view.result == nil && !match.isMovePending && shownTable == nil
  }

  private func play(_ move: ScopaRules.Move?) {
    if let move { match.play(move) }
  }

  private func hand(_ view: ScopaRules.PlayerView) -> some View {
    HStack(spacing: 12 * page.scale) {
      ForEach(view.myHand, id: \.self) { card in
        let isChosen = choice.card == card
        Button {
          play(choice.tapHand(card, in: view))
        } label: {
          ScopaCardView(card: card, width: 84 * page.scale)
        }
        .buttonStyle(CardButtonStyle())
        .offset(y: isChosen ? -12 : 0)
        .disabled(!isMyTurn(view))
        .accessibilityLabel(card.scopaName)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityAction(named: "Put on the table") {
          // For VoiceOver, which cannot tap an empty table.
          guard isMyTurn(view), ScopaRules.captures(with: card, from: view.table).isEmpty else {
            return
          }
          match.play(.play(card, taking: []))
        }
        .accessibilityIdentifier("hand-\(card.scopaValue)-\(card.suit.rawValue)")
      }
    }
    .frame(height: 84 * page.scale * ScopaCardView.height)
    .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: view.myHand)
    .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: choice)
  }

  // MARK: Result

  private func table(
    of result: [Player: ScopaRules.Count], _ view: ScopaRules.PlayerView
  ) -> some View {
    let counts = sides.compactMap { result[$0] }
    return Grid(horizontalSpacing: 12, verticalSpacing: 10) {
      GridRow {
        Text("This round").gridColumnAlignment(.leading)
        ForEach(sides, id: \.self) {
          Text(name($0)).lineLimit(1).minimumScaleFactor(0.7)
        }
      }
      .font(.footnote)
      .foregroundStyle(.palette(.secondaryText))
      if counts.count == sides.count {
        row("Cards", counts.map(\.cards))
        row("Coins", counts.map(\.coins))
        row("7 of Coins", counts.map { $0.hasSettebello ? 1 : 0 })
        row("Primiera", counts.map(\.primiera))
        HStack(alignment: .top, spacing: sides.count == 2 ? 16 : 10) {
          ForEach(sides, id: \.self) { primiera(of: $0, view) }
        }
        // Otherwise the grid gives the cards hardly any height.
        .fixedSize(horizontal: false, vertical: true)
        .gridCellColumns(sides.count + 1)
        row("Scopas", counts.map(\.scopas), winnerOnly: false)
        Divider()
        row(
          "Points",
          counts.indices.map { index in
            counts[index].points(against: counts.indices.filter { $0 != index }.map { counts[$0] })
          }, winnerOnly: false
        )
        .font(.headline)
      }
    }
    .monospacedDigit()
    .panel()
  }

  /// The cards that count, with a gap for a suit that the side has not taken.
  private func primiera(of side: Player, _ view: ScopaRules.PlayerView) -> some View {
    let isMe = side == mySide
    let best = ScopaRules.primieraCards(in: view.taken[side] ?? [])
    let suits: [Suit] = [.diamonds, .hearts, .spades, .clubs]
    let names = suits.compactMap { best[$0] }.scopaNames
    return VStack(alignment: alignment(side), spacing: 4) {
      Text(name(side))
        .font(.footnote)
        .foregroundStyle(.palette(.secondaryText))
        .lineLimit(1)
      HStack(spacing: 3) {
        ForEach(suits, id: \.self) { suit in
          Group {
            if let card = best[suit] {
              ScopaCardView(card: card)
            } else {
              RoundedRectangle(cornerRadius: 6)
                .strokeBorder(.palette(.line), lineWidth: 1)
                .aspectRatio(1 / ScopaCardView.height, contentMode: .fit)
            }
          }
          .frame(maxWidth: 44 * page.scale)
        }
      }
    }
    .accessibilityElement()
    .accessibilityLabel("Primiera cards, \(isMe ? "you" : name(side))")
    .accessibilityValue(names.isEmpty ? "none" : names)
    .accessibilityIdentifier(
      isMe ? "my-primiera" : side == sides[1] ? "opponent-primiera" : "third-primiera")
  }

  /// The higher number, which gets the point, is bold.
  private func row(
    _ title: String, _ numbers: [Int], winnerOnly: Bool = true
  ) -> some View {
    let most = numbers.max() ?? 0
    let hasWinner = winnerOnly && numbers.count(where: { $0 == most }) == 1
    let spoken = zip(sides, numbers).map { "\($0 == mySide ? "you" : name($0)) \($1)" }
    return GridRow {
      Text(title)
        .accessibilityLabel("\(title): \(spoken.joined(separator: ", "))")
        .accessibilityIdentifier("round-\(title.lowercased())")
      ForEach(sides.indices, id: \.self) { index in
        Text("\(numbers[index])")
          .fontWeight(hasWinner && numbers[index] == most ? .bold : nil)
          .accessibilityHidden(true)
      }
    }
  }

  @ViewBuilder private func nextRound(_ view: ScopaRules.PlayerView) -> some View {
    if view.isReady {
      ProgressView("Waiting for \(seats.waitingName)…")
    } else {
      Button("Next round") { match.play(.nextRound) }
        .buttonStyle(.gameProminent)
        .disabled(match.isMovePending)
        .accessibilityIdentifier("next-round")
    }
  }

  // MARK: Texts

  private func count(_ number: Int, _ word: String) -> String {
    number == 1 ? "1 \(word)" : "\(number) \(word)s"
  }

  private func points(_ number: Int) -> String { count(number, "point") }

  private func status(_ view: ScopaRules.PlayerView) -> String {
    if match.outcome != nil { return "Game over" }
    if view.result != nil { return "The round is over" }
    return seats.turn(of: view.turn)
  }

  private func describe(_ play: ScopaRules.Play) -> String {
    let name = play.player == match.me ? "You" : seats.name(play.player)
    let taken = play.taken.isEmpty ? "" : " and took the \(play.taken.scopaNames)"
    return "\(play.isScopa ? "Scopa! " : "")\(name) played the \(play.card.scopaName)\(taken)."
  }
}
