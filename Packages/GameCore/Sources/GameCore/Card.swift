public enum Suit: String, Codable, CaseIterable, Sendable {
  case clubs, diamonds, hearts, spades

  public var isRed: Bool { self == .diamonds || self == .hearts }
}

public enum Rank: Int, Codable, CaseIterable, Comparable, Sendable {
  case two = 2
  case three, four, five, six, seven, eight, nine, ten, jack, queen, king, ace

  public static func < (left: Rank, right: Rank) -> Bool { left.rawValue < right.rawValue }
}

public struct Card: Codable, Hashable, Sendable {
  public let rank: Rank
  public let suit: Suit

  public init(_ rank: Rank, of suit: Suit) {
    self.rank = rank
    self.suit = suit
  }

  /// All 52 cards, always in the same order.
  public static let deck = Suit.allCases.flatMap { suit in
    Rank.allCases.map { Card($0, of: suit) }
  }

  public static func shuffledDeck(using generator: inout SplitMix64) -> [Card] {
    var cards = deck
    generator.shuffle(&cards)
    return cards
  }
}
