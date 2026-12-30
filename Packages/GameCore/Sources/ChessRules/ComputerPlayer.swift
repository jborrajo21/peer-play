import GameCore

extension ChessRules: ComputerPlayable {
  /// How many positions the computer looks at before a move, at most.
  static let computerLimit = 400_000

  public static func computerMove(
    in view: PlayerView, for player: Player, difficulty: Difficulty,
    using generator: inout SplitMix64
  ) -> Move? {
    guard view.ending == nil, view.timeControl != nil else { return nil }
    let game = view.moments
    guard let position = game.last?.position, let any = view.legalMoves.first else { return nil }
    let engine = Engine(
      position, after: game.dropLast().suffix(position.quietMoves).map(\.position))

    if view.drawOffer == player.other {
      // Takes a draw only when it is worse, or when nothing has happened for a long time.
      let score = engine.compare(any, limit: 20_000)?.bestScore ?? 0
      let mine = view.turn == player ? score : -score
      if mine <= -100 || (mine < 50 && position.quietMoves >= 40) { return .acceptDraw }
    }
    guard view.turn == player else { return nil }

    // Known openings make games different from each other.
    if difficulty != .easy, let known = generator.pick(Opening.next(in: view.notation)),
      let move = view.legalMoves.first(where: { position.name(of: $0) == known })
    {
      return .move(move)
    }
    let move: ChessMove? =
      switch difficulty {
      case .easy:
        generator.chance(0.15)
          ? generator.pick(view.legalMoves)
          : choose(from: engine.scores(depth: 1), error: 150, using: &generator)
      case .medium: choose(from: engine.scores(depth: 2), error: 50, using: &generator)
      case .hard: engine.compare(any, limit: computerLimit / 2)?.best
      }
    return .move(move ?? any)
  }

  /// The best move after misjudging each by up to `error` hundredths of a pawn.
  private static func choose(
    from scores: [(move: ChessMove, score: Int)], error: Double, using generator: inout SplitMix64
  ) -> ChessMove? {
    let judged = scores.map { ($0.move, Double($0.score) + generator.error(error)) }
    return judged.max { $0.1 < $1.1 }?.0
  }
}

extension Opening {
  /// How the known openings go on after these moves, more often for more openings.
  static func next(in game: [String]) -> [String] {
    all.compactMap { opening in
      let moves = opening.moves + opening.more
      return moves.count > game.count && moves.starts(with: game) ? moves[game.count] : nil
    }
  }
}
