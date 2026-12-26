import GameCore
import SwiftUI

/// An 8x8 board for any game played by tapping squares.
struct BoardView<Piece: View>: View {
  let layout: BoardLayout
  let selected: Square?
  let targets: Set<Square>
  let lastMove: Set<Square>
  /// Pieces worth pointing out, such as those that must capture.
  var hints: Set<Square> = []
  /// What VoiceOver says is on a square, or nil if it is empty.
  let describe: (Square) -> String?
  let onTap: (Square) -> Void
  @ViewBuilder let piece: (Square) -> Piece

  var body: some View {
    Grid(horizontalSpacing: 0, verticalSpacing: 0) {
      ForEach(0..<8, id: \.self) { row in
        GridRow {
          ForEach(0..<8, id: \.self) { column in
            cell(layout.square(atRow: row, column: column))
          }
        }
      }
    }
    .aspectRatio(1, contentMode: .fit)
    .accessibilityElement(children: .contain)
  }

  private func cell(_ square: Square) -> some View {
    let isDark = (square.row + square.column).isMultiple(of: 2)
    return Button {
      onTap(square)
    } label: {
      ZStack {
        Rectangle().fill(isDark ? Color.boardDark : .boardLight)
        if lastMove.contains(square) { Rectangle().strokeBorder(Color.yellow, lineWidth: 3) }
        if selected == square { Rectangle().fill(Color.green.opacity(0.55)) }
        piece(square)
        if hints.contains(square), selected == nil { TargetMark(isOccupied: true) }
        if targets.contains(square) { TargetMark(isOccupied: describe(square) != nil) }
      }
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityElement()
    .accessibilityLabel(square.name)
    .accessibilityValue(value(of: square))
    .accessibilityAddTraits(selected == square ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction { onTap(square) }
    .accessibilityIdentifier("square-\(square.row)-\(square.column)")
  }

  private func value(of square: Square) -> String {
    let contents = describe(square) ?? "empty"
    return targets.contains(square) ? "\(contents), can move here" : contents
  }
}

/// A dot on an empty square, or a ring around a piece that can be taken.
private struct TargetMark: View {
  let isOccupied: Bool

  var body: some View {
    GeometryReader { proxy in
      let size = proxy.size.width
      Group {
        if isOccupied {
          Circle().strokeBorder(Color.black.opacity(0.55), lineWidth: size * 0.08)
        } else {
          Circle().fill(Color.black.opacity(0.55)).padding(size * 0.35)
        }
      }
      .frame(width: size, height: size)
    }
  }
}

extension Color {
  static let boardDark = Color(red: 0.45, green: 0.57, blue: 0.63)
  static let boardLight = Color(red: 0.90, green: 0.92, blue: 0.90)
}
