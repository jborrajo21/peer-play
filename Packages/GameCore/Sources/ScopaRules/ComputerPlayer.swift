import GameCore

extension ScopaRules: ComputerPlayable {
  /// What it takes stays on the table for a moment anyway.
  public static func isQuick(_ move: Move) -> Bool { true }

  public static func computerMove(
    in view: PlayerView, for player: Player, difficulty: Difficulty,
    using generator: inout SplitMix64
  ) -> Move? {
    if view.result != nil {
      let scores = Player.allCases.map { view.scores[$0] ?? 0 }
      let isOver = scores.max()! >= pointsToWin && scores[0] != scores[1]
      return view.isReady || isOver ? nil : .nextRound
    }
    guard view.round > 0, view.turn == player else { return nil }
    let plays = view.plays
    switch difficulty {
    case .easy:
      // Often does not look at what is best.
      if generator.chance(0.6) { return generator.pick(plays) }
      return generator.best(of: plays) { gain($0, on: view.table) }
    case .medium: return generator.best(of: plays) { gain($0, on: view.table) }
    case .hard:
      // The cards nobody has shown yet. Some are in the other hand.
      let known = Set(view.myHand + view.table + view.taken.values.flatMap { $0 })
      let unknown = Card.italianDeck.filter { !known.contains($0) }
      return generator.best(of: plays) {
        gain($0, on: view.table)
          - reply(to: $0, on: view.table, from: unknown, holding: view.opponentCardCount)
      }
    }
  }

  /// About how many points the cards bring.
  private static func gain(_ move: Move, on table: [Card]) -> Double {
    guard case .play(let card, let taking) = move, !taking.isEmpty else { return 0 }
    let cards = (taking + [card]).reduce(0.0) { $0 + worth($1) }
    return cards + (taking.count == table.count ? 1 : 0)
  }

  private static func worth(_ card: Card) -> Double {
    let primiera: Double =
      switch card.rank {
      case .seven: 0.3
      case .six: 0.12
      case .ace: 0.06
      default: 0
      }
    return 0.05 + primiera + (card.isCoin ? 0.12 : 0) + (card == .settebello ? 0.8 : 0)
  }

  /// What the other player's best answer brings on average, over all hands they may have.
  private static func reply(
    to move: Move, on table: [Card], from unknown: [Card], holding count: Int
  ) -> Double {
    guard case .play(let card, let taking) = move, count > 0 else { return 0 }
    let left = taking.isEmpty ? table + [card] : table.filter { !taking.contains($0) }
    let gains = unknown.map { card in
      captures(with: card, from: left).map { gain(.play(card, taking: $0), on: left) }.max() ?? 0
    }.sorted(by: >)
    // From the best card down: how likely it is in the hand, with none of the better ones.
    var (total, noneYet) = (0.0, 1.0)
    for (index, gain) in gains.enumerated() where noneYet > 0 {
      let chance = min(1, Double(count) / Double(gains.count - index))
      total += noneYet * chance * gain
      noneYet *= 1 - chance
    }
    return total
  }
}
