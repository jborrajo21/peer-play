import GameCore

/// What a hand of blackjack is worth.
public struct HandTotal: Codable, Equatable, Sendable {
  /// Aces count 11 as long as that is not too much, and otherwise 1.
  public let total: Int
  /// An ace counts 11, so another card cannot be too much.
  public let isSoft: Bool
  /// 21 with the first two cards, which beats any other 21.
  public let isBlackjack: Bool

  public var isBust: Bool { total > 21 }

  public init(_ cards: [Card]) {
    let low = cards.reduce(0) { $0 + $1.lowPoints }
    isSoft = low <= 11 && cards.contains { $0.rank == .ace }
    total = isSoft ? low + 10 : low
    isBlackjack = total == 21 && cards.count == 2
  }

  /// Higher wins. All hands above 21 are equally bad.
  var strength: Int { isBust ? 0 : isBlackjack ? 22 : total }
}

extension Card {
  /// Pictures count 10, and an ace 1.
  var lowPoints: Int { rank == .ace ? 1 : min(rank.rawValue, 10) }
}
