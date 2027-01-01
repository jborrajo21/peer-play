import GameCore

extension DominoesRules: ComputerPlayable {
  /// How many ways the hidden dominoes could lie the computer tries out before a move.
  static let computerSamples = 40

  /// It may have to draw many times in a row.
  public static func isQuick(_ move: Move) -> Bool { move == .draw }

  public static func computerMove(
    in view: PlayerView, for player: Player, difficulty: Difficulty,
    using generator: inout SplitMix64
  ) -> Move? {
    if view.result != nil {
      let isOver = view.scores.values.contains { $0 >= pointsToWin }
      return view.isReady || isOver ? nil : .nextRound
    }
    guard view.round > 0, view.turn == player else { return nil }
    let plays = view.plays
    if plays.isEmpty { return view.pileCount > 0 ? .draw : .pass }
    if plays.count == 1 { return plays[0] }
    switch difficulty {
    case .easy: return generator.pick(plays)
    case .medium: return generator.best(of: plays, weight)
    case .hard:
      var totals = [Double](repeating: 0, count: plays.count)
      let hidden = Hidden(view, player)
      for _ in 0..<computerSamples {
        let start = hidden.sample(using: &generator)
        // The same chances for each move, so that only the move makes a difference.
        let seed = generator.next()
        for (index, play) in plays.enumerated() {
          var chance = SplitMix64(seed: seed)
          totals[index] += playOut(play, from: start, for: player, using: &chance)
        }
      }
      return zip(plays, totals).max { $0.1 < $1.1 }?.0
    }
  }

  /// Heavy dominoes first, because they cost points at the end, and doubles, because they fit in
  /// fewer places.
  private static func weight(_ move: Move) -> Double {
    guard case .play(let tile, _) = move else { return 0 }
    return Double(tile.pips) + (tile.isDouble ? 4 : 0)
  }

  /// Finishes the round with both playing simply. Returns the points for `player`.
  private static func playOut(
    _ move: Move, from start: State, for player: Player, using generator: inout SplitMix64
  ) -> Double {
    var state = start
    var next: Move? = move
    // Nobody can draw or play more often than there are dominoes.
    for _ in 0..<100 {
      guard state.result == nil, let move = next else { break }
      do { try apply(move, by: state.turn, to: &state) } catch { return 0 }
      let hand = state.hands[state.turn] ?? []
      let plays = hand.flatMap { tile in
        state.row.ends(for: tile).map { Move.play(tile, at: $0) }
      }
      next = generator.best(of: plays, weight) ?? (state.pile.isEmpty ? .pass : .draw)
    }
    guard let result = state.result, let winner = result.winner else { return 0 }
    // Winning a round with few points is worth something too.
    return (Double(result.points) + 5) * (winner == player ? 1 : -1)
  }

  /// What a player can know about the dominoes that they do not see.
  struct Hidden {
    private let view: PlayerView
    private let player: Player
    let unknown: [Tile]
    /// Numbers that the other player cannot have.
    let missing: Set<Int>

    init(_ view: PlayerView, _ player: Player) {
      (self.view, self.player) = (view, player)
      let seen = Set(view.myHand + view.row.tiles.map(\.tile))
      unknown = Tile.all.filter { !seen.contains($0) }
      var row = Row()
      var missing: Set<Int> = []
      for step in view.steps {
        switch step.action {
        case .played(let tile, let end): row.add(tile, at: end)
        case .drew:
          guard step.player != player else { continue }
          // Whoever draws until something fits has nothing else for these ends. The new ones may
          // have the numbers that were missing before.
          missing = Set(End.allCases.compactMap(row.number))
        case .passed:
          if step.player != player { missing.formUnion(End.allCases.compactMap(row.number)) }
        }
      }
      self.missing = missing
    }

    /// One way in which everything could be, as good as any other.
    func sample(using generator: inout SplitMix64) -> State {
      var tiles = unknown
      generator.shuffle(&tiles)
      // Those that the other player cannot have go to the pile first.
      let isPossible = { (tile: Tile) in !missing.contains(tile.low) && !missing.contains(tile.high)
      }
      tiles = tiles.filter(isPossible) + tiles.filter { !isPossible($0) }
      let count = min(view.tileCounts[player.other] ?? 0, tiles.count)
      var pile = Array(tiles[count...])
      generator.shuffle(&pile)
      return State(
        round: view.round, scores: [.host: 0, .guest: 0], pile: pile,
        hands: [player: view.myHand, player.other: Array(tiles[..<count])], row: view.row,
        turn: player, ready: [], first: player)
    }
  }
}
