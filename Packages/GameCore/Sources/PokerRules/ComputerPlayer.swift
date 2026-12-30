import GameCore

extension PokerRules: ComputerPlayable {
  /// How many ways the cards could go on that the computer tries before a decision.
  static let computerSamples = 400

  public static func computerMove(
    in view: PlayerView, for player: Player, difficulty: Difficulty,
    using generator: inout SplitMix64
  ) -> Move? {
    if view.result != nil {
      let isOver = view.stacks.values.contains(0)
      return view.isReady || isOver ? nil : .nextHand
    }
    guard view.turn == player, view.myCards.count == 2 else { return nil }
    let passive: Move = view.toCall > 0 ? .call : .check
    let bigBlind = 2 * view.smallBlind
    let pot = view.pot + view.bets.values.reduce(0, +)
    /// Bets a part of what the pot would be after calling.
    func raise(_ part: Double) -> Move {
      guard let limits = view.raiseLimits else { return passive }
      let size = Int(part * Double(pot + view.toCall))
      let total = view.bets[player.other, default: 0] + size
      return .raise(to: min(max(total, limits.lowerBound), limits.upperBound))
    }

    if difficulty == .easy {
      // Calls nearly everything, and raises for fun.
      if view.toCall > 0, generator.chance(view.toCall > 5 * bigBlind ? 0.35 : 0.1) { return .fold }
      return generator.chance(0.08) ? raise(0.5) : passive
    }

    let isHard = difficulty == .hard
    // A player who bets a lot usually has something. Good players count on that.
    let pressure = Double(view.toCall) / Double(max(1, pot))
    let isRaised = view.toCall > 0 && (!view.board.isEmpty || view.toCall >= bigBlind)
    let strongest = isHard && isRaised ? min(0.75, 0.2 + pressure) : 0
    let equity = chanceToWin(view, against: strongest, using: &generator)
    let price = Double(view.toCall) / Double(pot + max(1, view.toCall))

    if view.toCall > 0 {
      if equity > (isHard ? 0.7 : 0.8), generator.chance(isHard ? 0.8 : 0.5) {
        return raise(isHard ? 0.8 : 0.5)
      }
      return equity > price + (isHard ? 0.02 : 0.08) ? .call : .fold
    }
    if equity > (isHard ? 0.57 : 0.72) {
      // Checks a strong hand now and then, so that a check says little.
      return isHard && generator.chance(0.12) ? .check : raise(isHard ? 0.7 : 0.5)
    }
    // Bluffs with the worst hands, which lose nothing by it.
    if isHard, equity < 0.4, generator.chance(0.28) { return raise(0.6) }
    return passive
  }

  /// How often this hand would win if all cards came out. Leaves out this part of the other
  /// player's weakest hands.
  static func chanceToWin(
    _ view: PlayerView, against strongest: Double, using generator: inout SplitMix64
  ) -> Double {
    let known = Set(view.myCards + view.board)
    var unknown = Card.deck.filter { !known.contains($0) }
    var results: [(strength: HandValue, high: Int, points: Double)] = []
    results.reserveCapacity(computerSamples)
    let missing = 5 - view.board.count
    for _ in 0..<computerSamples {
      // Only the first cards need to be shuffled.
      for index in 0..<2 + missing {
        unknown.swapAt(index, index + generator.next(below: unknown.count - index))
      }
      let theirs = Array(unknown[0..<2])
      let board = view.board + unknown[2..<2 + missing]
      let (mine, other) = (HandValue(best: view.myCards + board), HandValue(best: theirs + board))
      let points = mine > other ? 1.0 : mine == other ? 0.5 : 0
      let ranks = theirs.map(\.rank.rawValue)
      results.append(
        (HandValue(best: theirs + view.board), ranks.reduce(0, +) + (ranks.max() ?? 0), points))
    }
    results.sort { ($0.strength, $0.high) < ($1.strength, $1.high) }
    let kept = results.suffix(max(1, Int(Double(results.count) * (1 - strongest))))
    return kept.reduce(0) { $0 + $1.points } / Double(kept.count)
  }
}
