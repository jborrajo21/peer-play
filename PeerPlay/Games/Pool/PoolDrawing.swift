import PoolRules
import SwiftUI

/// Draws the table and what is on it. The colours are those of real balls, in light and dark mode.
struct PoolDrawing {
  /// The frame around the cloth, in widths of the table.
  static let frame = 0.075
  static let ratio = (PoolTable.width + 2 * frame) / (PoolTable.length + 2 * frame)

  private static let colours: [UInt32] = [
    0xF2B705, 0x1F4FBF, 0xD62828, 0x5B2A86, 0xF07F1B, 0x1C7C45, 0x7A1F2B,
  ]

  let scale: CGFloat

  init(width: CGFloat) { scale = width / (PoolTable.width + 2 * Self.frame) }

  func point(_ place: Vector) -> CGPoint {
    CGPoint(x: (place.x + Self.frame) * scale, y: (place.y + Self.frame) * scale)
  }

  func place(_ point: CGPoint) -> Vector {
    Vector(point.x / scale - Self.frame, point.y / scale - Self.frame)
  }

  private func circle(_ centre: Vector, _ radius: Double) -> Path {
    let (centre, radius) = (point(centre), radius * scale)
    return Path(
      ellipseIn: CGRect(
        x: centre.x - radius, y: centre.y - radius, width: 2 * radius, height: 2 * radius))
  }

  private func line(_ start: Vector, _ end: Vector) -> Path {
    Path { path in
      path.move(to: point(start))
      path.addLine(to: point(end))
    }
  }

  func drawTable(in context: GraphicsContext, size: CGSize) {
    context.fill(
      Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 0.07 * scale),
      with: .color(Color(.batHandle)))
    let corner = point(.zero)
    context.fill(
      Path(
        CGRect(
          x: corner.x, y: corner.y, width: PoolTable.width * scale,
          height: PoolTable.length * scale)), with: .color(Color(.tableTop)))
    let faint = GraphicsContext.Shading.color(Color(.onTableTop).opacity(0.35))
    context.stroke(
      line(Vector(0, PoolTable.headLine), Vector(PoolTable.width, PoolTable.headLine)), with: faint,
      lineWidth: 1)
    context.fill(circle(PoolTable.footSpot, 0.008), with: faint)
    for pocket in PoolTable.pockets {
      let circle = circle(pocket.centre, pocket.radius)
      context.fill(circle, with: .color(.black))
      context.stroke(circle, with: .color(Color(.onTableTop)), lineWidth: 1)
    }
  }

  func draw(_ balls: PoolTable.Balls, in context: GraphicsContext) {
    for number in balls.numbers {
      if let place = balls[number] {
        Self.drawBall(
          number, at: point(place), radius: PoolTable.radius * scale,
          outline: Color(.onTableTop), in: context)
      }
    }
  }

  /// Dark balls need the outline, as they hardly differ from the cloth.
  static func drawBall(
    _ number: Int, at centre: CGPoint, radius: CGFloat, outline: Color, in context: GraphicsContext
  ) {
    func circle(_ radius: CGFloat) -> Path {
      Path(
        ellipseIn: CGRect(
          x: centre.x - radius, y: centre.y - radius, width: 2 * radius, height: 2 * radius))
    }
    let colour = colour(of: number)
    let isStriped = number > 8
    context.fill(circle(radius), with: .color(isStriped ? .white : colour))
    if isStriped {
      var band = context
      band.clip(to: circle(radius))
      band.fill(
        Path(
          CGRect(
            x: centre.x - radius, y: centre.y - radius * 0.62, width: 2 * radius,
            height: 1.24 * radius)), with: .color(colour))
    }
    context.stroke(circle(radius - 0.5), with: .color(outline), lineWidth: 1)
    guard number > 0 else { return }
    context.fill(circle(radius * 0.56), with: .color(.white))
    context.draw(
      Text("\(number)").font(.system(size: radius * 0.86, weight: .bold)).foregroundStyle(.black),
      at: centre)
  }

  private static func colour(of number: Int) -> Color {
    guard number != 0 else { return .white }
    guard number != 8 else { return Color(white: 0.08) }
    let value = colours[(number - 1) % 8]
    return Color(
      red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255,
      blue: Double(value & 0xFF) / 255)
  }

  /// Where the shot goes: to the first ball or cushion, and then a little further.
  func drawAim(
    from cueBall: Vector, angle: Double, power: Double, spin: Vector, on balls: PoolTable.Balls,
    targets: [Int], in context: GraphicsContext
  ) {
    let way = Vector(cos(angle), sin(angle))
    let contact = PoolTable.firstContact(from: cueBall, angle: angle, on: balls)
    // A ball that must not be hit first.
    let isFoul = contact.ball.map { !targets.contains($0) } ?? false
    let shading = GraphicsContext.Shading.color(isFoul ? Color(.ball) : .white)
    context.stroke(line(cueBall, contact.place), with: shading, lineWidth: 1.5)
    context.stroke(circle(contact.place, PoolTable.radius), with: shading, lineWidth: 1.5)
    if isFoul {
      let arm = Vector(PoolTable.radius, PoolTable.radius) * 0.7
      context.stroke(
        line(contact.place - arm, contact.place + arm), with: shading, lineWidth: 1.5)
    } else if let number = contact.ball, let ball = balls[number] {
      let between = ball - contact.place
      let direction = between / max((between * between).sum().squareRoot(), 0.001)
      let push = (way * direction).sum()
      context.stroke(
        line(ball, ball + direction * (PoolTable.radius + 0.25 * push)), with: shading,
        lineWidth: 1.5)
      // What is left for the cue ball goes across, and spin takes it on or back.
      context.stroke(
        line(contact.place, contact.place + (way - direction * push) * 0.2 + way * (0.15 * spin.y)),
        with: .color(.white.opacity(0.6)), lineWidth: 1)
    }
    let tip = cueBall - way * (PoolTable.radius + 0.015 + 0.16 * power)
    context.stroke(
      line(tip, tip - way * 0.75), with: .color(.black.opacity(0.5)),
      style: StrokeStyle(lineWidth: 0.024 * scale, lineCap: .round))
    context.stroke(
      line(tip, tip - way * 0.75), with: .color(Color(red: 0.87, green: 0.72, blue: 0.5)),
      style: StrokeStyle(lineWidth: 0.017 * scale, lineCap: .round))
  }

  /// Around the cue ball while it can be placed.
  func drawPlacing(at place: Vector, in context: GraphicsContext) {
    context.stroke(
      circle(place, PoolTable.radius * 1.9), with: .color(.white),
      style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
  }
}
