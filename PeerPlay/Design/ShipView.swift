import SwiftUI

/// A ship seen from above, pointing right or down, with one hull across all its squares.
struct ShipView: View {
  let length: Int
  let isVertical: Bool
  let cellSize: CGFloat
  var hull = Color.shipHull
  var deck = Color.shipDeck

  var body: some View {
    let long = cellSize * CGFloat(length)
    ZStack {
      HullShape().fill(hull)
      HullShape().inset(by: cellSize * 0.09).fill(deck)
      HStack(spacing: 0) {
        ForEach(0..<length, id: \.self) { index in
          fitting(index).frame(width: cellSize, height: cellSize)
        }
      }
    }
    .frame(width: long, height: cellSize)
    .rotationEffect(.degrees(isVertical ? 90 : 0))
    .frame(width: isVertical ? cellSize : long, height: isVertical ? long : cellSize)
  }

  /// A bridge in the middle, and guns that point away from it.
  @ViewBuilder private func fitting(_ index: Int) -> some View {
    let middle = length / 2
    if index == middle, length > 2 {
      RoundedRectangle(cornerRadius: cellSize * 0.1)
        .fill(hull)
        .frame(width: cellSize * 0.62, height: cellSize * 0.34)
    } else {
      let points: CGFloat = index < middle && length > 2 ? -1 : 1
      ZStack {
        Capsule().fill(hull)
          .frame(width: cellSize * 0.34, height: cellSize * 0.08)
          .offset(x: points * cellSize * 0.2)
        Circle().fill(hull).frame(width: cellSize * 0.3)
      }
    }
  }
}

/// A round stern on the left and a pointed bow on the right.
struct HullShape: InsettableShape {
  var inset: CGFloat = 0

  func inset(by amount: CGFloat) -> HullShape { HullShape(inset: inset + amount) }

  func path(in rect: CGRect) -> Path {
    let margin = rect.height * 0.1
    let rect = rect.insetBy(dx: margin / 2 + inset, dy: margin + inset)
    let bow = min(rect.height * 1.15, rect.width * 0.5)
    let stern = rect.height * 0.32
    return Path { path in
      path.move(to: CGPoint(x: rect.minX + stern, y: rect.minY))
      path.addLine(to: CGPoint(x: rect.maxX - bow, y: rect.minY))
      path.addQuadCurve(
        to: CGPoint(x: rect.maxX, y: rect.midY),
        control: CGPoint(x: rect.maxX - bow * 0.3, y: rect.minY))
      path.addQuadCurve(
        to: CGPoint(x: rect.maxX - bow, y: rect.maxY),
        control: CGPoint(x: rect.maxX - bow * 0.3, y: rect.maxY))
      path.addLine(to: CGPoint(x: rect.minX + stern, y: rect.maxY))
      path.addQuadCurve(
        to: CGPoint(x: rect.minX, y: rect.maxY - stern),
        control: CGPoint(x: rect.minX, y: rect.maxY))
      path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + stern))
      path.addQuadCurve(
        to: CGPoint(x: rect.minX + stern, y: rect.minY),
        control: CGPoint(x: rect.minX, y: rect.minY))
      path.closeSubpath()
    }
  }
}
