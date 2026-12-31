import SwiftUI
import WavelengthRules

/// Half a circle from one end of the scale to the other, with the target and the needle.
struct WavelengthDial: View {
  /// Nil for who must not know it yet.
  let target: Place?
  let needle: Place?
  /// Nil when the needle cannot be moved.
  let onMove: ((Place) -> Void)?

  private static let hub: CGFloat = 14

  var body: some View {
    GeometryReader { proxy in
      let centre = CGPoint(x: proxy.size.width / 2, y: proxy.size.height - Self.hub)
      let radius = min(centre.x, centre.y)
      Canvas { context, _ in
        context.fill(
          wedge(0, 100, centre, radius), with: .color(Color(.tableTop)))
        if let target { draw(target, centre, radius, in: context) }
        if let needle { draw(needle: needle, centre, radius, in: context) }
      }
      .contentShape(.rect)
      .gesture(
        DragGesture(minimumDistance: 0).onChanged { value in
          onMove?(place(at: value.location, centre))
        },
        isEnabled: onMove != nil)
    }
    .aspectRatio(1.85, contentMode: .fit)
  }

  // MARK: Places

  /// Clockwise from the right, as the y axis points down. The left end is at half a turn.
  private func angle(_ value: Double) -> Angle { .degrees(180 + value * 1.8) }

  private func point(_ value: Double, _ centre: CGPoint, _ distance: CGFloat) -> CGPoint {
    let angle = angle(value).radians
    return CGPoint(x: centre.x + cos(angle) * distance, y: centre.y + sin(angle) * distance)
  }

  private func place(at point: CGPoint, _ centre: CGPoint) -> Place {
    let (x, y) = (point.x - centre.x, centre.y - point.y)
    // Below the dial, the nearer end.
    guard y > 0 else { return Place(x < 0 ? 0 : 100) }
    return Place(Int(((1 - atan2(y, x) / .pi) * 100).rounded()))
  }

  // MARK: Drawing

  private func wedge(
    _ start: Double, _ end: Double, _ centre: CGPoint, _ radius: CGFloat
  ) -> Path {
    Path { path in
      path.move(to: centre)
      path.addArc(
        center: centre, radius: radius, startAngle: angle(start), endAngle: angle(end),
        clockwise: false)
      path.closeSubpath()
    }
  }

  private func draw(
    _ target: Place, _ centre: CGPoint, _ radius: CGFloat, in context: GraphicsContext
  ) {
    let middle = Double(target.value)
    // From the outside in, so that each zone covers the middle of the one before.
    for (points, distance) in WavelengthRules.zones.reversed() {
      // Half a step more, as the needle stands on whole numbers.
      let reach = Double(distance) + 0.5
      let path = wedge(max(0, middle - reach), min(100, middle + reach), centre, radius)
      context.fill(path, with: .color(Color(points == 4 ? .whitePiece : .ball)))
      context.stroke(path, with: .color(Color(.blackPiece)), lineWidth: 1)
    }
    for (value, points) in [(-12.5, 2), (-6.5, 3), (0, 4), (6.5, 3), (12.5, 2)] {
      context.draw(
        Text("\(points)").font(.system(size: radius * 0.1, weight: .bold))
          .foregroundStyle(Color(.blackPiece)),
        at: point(middle + value, centre, radius * 0.9))
    }
  }

  private func draw(
    needle: Place, _ centre: CGPoint, _ radius: CGFloat, in context: GraphicsContext
  ) {
    let line = Path { path in
      path.move(to: centre)
      path.addLine(to: point(Double(needle.value), centre, radius * 0.8))
    }
    let hub = Path(
      ellipseIn: CGRect(x: centre.x, y: centre.y, width: 0, height: 0)
        .insetBy(dx: -Self.hub + 2, dy: -Self.hub + 2))
    // Dark around light, to be seen on everything.
    for (colour, width) in [(Palette.blackPiece, 8.0), (.whitePiece, 4)] {
      context.stroke(
        line, with: .color(Color(colour)), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }
    context.fill(hub, with: .color(Color(.whitePiece)))
    context.stroke(hub, with: .color(Color(.blackPiece)), lineWidth: 2)
  }
}
