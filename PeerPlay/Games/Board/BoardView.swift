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
  /// The squares of a move that is chosen but not played yet.
  var planned: Set<Square> = []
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
    .clipShape(.rect(cornerRadius: 6))
    .aspectRatio(1, contentMode: .fit)
    .padding(.horizontal, Spacing.board)
    .playArea()
  }

  private func cell(_ square: Square) -> some View {
    let isDark = (square.row + square.column).isMultiple(of: 2)
    return Button {
      onTap(square)
    } label: {
      ZStack {
        Rectangle().fill(.palette(isDark ? .boardDark : .boardLight))
        if lastMove.contains(square) { Rectangle().fill(.palette(.highlight).opacity(0.6)) }
        if planned.contains(square) {
          Rectangle().fill(.palette(.warning).opacity(Palette.plannedOpacity))
          Rectangle().strokeBorder(.palette(.warning), lineWidth: 3)
        }
        if selected == square {
          Rectangle().fill(.palette(.highlight))
          Rectangle().strokeBorder(.palette(.accent), lineWidth: 3)
        }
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
    if planned.contains(square) { return "\(contents), planned move" }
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
          Circle().strokeBorder(Color.black.opacity(0.4), lineWidth: size * 0.08)
        } else {
          Circle().fill(Color.black.opacity(0.4)).padding(size * 0.35)
        }
      }
      .frame(width: size, height: size)
    }
  }
}
