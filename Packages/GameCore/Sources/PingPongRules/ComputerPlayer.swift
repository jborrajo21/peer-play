import GameCore

/// Moves the bat of the computer, with the speed and the mistakes of a person.
public struct ComputerPingPongPlayer: Sendable {
  /// In widths per second.
  let speed: Double
  /// How far it can misjudge the ball. Beyond the size of the bat it misses.
  let error: Double
  private var generator: SplitMix64
  /// The rally's number of hits when `aim` was chosen. Zero is the serve.
  private var judged: Int?
  private var aim = 0.0
  private var sinceServe = 0.0

  public init(difficulty: Difficulty, seed: UInt64) {
    (speed, error) =
      switch difficulty {
      case .easy: (0.7, 0.19)
      case .medium: (1.1, 0.14)
      case .hard: (1.9, 0.105)
      }
    generator = SplitMix64(seed: seed)
  }

  /// Where to move the bat in the next `seconds`.
  public mutating func target(on table: PingPongTable, after seconds: Double) -> Vector {
    var target = table.goodTarget
    switch table.ball {
    case nil: judged = nil
    case .resting:
      if judged != 0 { (judged, aim, sinceServe) = (0, generator.error(0.09), 0) }
      sinceServe += seconds
      // Gives the other player time to get ready.
      if sinceServe < 1 { target = Vector(0.5, 0.79) } else { target.x += aim }
    case .incoming:
      if judged != table.hits {
        judged = table.hits
        // Long rallies are fast, and harder for everyone.
        aim = generator.error(error * (1 + 0.03 * Double(min(table.hits, 30))))
      }
      target.x += aim
    }
    let way = target - table.bat
    let length = max(PingPongTable.length(way), 0.001)
    return table.bat + way * min(1, speed * seconds / length)
  }
}
