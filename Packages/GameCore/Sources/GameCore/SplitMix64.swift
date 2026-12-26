/// A seeded generator that gives the same results on every phone.
///
/// It deliberately does not conform to `RandomNumberGenerator`: the standard library's
/// shuffling and range algorithms may change between OS versions, and two phones can run
/// different ones.
public struct SplitMix64: Codable, Equatable, Sendable {
  private var state: UInt64

  public init(seed: UInt64) {
    state = seed
  }

  public mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }

  /// A uniformly distributed value in `0..<bound`.
  public mutating func next(below bound: Int) -> Int {
    precondition(bound > 0, "bound must be positive")
    let size = UInt64(bound)
    // Reject the values that would make small results slightly more likely.
    let threshold = (0 &- size) % size
    while true {
      let value = next()
      if value >= threshold { return Int(value % size) }
    }
  }

  public mutating func shuffle<Element>(_ items: inout [Element]) {
    guard items.count > 1 else { return }
    for index in stride(from: items.count - 1, to: 0, by: -1) {
      items.swapAt(index, next(below: index + 1))
    }
  }
}
