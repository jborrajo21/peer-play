import DotsAndBoxesRules
import GameCore
import PeerKit
import SwiftUI

struct DotsAndBoxesView: View {
  let match: Match<DotsAndBoxesRules>
  let myName: String
  let opponent: String

  var body: some View {
    if let view = match.view {
      GamePage(spacing: 20) {
        HStack(alignment: .firstTextBaseline) {
          score("You", match.me, view)
          Spacer()
          score(opponent, match.me.other, view)
        }
        .padding(.horizontal, Spacing.text)
        DotsBoard(
          view: view, me: match.me, initials: [match.me: myName, match.me.other: opponent],
          opponent: opponent
        ) { line in
          guard isMyTurn(view), !view.lines.contains(line) else { return }
          match.play(.init(line: line))
        }
        .padding(.horizontal, Spacing.board)
        .playArea()
        Text(status(view))
          .font(.headline)
          .multilineTextAlignment(.center)
          // Otherwise the board moves under the player's finger when the text changes.
          .lineLimit(2, reservesSpace: true)
          .accessibilityIdentifier("status")
      }
      .sensoryFeedback(.impact(weight: .light), trigger: view.lines)
      .onChange(of: view) { before, now in announce(before, now) }
    } else {
      ProgressView()
    }
  }

  private func score(
    _ name: String, _ player: Player, _ view: DotsAndBoxesRules.PlayerView
  ) -> some View {
    let isMe = player == match.me
    return VStack(alignment: isMe ? .leading : .trailing, spacing: 2) {
      Text(name).lineLimit(1)
      Text("\(view.score(of: player))")
        .font(.title.bold().monospacedDigit())
        .foregroundStyle(.palette(isMe ? .accent : .opponent))
        .accessibilityIdentifier(isMe ? "my-boxes" : "opponent-boxes")
    }
    .accessibilityElement(children: .combine)
  }

  private func isMyTurn(_ view: DotsAndBoxesRules.PlayerView) -> Bool {
    view.turn == match.me && match.outcome == nil && !match.isMovePending
  }

  private func status(_ view: DotsAndBoxesRules.PlayerView) -> String {
    if match.outcome != nil { return "Game over" }
    return isMyTurn(view) ? "Your turn" : "\(opponent)’s turn"
  }

  private func announce(
    _ before: DotsAndBoxesRules.PlayerView, _ now: DotsAndBoxesRules.PlayerView
  ) {
    // The result screen announces the end.
    guard match.outcome == nil, let line = now.lines.last, now.lines.count > before.lines.count
    else { return }
    let mine = now.score(of: match.me) - before.score(of: match.me)
    let theirs = now.score(of: match.me.other) - before.score(of: match.me.other)
    var parts: [String] = []
    if before.turn != match.me { parts.append("\(opponent) drew \(line.name)") }
    if mine > 0 { parts.append("You got \(mine == 1 ? "a box" : "2 boxes")") }
    if theirs > 0 { parts.append("\(opponent) got \(theirs == 1 ? "a box" : "2 boxes")") }
    parts.append(status(now))
    AccessibilityNotification.Announcement(parts.joined(separator: ". ")).post()
  }
}

private struct DotsBoard: View {
  let view: DotsAndBoxesRules.PlayerView
  let me: Player
  let initials: [Player: String]
  let opponent: String
  let onTap: (DotsAndBoxesRules.Line) -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// Around the outer dots, in lengths of a line.
  private static let margin = 0.22
  private static let length = CGFloat(DotsAndBoxesRules.size) + 2 * margin

