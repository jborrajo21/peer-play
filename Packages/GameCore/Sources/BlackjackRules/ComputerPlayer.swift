import GameCore

extension BlackjackRules: ComputerPlayable {
  public static func computerMove(
    in view: PlayerView, for player: Player, difficulty: Difficulty,
    using generator: inout SplitMix64
  ) -> Move? {
    if view.result != nil {
      let isOver = view.scores.values.contains { $0 >= pointsToWin }
      return view.isReady || isOver ? nil : .nextRound
    }
    guard !view.isDone, view.myCards.count >= 2 else { return nil }
    guard view.canHit else { return .stand }
    let hand = HandTotal(view.myCards)
    switch difficulty {
    case .easy:
      // Has no plan: often stops far too early, or goes too far.
      return hand.total >= 9 + generator.next(below: 12) ? .stand : .hit
    case .medium:
      // Aims for 17 like the bank in a casino, but is not always sure.
      return hand.total >= 15 + generator.next(below: 5) ? .stand : .hit
    case .hard:
      let odds = Odds(view)
      let stand = odds.standing(hand.strength)
      let hit = odds.hitting(hand)
      if view.canDouble, 2 * odds.doubling(hand) > max(stand, hit) { return .double }
      return hit > stand ? .hit : .stand
    }
  }

  /// What to expect from the cards that are not known yet.
  struct Odds {
    /// How likely the next card is to have 1 to 10 points.
    private let chances: [(points: Int, chance: Double)]
    /// How likely the other player ends with each strength.
    let opponent: [Double]

    init(_ view: PlayerView) {
      let known = Set(view.myCards + [view.opponentFirstCard].compactMap { $0 })
      let unknown = Card.deck.filter { !known.contains($0) }
      let chances = (1...10).map { points in
        (
          points,
          Double(unknown.filter { $0.lowPoints == points }.count) / Double(unknown.count)
        )
      }
      var ends = [Double](repeating: 0, count: 23)
      /// Most people stop at 17.
      func play(_ low: Int, _ hasAce: Bool, _ count: Int, _ chance: Double) {
        let total = hasAce && low <= 11 ? low + 10 : low
        if count >= 2, total >= 17 {
          ends[total > 21 ? 0 : total == 21 && count == 2 ? 22 : total] += chance
          return
        }
        for (points, next) in chances where next > 0 {
          play(low + points, hasAce || points == 1, count + 1, chance * next)
        }
      }
      if let card = view.opponentFirstCard {
        play(card.lowPoints, card.rank == .ace, 1, 1)
      } else {
        play(0, false, 0, 1)
      }
      self.chances = chances
      opponent = ends
    }

    /// How much more often this strength wins than it loses.
    func standing(_ strength: Int) -> Double {
      opponent[..<strength].reduce(0, +) - opponent[(strength + 1)...].reduce(0, +)
    }

    func hitting(_ hand: HandTotal) -> Double {
      after(hand) { low, hasAce in best(low, hasAce) }
    }

    /// One more card, and no choice after it.
    func doubling(_ hand: HandTotal) -> Double {
      after(hand) { low, hasAce in standing(Self.strength(low, hasAce)) }
    }

    private func after(_ hand: HandTotal, _ value: (Int, Bool) -> Double) -> Double {
      // An ace that counts 1 makes no difference any more.
      let low = hand.isSoft ? hand.total - 10 : hand.total
      return chances.reduce(0) {
        $0 + $1.chance * value(low + $1.points, hand.isSoft || $1.points == 1)
      }
    }

    private func best(_ low: Int, _ hasAce: Bool) -> Double {
      let strength = Self.strength(low, hasAce)
      let stand = standing(strength)
      // At 21 or more it is over.
      if strength == 0 || strength == 21 { return stand }
      let hit = chances.reduce(0) {
        $0 + $1.chance * best(low + $1.points, hasAce || $1.points == 1)
      }
      return max(stand, hit)
    }

    private static func strength(_ low: Int, _ hasAce: Bool) -> Int {
      low > 21 ? 0 : hasAce && low <= 11 ? low + 10 : low
    }
  }
}
