import SwiftUI

/// A domino for lists of games, because the system has no such symbol. It grows with the text.
struct DominoIcon: View {
  @ScaledMetric private var height = 22.0

  var body: some View {
    DominoIconShape()
      .fill(style: FillStyle(eoFill: true))
      .frame(width: height * 0.56, height: height)
      .rotationEffect(.degrees(20))
  }
}

/// A three above a two. The line and the pips are holes.
private struct DominoIconShape: Shape {
  func path(in rect: CGRect) -> Path {
    let width = rect.width
    var path = Path(roundedRect: rect, cornerRadius: width * 0.2)
    path.addRect(
      CGRect(
        x: rect.minX + width * 0.14, y: rect.midY - width * 0.045, width: width * 0.72,
        height: width * 0.09))
    let half = rect.height / 2
    let pips = [(0.26, 0.24), (0.5, 0.5), (0.74, 0.76), (0.74, 1.27), (0.26, 1.73)]
    for (x, y) in pips {
      let radius = width * 0.105
      path.addEllipse(
        in: CGRect(
          x: rect.minX + x * width - radius, y: rect.minY + y * half - radius,
          width: 2 * radius, height: 2 * radius))
    }
    return path
  }
}
