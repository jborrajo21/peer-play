import GameCore

/// Scopa is played with the 40 cards from ace to seven, jack, knight and king. The Italian suits
/// coins, cups, swords and clubs are stored as diamonds, hearts, spades and clubs, and the knight
/// as a queen.
extension Card {
  public static let italianDeck = deck.filter { ![.eight, .nine, .ten].contains($0.rank) }

  public static let settebello = Card(.seven, of: .diamonds)

  /// From 1 for an ace to 10 for a king.
  public var scopaValue: Int {
    switch rank {
    case .ace: 1
    case .jack: 8
    case .queen: 9
    case .king: 10
    default: rank.rawValue
    }
  }

  public var isCoin: Bool { suit == .diamonds }

  /// What it counts for the primiera, which has an order of its own.
  public var primieraValue: Int {
    switch rank {
    case .seven: 21
    case .six: 18
    case .ace: 16
    case .five: 15
    case .four: 14
    case .three: 13
    case .two: 12
    default: 10
    }
  }
}
