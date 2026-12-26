import Foundation

/// Turns gravity, as the phone measures it, into a push on the marble.
///
/// Gravity is in the phone's own directions: x to the right, y to the top of the screen, and
/// z out of the screen. It is measured against how the phone was held when calibrating, so
/// that people can play lying, sitting or standing.
public struct Tilt: Equatable, Sendable {
  /// Reached at 25 degrees.
  public static let maximumAcceleration = 2.4
  private static let maximumAngle = 25 * Double.pi / 180
  /// Hands are never quite still.
  private static let deadZone = 1 * Double.pi / 180

  private let pitch: Double
  private let roll: Double

  public init(calibratedAt gravity: SIMD3<Double>) {
    (pitch, roll) = (Self.pitch(gravity), Self.roll(gravity))
  }

  /// `y` is positive towards the player, as on the board.
  public func acceleration(for gravity: SIMD3<Double>) -> SIMD2<Double> {
    func push(_ angle: Double) -> Double {
      guard abs(angle) > Self.deadZone else { return 0 }
      let limited = min(max(angle, -Self.maximumAngle), Self.maximumAngle)
      return limited / Self.maximumAngle * Self.maximumAcceleration
    }
    let turned = (Self.pitch(gravity) - pitch).remainder(dividingBy: 2 * .pi)
    return SIMD2(push(Self.roll(gravity) - roll), push(turned))
  }

  /// 0 when lying flat, and 90 degrees when upright.
  private static func pitch(_ gravity: SIMD3<Double>) -> Double { atan2(-gravity.y, -gravity.z) }

  /// Positive when the right side is lower.
  private static func roll(_ gravity: SIMD3<Double>) -> Double {
    asin(min(max(gravity.x, -1), 1))
  }
}
