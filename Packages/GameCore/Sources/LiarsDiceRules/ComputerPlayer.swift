import GameCore

extension LiarsDiceRules: ComputerPlayable {
  public static func computerMove(
    in view: PlayerView, for player: Player, difficulty: Difficulty,
    using generator: inout SplitMix64
  ) -> Move? {
    if view.reveal != nil { return view.isReady ? nil : .nextRound }
    guard view.turn == player, view.totalDice > 0 else { return nil }
    let bids = (1...view.totalDice).flatMap { count in
      (1...6).map { Bid(count: count, face: $0) }
    }.filter { isLegal($0, after: view.bid, totalDice: view.totalDice) }

    switch difficulty {
    case .easy:
      // Looks only at the number of dice, and hardly at its own.
      if let bid = view.bid, bids.isEmpty || bid.count * 2 > view.totalDice {
        return bids.isEmpty || generator.chance(0.8)
          ? .callLiar : generator.pick(bids).map(Move.bid)
      }
      return generator.pick(Array(bids.prefix(8))).map(Move.bid)
    case .medium, .hard:
      let isHard = difficulty == .hard
      // What a bid is worth: the chance not to lose a die over it.
      func worth(_ bid: Bid) -> Double {
        let truth = chance(of: bid, view, believing: isHard ? view.bid : nil)
        guard isHard else { return truth }
        // The other player does not know these dice, and calls when a bid seems unlikely.
        let expected = chance(of: bid.count, dice: view.totalDice)
        let isCalled = min(max(1.1 - 1.5 * expected, 0.05), 0.95)
        return isCalled * truth + (1 - isCalled) * (0.45 + 0.25 * truth)
      }
      let choice = generator.best(of: bids, worth)
      if let bid = view.bid {
        let isLie = 1 - chance(of: bid, view, believing: isHard ? bid : nil)
        if choice.map({ worth($0) < isLie }) ?? true { return .callLiar }
      }
      return choice.map(Move.bid)
    }
  }

  /// The chance that a bid is true, knowing this player's dice. `claim` is a bid of the other
  /// player, who probably has some of the dice it names.
  private static func chance(of bid: Bid, _ view: PlayerView, believing claim: Bid?) -> Double {
    let mine = view.myDice.count { $0 == bid.face }
    let hidden = view.totalDice - view.myDice.count
    let missing = bid.count - mine
    guard let claim, claim.face == bid.face, hidden > 0 else {
      return chance(of: missing, dice: hidden)
    }
    // Three times out of five the claim means one more of them than usual.
    return 0.4 * chance(of: missing, dice: hidden)
      + 0.6 * chance(of: missing - 1, dice: hidden - 1)
  }

  /// The chance that at least `count` of `dice` unknown dice show a certain face.
  static func chance(of count: Int, dice: Int) -> Double {
    if count <= 0 { return 1 }
    if count > dice { return 0 }
    // The first one either shows it or not.
    return chance(of: count - 1, dice: dice - 1) / 6 + chance(of: count, dice: dice - 1) * 5 / 6
  }
}
