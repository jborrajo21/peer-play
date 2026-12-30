import GameCore

extension CrazyEightsRules: ComputerPlayable {
  public static func computerMove(
    in view: PlayerView, for player: Player, difficulty: Difficulty,
    using generator: inout SplitMix64
  ) -> Move? {
    guard view.turn == player else { return nil }
    let playable = view.myHand.filter { isPlayable($0, on: view.topCard, suit: view.suit) }
    if playable.isEmpty { return view.canDraw ? .draw : view.canPass ? .pass : nil }
    func count(_ suit: Suit, without card: Card) -> Int {
      view.myHand.count { $0.suit == suit && $0 != card && $0.rank != .eight }
    }
    func play(_ card: Card?) -> Move? {
      guard let card else { return nil }
      guard card.rank == .eight else { return .play(card, suit: nil) }
      let suit =
        difficulty == .easy
        ? generator.pick(Suit.allCases)
        : generator.best(of: Suit.allCases) { Double(count($0, without: card)) }
      return .play(card, suit: suit)
    }
    switch difficulty {
    case .easy:
      // Sometimes misses that a card fits.
      if view.canDraw, generator.chance(0.35) { return .draw }
      return play(generator.pick(playable))
    case .medium: return play(generator.pick(playable))
    case .hard:
      // Eights always fit, so they are worth keeping.
      let others = playable.filter { $0.rank != .eight }
      return play(
        generator.best(of: others.isEmpty ? playable : others) { card in
          // Leaves as many cards as possible that fit on this one.
          let next = view.myHand.count {
            $0 != card && $0.rank != .eight && ($0.suit == card.suit || $0.rank == card.rank)
          }
          return Double(next)
        })
    }
  }
}
