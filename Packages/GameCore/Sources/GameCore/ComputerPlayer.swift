/// How well the computer plays.
public enum Difficulty: String, Codable, CaseIterable, Sendable {
  case easy, medium, hard
}

/// A game that the computer can play. It gets the same view as a person, so it cannot cheat.
public protocol ComputerPlayable: GameRules {
  /// Nil if there is nothing for `player` to do now.
  static func computerMove(
    in view: PlayerView, for player: Player, difficulty: Difficulty,
    using generator: inout SplitMix64
  ) -> Move?

  /// Whether the other player sees at once what this move does, so that the computer does not
  /// have to wait long before it.
  static func isQuick(_ move: Move) -> Bool
}

extension ComputerPlayable {
  public static func isQuick(_ move: Move) -> Bool { false }
}

extension SplitMix64 {
  /// From 0 up to, but not including, 1.
  public mutating func fraction() -> Double { Double(next() >> 11) / Double(1 << 53) }

  /// True with this probability.
  public mutating func chance(_ probability: Double) -> Bool { fraction() < probability }

  /// From `-size` to `size`, most often near zero.
  public mutating func error(_ size: Double) -> Double {
    (fraction() + fraction() - 1) * size
  }

  /// Nil only if there is nothing to choose from.
  public mutating func pick<Element>(_ items: [Element]) -> Element? {
    items.isEmpty ? nil : items[next(below: items.count)]
  }

  /// The item with the highest value. Chance decides between equals.
  public mutating func best<Element>(
    of items: [Element], _ value: (Element) -> Double
  ) -> Element? {
    let values = items.map(value)
    guard let most = values.max() else { return nil }
    return pick(zip(items, values).filter { $0.1 == most }.map(\.0))
  }
}