  var body: some View {
    GeometryReader { proxy in
      let unit = proxy.size.width / Self.length
      ZStack(alignment: .topLeading) {
        ForEach(0..<DotsAndBoxesRules.boxCount, id: \.self) { box($0, unit) }
        ForEach(DotsAndBoxesRules.Line.all, id: \.self) { stroke($0, unit) }
        ForEach(0..<(DotsAndBoxesRules.size + 1), id: \.self) { row in
          ForEach(0..<(DotsAndBoxesRules.size + 1), id: \.self) { column in
            Circle()
              .fill(.palette(.text))
              .frame(width: unit * 0.17, height: unit * 0.17)
              .position(point(row, column, unit))
          }
        }
        ForEach(DotsAndBoxesRules.Line.all, id: \.self) { target($0, unit) }
      }
      .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: view)
    }
    .aspectRatio(1, contentMode: .fit)
  }

  private func point(_ row: Int, _ column: Int, _ unit: CGFloat) -> CGPoint {
    CGPoint(
      x: (CGFloat(column) + Self.margin) * unit, y: (CGFloat(row) + Self.margin) * unit)
  }

  private func middle(of line: DotsAndBoxesRules.Line, _ unit: CGFloat) -> CGPoint {
    let start = point(line.row, line.column, unit)
    return line.isHorizontal
      ? CGPoint(x: start.x + unit / 2, y: start.y) : CGPoint(x: start.x, y: start.y + unit / 2)
  }

  @ViewBuilder private func box(_ box: Int, _ unit: CGFloat) -> some View {
    if let owner = view.owners[box] {
      let corner = point(box / DotsAndBoxesRules.size, box % DotsAndBoxesRules.size, unit)
      let colour = Color(owner == me ? .accent : .opponent)
      Rectangle()
        .fill(colour.opacity(Palette.takenOpacity))
        .overlay {
          // So that colour is not the only difference.
          if owner == me {
            Image(systemName: "checkmark").font(.system(size: unit * 0.32, weight: .bold))
              .foregroundStyle(colour)
          } else {
            Text(initials[owner]?.first.map { String($0).uppercased() } ?? "")
              .font(.system(size: unit * 0.42, weight: .bold, design: .rounded))
              .foregroundStyle(colour)
          }
        }
        .frame(width: unit, height: unit)
        .position(x: corner.x + unit / 2, y: corner.y + unit / 2)
        .transition(.opacity)
        .accessibilityHidden(true)
    }
  }

  private func stroke(_ line: DotsAndBoxesRules.Line, _ unit: CGFloat) -> some View {
    let isDrawn = view.lines.contains(line)
    let isLast = view.lines.last == line
    let width = unit * (isDrawn ? 0.1 : 0.03)
    return Capsule()
      .fill(.palette(isLast ? .gate : isDrawn ? .text : .line))
      .frame(
        width: line.isHorizontal ? unit * 0.9 : width,
        height: line.isHorizontal ? width : unit * 0.9
      )
      .position(middle(of: line, unit))
      .accessibilityHidden(true)
  }

  /// The part of the board that is nearer to this line than to any other: a square on its corner,
  /// and next to the edge also what lies outside the dots.
  private func corners(of line: DotsAndBoxesRules.Line, _ unit: CGFloat) -> [CGPoint] {
    let size = DotsAndBoxesRules.size
    let middle = middle(of: line, unit)
    let (across, along) = line.isHorizontal ? (line.row, line.column) : (line.column, line.row)
    /// Lengths of a line from the middle, along the line and across it.
    func corner(_ along: CGFloat, _ across: CGFloat) -> CGPoint {
      let (x, y) = line.isHorizontal ? (along, across) : (across, along)
      return CGPoint(x: middle.x + x * unit, y: middle.y + y * unit)
    }
    func side(_ direction: CGFloat, isEdge: Bool) -> [CGPoint] {
      guard isEdge else { return [corner(0, direction / 2)] }
      // Lines that meet in a corner of the board share the square there.
      return [
        corner(along == 0 ? -0.5 - Self.margin : -0.5, direction * Self.margin),
        corner(along == size - 1 ? 0.5 + Self.margin : 0.5, direction * Self.margin),
      ]
    }
    return [corner(-0.5, 0)] + side(-1, isEdge: across == 0) + [corner(0.5, 0)]
      + side(1, isEdge: across == size).reversed()
  }

  /// Together these cover the whole board, so a tap always belongs to the nearest line.
  private func target(_ line: DotsAndBoxesRules.Line, _ unit: CGFloat) -> some View {
    let isDrawn = view.lines.contains(line)
    let corners = corners(of: line, unit)
    let area = Path { $0.addLines(corners) }.boundingRect
    let shape = Polygon(corners: corners.map { CGPoint(x: $0.x - area.minX, y: $0.y - area.minY) })
    return Button {
      onTap(line)
    } label: {
      Color.clear.contentShape(shape)
    }
    .buttonStyle(.plain)
    .frame(width: area.width, height: area.height)
    .contentShape(shape)
    .accessibilityElement()
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { onTap(line) }
    .accessibilityLabel(line.name)
    .accessibilityValue(isDrawn ? "drawn" : describeSides(of: line))
    .accessibilityIdentifier("line-\(line.index)")
    .position(x: area.midX, y: area.midY)
  }

  /// What a player sees at a glance: how many sides the boxes next to it have.
  private func describeSides(of line: DotsAndBoxesRules.Line) -> String {
    let drawn = Set(view.lines)
    let sides = line.boxes.map { box in
      DotsAndBoxesRules.sides[box].count(where: drawn.contains)
    }
    return "free, next to \(sides.count == 1 ? "a box" : "boxes") with "
      + sides.map(String.init).joined(separator: " and ") + " sides"
  }
}

private struct Polygon: Shape {
  let corners: [CGPoint]

  func path(in rect: CGRect) -> Path {
    Path { path in
      path.addLines(corners.map { CGPoint(x: rect.minX + $0.x, y: rect.minY + $0.y) })
      path.closeSubpath()
    }
  }
}

extension DotsAndBoxesRules.Line {
  /// Like "the line right of dot 2 in row 1".
  fileprivate var name: String {
    "the line \(isHorizontal ? "right of" : "below") dot \(column + 1) in row \(row + 1)"
  }
}
