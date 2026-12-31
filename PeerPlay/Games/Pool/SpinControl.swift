import PoolRules
import SwiftUI

/// The cue ball as the player sees it, with a dot where the cue will hit it.
struct SpinBall: View {
  let spin: Vector
  /// How far the dot can go from the middle, in radii of the ball.
  static let reach = 0.8

  var body: some View {
    GeometryReader { proxy in
      let radius = min(proxy.size.width, proxy.size.height) / 2
      ZStack {
        Circle().fill(.white)
        Path { path in
          path.move(to: CGPoint(x: radius, y: radius * 0.2))
          path.addLine(to: CGPoint(x: radius, y: radius * 1.8))
          path.move(to: CGPoint(x: radius * 0.2, y: radius))
          path.addLine(to: CGPoint(x: radius * 1.8, y: radius))
        }
        .stroke(.black.opacity(0.2), lineWidth: 1)
        Circle().strokeBorder(.palette(.secondaryText), lineWidth: 1)
        Circle().fill(.palette(.hit))
          .frame(width: radius * 0.34, height: radius * 0.34)
          .offset(x: spin.x * Self.reach * radius, y: -spin.y * Self.reach * radius)
      }
    }
    .aspectRatio(1, contentMode: .fit)
  }
}

/// Covers the table while the player chooses where to hit the ball. A touch next to the ball
/// closes it.
struct SpinPicker: View {
  @Binding var spin: Vector
  let onClose: () -> Void

  var body: some View {
    GeometryReader { proxy in
      let size = proxy.size.width * 0.68
      ZStack {
        Rectangle().fill(.black.opacity(0.45))
          .contentShape(.rect)
          .onTapGesture(perform: onClose)
        SpinBall(spin: spin)
          .frame(width: size, height: size)
          .contentShape(.circle)
          .gesture(
            DragGesture(minimumDistance: 0).onChanged { value in
              let place = Vector(value.location.x - size / 2, size / 2 - value.location.y)
              spin = Self.limited(place / (SpinBall.reach * size / 2))
            })
      }
    }
    .accessibilityElement()
    .accessibilityLabel("Where to hit the cue ball")
    .accessibilityValue(Self.describe(spin))
    .accessibilityIdentifier("spin-picker")
    // Instead of a touch in the middle, which would move the point there.
    .accessibilityAction(.default, onClose)
    .accessibilityAction(.escape, onClose)
    .accessibilityActions { Self.actions($spin) }
  }

  /// For VoiceOver, also on the small ball.
  @ViewBuilder static func actions(_ spin: Binding<Vector>) -> some View {
    Button("Hit higher") { spin.wrappedValue = limited(spin.wrappedValue + Vector(0, 0.5)) }
    Button("Hit lower") { spin.wrappedValue = limited(spin.wrappedValue - Vector(0, 0.5)) }
    Button("Hit further left") { spin.wrappedValue = limited(spin.wrappedValue - Vector(0.5, 0)) }
    Button("Hit further right") { spin.wrappedValue = limited(spin.wrappedValue + Vector(0.5, 0)) }
    Button("Hit the middle") { spin.wrappedValue = .zero }
  }

  /// Not outside the ball, and exactly in the middle if it is close.
  static func limited(_ spin: Vector) -> Vector {
    let size = (spin * spin).sum().squareRoot()
    return size < 0.1 ? .zero : size > 1 ? spin / size : spin
  }

  static func describe(_ spin: Vector) -> String {
    let parts = [
      spin.y > 0.1 ? "above" : spin.y < -0.1 ? "below" : nil,
      spin.x > 0.1 ? "right of" : spin.x < -0.1 ? "left of" : nil,
    ].compactMap { $0 }
    return parts.isEmpty ? "the middle" : "\(parts.joined(separator: " and ")) the middle"
  }
}
