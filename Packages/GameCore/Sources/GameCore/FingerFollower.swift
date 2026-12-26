/// A paddle or bat that follows a finger, in steps much shorter than a frame.
///
/// The finger's place is only known once a frame, or less often. Moving there in the first step
/// and then waiting would make the speed at the moment of a hit a matter of luck, so each
/// frame's way is spread over its steps, and the speed is that of the last 50 milliseconds.
public struct FingerFollower: Equatable, Sendable {
  private static let remembered = 0.05

  /// May also be set when something is in the way.
  public var position: SIMD2<Double>
  private let step: Double
  private let maximumSpeed: Double
  /// The latest positions, oldest first.
  private var trail: [SIMD2<Double>] = []

  public init(position: SIMD2<Double>, step: Double, maximumSpeed: Double) {
    (self.position, self.step, self.maximumSpeed) = (position, step, maximumSpeed)
  }

  /// Takes one step. `stepsLeft` counts this one and those that follow with the same target.
  public mutating func move(towards target: SIMD2<Double>, stepsLeft: Int) {
    trail.append(position)
    let count = max(1, Int((Self.remembered / step).rounded()))
    if trail.count > count { trail.removeFirst(trail.count - count) }
    let way = target - position
    let length = (way * way).sum().squareRoot()
    guard length > 0 else { return }
    let longest = min(maximumSpeed * step, length / Double(max(1, stepsLeft)))
    position += way * (longest / length)
  }

  public var velocity: SIMD2<Double> {
    guard let oldest = trail.first else { return .zero }
    return (position - oldest) / (Double(trail.count) * step)
  }
}
