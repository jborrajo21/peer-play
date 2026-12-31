import GameCore
import PeerKit
import ScopaRules
import SwiftUI

struct ScopaView: View {
  let match: Match<ScopaRules>
  let opponent: String
  /// The card being played, while the player chooses what it takes.
  @State private var choosing: Card?

  var body: some View {
    if let view = match.view, view.round > 0 {
      GamePage(spacing: 16) {
        Group {
          Text("Round \(view.round) · First to \(ScopaRules.pointsToWin) points")
            .font(.footnote)
            .foregroundStyle(.palette(.secondaryText))
          HStack(alignment: .top) {
            score(match.me, view)
            Spacer()
            score(match.me.other, view)
          }
          if let result = view.result {
            table(of: result, view).playArea()
          } else {
            VStack(spacing: 8) {
              table(view).playArea()
              Text(view.deckCount == 0 ? "Last cards" : "\(view.deckCount) cards to deal")
                .font(.footnote)
                .foregroundStyle(.palette(.secondaryText))
            }
          }
          VStack(spacing: 4) {
            Text(status(view))
              .font(.headline)
              .accessibilityIdentifier("status")
            Text(view.lastPlay.map(describe) ?? " ")
              .font(.subheadline)
              .foregroundStyle(.palette(.secondaryText))
              .lineLimit(2...)
          }
          .multilineTextAlignment(.center)
          if view.result == nil {
            hand(view)
          } else if match.outcome == nil {
            nextRound(view)
          }
        }
        .padding(.horizontal, Spacing.text)
      }
      .confirmationDialog("What do you take?", isPresented: isChoosing, titleVisibility: .visible) {
        if let choosing {
          ForEach(ScopaRules.captures(with: choosing, from: view.table), id: \.self) { cards in
            Button(cards.scopaNames) { match.play(.play(choosing, taking: cards)) }
          }
        }
      }
      .sensoryFeedback(.impact, trigger: view.lastPlay)
      .onChange(of: view.lastPlay) { _, play in
        choosing = nil
        guard match.outcome == nil, view.result != nil || play?.player != match.me else { return }
        // After a new deal, nothing has been played yet.
        let text = [play.map(describe), status(view)].compactMap { $0 }.joined(separator: " ")
        AccessibilityNotification.Announcement(text).post()
      }
    } else {
      ProgressView("Dealing…")
    }
  }

  private var isChoosing: Binding<Bool> {
    Binding(get: { choosing != nil }, set: { if !$0 { choosing = nil } })
  }

  // MARK: Table

  private func score(_ player: Player, _ view: ScopaRules.PlayerView) -> some View {
    let isMe = player == match.me
    let taken = view.taken[player]?.count ?? 0
    let scopas = view.scopas[player] ?? 0
    return VStack(alignment: isMe ? .leading : .trailing, spacing: 2) {
      Text(isMe ? "You" : opponent)
      Text(points(view.scores[player] ?? 0))
        .font(.headline.monospacedDigit())
        .accessibilityIdentifier(isMe ? "my-points" : "opponent-points")
      Text("\(taken) taken" + (scopas == 0 ? "" : " · \(count(scopas, "scopa"))"))
        .font(.footnote.monospacedDigit())
        .foregroundStyle(.palette(.secondaryText))
    }
    .multilineTextAlignment(isMe ? .leading : .trailing)
    .accessibilityElement(children: .combine)
  }

  private func table(_ view: ScopaRules.PlayerView) -> some View {
    // Two rows are always there, so that the hand stays where it is.
    ZStack {
      CentredGrid(columns: 5) {
        ForEach(0..<10, id: \.self) { _ in
          Color.clear.aspectRatio(1 / 1.4, contentMode: .fit)
        }
      }
      .accessibilityHidden(true)
      if view.table.isEmpty {
        Text("The table is empty")
          .foregroundStyle(.palette(.secondaryText))
      }
      CentredGrid(columns: view.table.count > 10 ? 6 : 5) {
        ForEach(view.table, id: \.self) { card in
          ScopaCardView(card: card)
            .accessibilityIdentifier("table-\(card.scopaValue)-\(card.suit.rawValue)")
            .overlay {
              // What the other player has just put down.
              if card == view.lastPlay?.card, view.lastPlay?.player != match.me {
                RoundedRectangle(cornerRadius: 10).strokeBorder(.palette(.highlight), lineWidth: 3)
              }
            }
            .transition(.scale(scale: 0.8).combined(with: .opacity))
        }
      }
    }
    .animation(.snappy, value: view.table)
  }

