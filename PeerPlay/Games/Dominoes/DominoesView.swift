import DominoesRules
import GameCore
import PeerKit
import SwiftUI

struct DominoesView: View {
  let match: Match<DominoesRules>
  let seats: Seats
  @State private var choice = DominoesChoice()
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.page) private var page

  var body: some View {
    if let view = match.view, view.round > 0 {
      GamePage(spacing: 14) {
        Group {
          Text(
            "Round \(view.round) · First to "
              + "\(DominoesRules.pointsToWin(for: seats.players.count)) points"
              + (hasPile ? " · \(view.pileCount) in the pile" : "")
          )
          .multilineTextAlignment(.center)
          .font(.footnote)
          .foregroundStyle(.palette(.secondaryText))
          HStack(alignment: .top, spacing: 12) {
            ForEach(seats.sides, id: \.self) { side in
              score(side, view)
              if side != seats.sides.last { Spacer(minLength: 0) }
            }
          }
          table(view).playArea()
          if let result = view.result {
            summary(of: result, view)
          } else {
            action(view)
            hand(view)
          }
        }
        .padding(.horizontal, Spacing.text)
      }
      .sensoryFeedback(.impact, trigger: view.row)
      .onChange(of: view.steps) { _, steps in
        choice = .init()
        guard match.outcome == nil else { return }
        // After a new deal, nothing has happened yet.
        var text = [steps.last.map(describe), status(view)].compactMap { $0 }
        if let last = steps.last, last.player == match.me, view.result == nil {
          // Which domino it was, and whether it fits.
          guard case .drew = last.action, let tile = view.myHand.last else { return }
          text = ["You drew \(tile.name)"] + (view.plays.isEmpty ? [] : ["It fits"])
        }
        AccessibilityNotification.Announcement(text.joined(separator: ". ")).post()
      }
    } else {
      ProgressView("Shuffling…")
    }
  }

  // MARK: Table

  /// Four have all the dominoes.
  private var hasPile: Bool { seats.players.count < 4 }

  /// How many dominoes a side still has. In a pair, this player's own can be seen anyway.
  private func countText(_ side: Player, _ view: DominoesRules.PlayerView) -> String {
    let members = seats.members(of: side)
    guard members.count > 1 else {
      let count = view.tileCounts[side] ?? 0
      return count == 1 ? "1 domino" : "\(count) dominoes"
    }
    return members.filter { $0 != match.me }
      .map { "\(seats.name($0)) \(view.tileCounts[$0] ?? 0)" }.joined(separator: " · ")
  }

  private func score(_ side: Player, _ view: DominoesRules.PlayerView) -> some View {
    let isMe = side == seats.mySide
    return VStack(alignment: seats.alignment(of: side), spacing: 2) {
      Text(seats.name(ofSide: side)).lineLimit(1).minimumScaleFactor(0.7)
      Text(points(view.scores[side] ?? 0))
        .font(.headline.monospacedDigit())
        .accessibilityIdentifier(
          isMe ? "my-points" : side == seats.sides[1] ? "opponent-points" : "third-points")
      Text(countText(side, view))
        .font(.footnote.monospacedDigit())
        .foregroundStyle(.palette(.secondaryText))
    }
    .accessibilityElement(children: .combine)
  }

  private func table(_ view: DominoesRules.PlayerView) -> some View {
    let layout = DominoLayout(view.row)
    return GeometryReader { proxy in
      // It gets smaller as the row grows, but never larger than this.
      let unit = min(
        proxy.size.width / max(layout.bounds.width + 0.4, 10),
        proxy.size.height / max(layout.bounds.height + 0.4, 5))
      let middle = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
      ZStack {
        RoundedRectangle(cornerRadius: 20).fill(.palette(.tableTop))
        ForEach(Array(zip(view.row.tiles, layout.places)), id: \.0.tile) { placed, place in
          DominoView(placed)
            .frame(width: unit, height: 2 * unit)
            .rotationEffect(.radians(atan2(-place.direction.dx, place.direction.dy)))
            .position(
              x: middle.x + (place.centre.x - layout.bounds.midX) * unit,
              y: middle.y + (place.centre.y - layout.bounds.midY) * unit
            )
            .transition(.scale(scale: 1.4).combined(with: .opacity))
        }
      }
      .contentShape(.rect)
      .onTapGesture { location in
        guard isMyTurn(view), let end = nearestEnd(to: location, layout, unit, middle) else {
          return
        }
        play(choice.tapTable(end, in: view))
      }
    }
    // Lower on an iPad, where two rows of dominoes must fit below it.
    .aspectRatio(page.isLarge ? 1.5 : 1.3, contentMode: .fit)
    .animation(reduceMotion ? nil : .snappy, value: view.row)
    .accessibilityElement()
    .accessibilityLabel("Table")
    .accessibilityValue(spoken(view))
    .accessibilityIdentifier("table")
  }

  private func nearestEnd(
    to location: CGPoint, _ layout: DominoLayout, _ unit: CGFloat, _ middle: CGPoint
  ) -> DominoesRules.End? {
    guard let first = layout.places.first, let last = layout.places.last else { return nil }
    func distance(_ place: DominoLayout.Place) -> CGFloat {
      hypot(
        middle.x + (place.centre.x - layout.bounds.midX) * unit - location.x,
        middle.y + (place.centre.y - layout.bounds.midY) * unit - location.y)
    }
    return distance(first) < distance(last) ? .left : .right
  }

  private func spoken(_ view: DominoesRules.PlayerView) -> String {
    let pile = hasPile ? ", \(view.pileCount) in the pile" : ""
    guard let left = view.row.number(at: .left), let right = view.row.number(at: .right) else {
      return "Empty\(pile)"
    }
    return "\(left) at the left end, \(right) at the right end, "
      + "\(view.row.tiles.count) dominoes\(pile)"
  }

  // MARK: Hand

  private func isMyTurn(_ view: DominoesRules.PlayerView) -> Bool {
    view.turn == match.me && view.result == nil && !match.isMovePending
  }

  private func play(_ move: DominoesRules.Move?) {
    if let move { match.play(move) }
  }

  /// The status, or the only thing that a player without a fitting domino can do.
  private func action(_ view: DominoesRules.PlayerView) -> some View {
    ZStack {
      if view.turn == match.me, view.plays.isEmpty {
        Button(view.pileCount > 0 ? "Draw (\(view.pileCount) left)" : "Pass") {
          play(view.pileCount > 0 ? .draw : .pass)
        }
        .buttonStyle(.gameProminent)
        .disabled(match.isMovePending)
        .accessibilityIdentifier("draw-or-pass")
      } else {
        Text(status(view))
          .font(.headline)
          .accessibilityIdentifier("status")
      }
    }
    .frame(minHeight: 48)
  }

  private func hand(_ view: DominoesRules.PlayerView) -> some View {
    // Nobody can have more than 21.
    let columns = view.myHand.count <= 7 ? 7 : max(10, (view.myHand.count + 1) / 2)
    return ZStack(alignment: .top) {
      if hasPile {
        // Two rows are always there, so that nothing moves while the player draws.
        CentredGrid(columns: 10) {
          ForEach(0..<20, id: \.self) { _ in Color.clear.aspectRatio(0.5, contentMode: .fit) }
        }
        .accessibilityHidden(true)
      }
      dominoes(view, columns: columns)
    }
    .frame(maxWidth: 380 * page.scale)
    .animation(reduceMotion ? nil : .snappy, value: view.myHand)
    .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: choice)
  }

  private func dominoes(_ view: DominoesRules.PlayerView, columns: Int) -> some View {
    CentredGrid(columns: columns) {
      ForEach(view.myHand, id: \.self) { tile in
        let isChosen = choice.tile == tile
        Button {
          if isMyTurn(view) { play(choice.tapHand(tile, in: view)) }
        } label: {
          DominoView(tile)
        }
        .buttonStyle(CardButtonStyle())
        .offset(y: isChosen ? -12 : 0)
        .accessibilityLabel(tile.name)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityActions {
          // For VoiceOver, which cannot tap a place on the table.
          if isMyTurn(view), view.row.ends(for: tile).count == 2 {
            Button("Play at the left end") { match.play(.play(tile, at: .left)) }
            Button("Play at the right end") { match.play(.play(tile, at: .right)) }
          }
        }
        .accessibilityIdentifier("hand-\(tile.low)-\(tile.high)")
        .transition(.scale(scale: 0.8).combined(with: .opacity))
      }
    }
  }

  // MARK: Result

  /// Smaller when more hands have to fit.
  private var leftWidth: CGFloat { (seats.isPair ? 22 : 17) * page.scale }

  @ViewBuilder private func summary(
    of result: DominoesRules.Result, _ view: DominoesRules.PlayerView
  ) -> some View {
    VStack(spacing: 10) {
      Text(text(of: result))
        .font(.headline)
        .multilineTextAlignment(.center)
        .accessibilityIdentifier("round-result")
      ForEach(seats.others + [match.me], id: \.self) { player in
        if let left = result.hands[player], !left.isEmpty {
          HStack(spacing: 8) {
            Text(player == match.me ? "You" : seats.name(player))
              .font(.footnote)
              .foregroundStyle(.palette(.secondaryText))
              .lineLimit(1)
            HStack(spacing: 3) {
              ForEach(left, id: \.self) {
                DominoView($0)
                  .frame(maxWidth: leftWidth, maxHeight: 2 * leftWidth)
              }
            }
          }
          .accessibilityElement()
          .accessibilityLabel(
            "\(player == match.me ? "You" : seats.name(player)) still had "
              + left.map(\.name).joined(separator: ", "))
        }
      }
    }
    if match.outcome == nil {
      if view.isReady {
        ProgressView("Waiting for \(seats.waitingName)…")
      } else {
        Button("Next round") { match.play(.nextRound) }
          .buttonStyle(.gameProminent)
          .disabled(match.isMovePending)
          .accessibilityIdentifier("next-round")
      }
    }
  }

  // MARK: Texts

  private func points(_ number: Int) -> String { number == 1 ? "1 point" : "\(number) points" }

  private func text(of result: DominoesRules.Result) -> String {
    guard let winner = result.winner else { return "Equal hands, no points" }
    let isSeveral = winner == seats.mySide || seats.members(of: winner).count > 1
    return "\(seats.name(ofSide: winner)) \(isSeveral ? "get" : "gets") \(points(result.points))"
  }

  private func status(_ view: DominoesRules.PlayerView) -> String {
    if match.outcome != nil { return "Game over" }
    if let result = view.result { return text(of: result) }
    let turn = seats.turn(of: view.turn)
    // Nothing on the table shows a pass.
    guard let last = view.steps.last, last.action == .passed, last.player != match.me else {
      return turn
    }
    return "\(seats.name(last.player)) passed. \(turn)"
  }

  private func describe(_ step: DominoesRules.Step) -> String {
    let name = step.player == match.me ? "You" : seats.name(step.player)
    return switch step.action {
    case .played(let tile, _): "\(name) played \(tile.name)"
    case .drew(let count): "\(name) drew \(count == 1 ? "a domino" : "\(count) dominoes")"
    case .passed: "\(name) passed"
    }
  }
}
