import GameCore

/// What the player has tapped so far. Taps that lead to no allowed move change nothing.
public struct ScopaChoice: Equatable, Sendable {
  /// The card in the hand to play.
  public private(set) var card: Card?
  /// The cards on the table to take with it. They can be tapped before the card in the hand too.
  public private(set) var taking: [Card] = []

  public init() {}

  /// Returns the move once it is complete.
  public mutating func tapHand(_ tapped: Card, in view: ScopaRules.PlayerView) -> ScopaRules.Move? {
    guard view.myHand.contains(tapped) else { return nil }
    if card == tapped {
      self = .init()
      return nil
    }
    card = tapped
    if !isPossible(taking, in: view) { taking = [] }
    return finished(in: view)
  }

  /// Taps a card on the table, or with nil the table itself.
  public mutating func tapTable(
    _ tapped: Card?, in view: ScopaRules.PlayerView
  ) -> ScopaRules.Move? {
    if let card, ScopaRules.captures(with: card, from: view.table).isEmpty {
      // It takes nothing, so any tap on the table puts it there.
      self = .init()
      return .play(card, taking: [])
    }
    guard let tapped, view.table.contains(tapped) else { return nil }
    if taking.contains(tapped) {
      taking.removeAll { $0 == tapped }
      return nil
    }
    if isPossible(taking + [tapped], in: view) {
      taking.append(tapped)
    } else if isPossible([tapped], in: view) {
      // Changes to another way of taking.
      taking = [tapped]
    }
    return finished(in: view)
  }

  /// Whether some allowed move takes all of these cards.
  private func isPossible(_ cards: [Card], in view: ScopaRules.PlayerView) -> Bool {
    (card.map { [$0] } ?? view.myHand).contains { card in
      ScopaRules.captures(with: card, from: view.table).contains { Set(cards).isSubset(of: $0) }
    }
  }

  private mutating func finished(in view: ScopaRules.PlayerView) -> ScopaRules.Move? {
    guard let card, !taking.isEmpty,
      ScopaRules.captures(with: card, from: view.table).contains(where: { Set($0) == Set(taking) })
    else { return nil }
    defer { self = .init() }
    return .play(card, taking: taking)
  }
}