  // MARK: Hand

  private func hand(_ view: ScopaRules.PlayerView) -> some View {
    let isMyTurn = view.turn == match.me && !match.isMovePending
    return HStack(spacing: 12) {
      ForEach(view.myHand, id: \.self) { card in
        let options = ScopaRules.captures(with: card, from: view.table)
        Button {
          if options.count > 1 {
            choosing = card
          } else {
            match.play(.play(card, taking: options.first ?? []))
          }
        } label: {
          ScopaCardView(card: card, width: 84)
            .overlay {
              if isMyTurn, !options.isEmpty {
                RoundedRectangle(cornerRadius: 12).strokeBorder(.palette(.accent), lineWidth: 3)
              }
            }
        }
        .buttonStyle(CardButtonStyle())
        .disabled(!isMyTurn)
        .accessibilityLabel(card.scopaName)
        .accessibilityHint(hint(options))
        .accessibilityIdentifier("hand-\(card.scopaValue)-\(card.suit.rawValue)")
      }
    }
    .frame(height: 84 * 1.4)
    .animation(.snappy, value: view.myHand)
  }

  private func hint(_ options: [[Card]]) -> String {
    switch options.count {
    case 0: "Takes nothing"
    case 1: "Takes \(options[0].scopaNames)"
    default: "Takes one of \(options.count) choices"
    }
  }

  // MARK: Result

  private func table(
    of result: [Player: ScopaRules.Count], _ view: ScopaRules.PlayerView
  ) -> some View {
    let mine = result[match.me]
    let theirs = result[match.me.other]
    return Grid(horizontalSpacing: 12, verticalSpacing: 10) {
      GridRow {
        Text("This round").gridColumnAlignment(.leading)
        Text("You")
        Text(opponent).lineLimit(1)
      }
      .font(.footnote)
      .foregroundStyle(.palette(.secondaryText))
      if let mine, let theirs {
        row("Cards", mine.cards, theirs.cards)
        row("Coins", mine.coins, theirs.coins)
        row("7 of Coins", mine.hasSettebello ? 1 : 0, theirs.hasSettebello ? 1 : 0)
        row("Primiera", mine.primiera, theirs.primiera)
        row("Scopas", mine.scopas, theirs.scopas, winnerOnly: false)
        Divider()
        row(
          "Points", mine.points(against: theirs), theirs.points(against: mine), winnerOnly: false
        )
        .font(.headline)
      }
    }
    .monospacedDigit()
    .panel()
  }

  /// The higher number, which gets the point, is bold.
  private func row(
    _ title: String, _ mine: Int, _ theirs: Int, winnerOnly: Bool = true
  ) -> some View {
    GridRow {
      Text(title)
        .accessibilityLabel("\(title): you \(mine), \(opponent) \(theirs)")
        .accessibilityIdentifier("round-\(title.lowercased())")
      Text("\(mine)")
        .fontWeight(winnerOnly && mine > theirs ? .bold : nil)
        .accessibilityHidden(true)
      Text("\(theirs)")
        .fontWeight(winnerOnly && theirs > mine ? .bold : nil)
        .accessibilityHidden(true)
    }
  }

  @ViewBuilder private func nextRound(_ view: ScopaRules.PlayerView) -> some View {
    if view.isReady {
      ProgressView("Waiting for \(opponent)…")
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
    return view.turn == match.me ? "Your turn" : "\(opponent)’s turn"
  }

  private func describe(_ play: ScopaRules.Play) -> String {
    let name = play.player == match.me ? "You" : opponent
    let taken = play.taken.isEmpty ? "" : " and took the \(play.taken.scopaNames)"
    return "\(play.isScopa ? "Scopa! " : "")\(name) played the \(play.card.scopaName)\(taken)."
  }
}
