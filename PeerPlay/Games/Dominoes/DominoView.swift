import DominoesRules
import SwiftUI

/// One domino, standing up. White with dark pips in light and dark mode, like a real one.
struct DominoView: View {
  let top: Int
  let bottom: Int

  init(_ tile: DominoesRules.Tile) { (top, bottom) = (tile.low, tile.high) }

  init(_ placed: DominoesRules.Placed) { (top, bottom) = (placed.left, placed.right) }

  /// Where pips go in a grid of three by three, counted from the top left.
  private static let pips: [[Int]] = [
    [], [4], [2, 6], [2, 4, 6], [0, 2, 6, 8], [0, 2, 4, 6, 8], [0, 2, 3, 5, 6, 8],
  ]

  var body: some View {
    Canvas { context, size in
      let width = size.width
      let gap = width * 0.03
      let shape = Path(
        roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: gap, dy: gap),
        cornerRadius: width * 0.16)
      let ink = GraphicsContext.Shading.color(Color(.blackPiece))
      context.fill(shape, with: .color(Color(.whitePiece)))
      context.stroke(shape, with: ink, lineWidth: max(1, width * 0.035))
      context.fill(
        Path(
          CGRect(
            x: width * 0.16, y: width - width * 0.015, width: width * 0.68, height: width * 0.03)),
        with: ink)
      for (half, number) in [top, bottom].enumerated() {
        for pip in Self.pips[number] {
          let centre = CGPoint(
            x: width * (0.26 + 0.24 * CGFloat(pip % 3)),
            y: width * (CGFloat(half) + 0.26 + 0.24 * CGFloat(pip / 3)))
          let radius = width * 0.09
          context.fill(
            Path(
              ellipseIn: CGRect(
                x: centre.x - radius, y: centre.y - radius, width: 2 * radius, height: 2 * radius)),
            with: ink)
        }
      }
    }
    .aspectRatio(0.5, contentMode: .fit)
    .accessibilityHidden(true)
  }
}

extension DominoesRules.Tile {
  var name: String { isDouble ? "double \(low)" : "\(low) \(high)" }
}
