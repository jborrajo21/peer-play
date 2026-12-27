import Foundation
import GameCore

/// What a finished game looks like to the engine, move by move.
public struct GameReview: Equatable, Sendable {
  /// Who is ahead.
  public enum Score: Equatable, Sendable {
    /// In hundredths of a pawn. Positive if white is ahead.
    case pawns(Int)
    /// Zero moves if it is checkmate already.
    case mate(winner: Side, moves: Int)

    /// From 0 if black surely wins to 1 if white does. The curve comes from many real games.
    public var whiteChance: Double {
      switch self {
      case .pawns(let score): 1 / (1 + exp(-0.003_682_08 * Double(score)))
      case .mate(let winner, _): winner == .white ? 1 : 0
      }
    }

    /// Such as "+1.3" or "−M2".
    public var text: String {
      switch self {
      case .pawns(let score):
        let tenths = (abs(score) + 5) / 10
        let sign = tenths == 0 ? "" : score > 0 ? "+" : "−"
        return "\(sign)\(tenths / 10).\(tenths % 10)"
      case .mate(let winner, let moves):
        return (winner == .white ? "+" : "−") + (moves == 0 ? "#" : "M\(moves)")
      }
    }
  }

  public enum Quality: String, CaseIterable, Sendable {
    /// `book` moves belong to a well-known opening, and are not judged.
    /// `brilliant` and `great` are the only good move, and hard to see.
    case book, brilliant, great, best, excellent, good, inaccuracy, mistake, blunder

    /// From how much of the chance to win a move gives away.
    init(loss: Double) {
      switch loss {
      case ..<0.02: self = .excellent
      case ..<0.05: self = .good
      case ..<0.10: self = .inaccuracy
      case ..<0.20: self = .mistake
      default: self = .blunder
      }
    }
  }

  public struct Move: Equatable, Sendable {
    public let side: Side
    public let name: String
    /// After this move.
    public let score: Score
    public let quality: Quality
    /// From 0 to 100.
    public let accuracy: Double
    /// The move to play instead, or nil if this was the best one.
    public let better: ChessMove?
    public let betterName: String?
  }

  public let moves: [Move]
  /// Such as "Ruy Lopez". Nil if it has no name.
  public let opening: String?

  /// The average of a side's moves, from 0 to 100. Nil if it has not moved.
  public func accuracy(of side: Side) -> Double? {
    let all = moves.filter { $0.side == side }.map(\.accuracy)
    return all.isEmpty ? nil : all.reduce(0, +) / Double(all.count)
  }

  public func count(of quality: Quality, by side: Side) -> Int {
    moves.count { $0.side == side && $0.quality == quality }
  }

  /// How many positions the engine may look at for each half of a comparison.
  static let limit = 200_000

  /// Takes about a tenth of a second for each move, so call it away from the main thread.
  /// Throws if its task is cancelled, or if the history has an illegal move. `progress` goes from 0 to 1.
  public init(
    of view: ChessRules.PlayerView, progress: (Double) -> Void = { _ in }
  ) throws {
    // One name for each move, also if the other phone sent something else.
    let (history, names) = (view.history, view.notation)
    guard history.count == names.count else { throw MoveError.notAllowed }
    let isDraw = view.ending?.isDrawOnTheBoard ?? false
    let engine = Engine(.start)
    let opening = Opening.find(in: names)
    var position = Position.start
    var moves: [Move] = []
    for (index, move) in history.enumerated() {
      try Task.checkCancellation()
      engine.set(position)
      guard let answer = engine.compare(move, limit: Self.limit) else {
        throw MoveError.notAllowed
      }
      let isFinalDraw = isDraw && index == history.count - 1
      let before = Score(answer.bestScore, for: position.turn)
      let after = Score(isFinalDraw ? 0 : answer.playedScore, for: position.turn)
      let change = after.whiteChance - before.whiteChance
      var loss = max(0, position.turn == .white ? -change : change)
      var quality = Quality(loss: loss)
      if index < opening.count {
        (quality, loss) = (.book, 0)
      } else if loss < 0.02, answer.best == move || answer.playedScore == answer.bestScore {
        // Two moves can be equally good, such as two ways to give checkmate.
        quality = .best
        if answer.best == move, let rare = Self.rare(move, answer, for: position.turn, engine) {
          quality = rare
        }
      }
      let better =
        [.book, .brilliant, .great, .best].contains(quality) || answer.best == move
        ? nil : answer.best
      moves.append(
        Move(
          side: position.turn, name: names[index], score: after, quality: quality,
          accuracy: Self.accuracy(loss: loss), better: better,
          betterName: better.map(position.name)))
      position.perform(move)
      progress(Double(index + 1) / Double(history.count))
    }
    self.opening = opening.name
    self.moves = moves
  }

  /// How much of the chance to win every other move must give away.
  static let onlyMoveGap = 0.2

  /// Whether the best move is also brilliant or great. This looks only at who is ahead:
  /// - Every other move gives away a fifth of the chance to win, and this one does not lose.
  /// - At first glance another move looks better. This leaves out taking back a piece.
  /// - For a brilliant move, it even looks like a blunder at first glance, as a sacrifice does.
  static func rare(
    _ move: ChessMove, _ answer: Engine.Answer, for side: Side, _ engine: Engine
  ) -> Quality? {
    func chance(_ score: Int) -> Double {
      let chance = Score(score, for: side).whiteChance
      return side == .white ? chance : 1 - chance
    }
    let mine = chance(answer.playedScore)
    // The quick look comes first, because it leaves out most moves.
    guard mine >= 0.5, let glance = engine.glance(at: move), glance.score < glance.bestScore,
      let other = engine.bestScore(without: move, depth: answer.depth, limit: 3 * limit),
      mine - chance(other) >= onlyMoveGap
    else { return nil }
    return chance(glance.bestScore) - chance(glance.score) >= onlyMoveGap ? .brilliant : .great
  }

  /// 100 for giving nothing away, about 80 for a twentieth of the chance to win, and 8 for half of it.
  static func accuracy(loss: Double) -> Double {
    min(100, max(0, 103.1668 * exp(-4.354 * loss) - 3.1669))
  }
}

extension GameReview.Score {
  /// From the engine's score for the player who moves.
  init(_ score: Int, for side: Side) {
    let distance = Engine.mate - abs(score)
    if distance < 1_000 {
      // The first half-move is the player's own. After it, zero moves are left if it was mate.
      self = .mate(winner: score > 0 ? side : side.other, moves: distance / 2)
    } else {
      self = .pawns(side == .white ? score : -score)
    }
  }
}

extension ChessRules.Ending {
  /// A draw that the last move made, and not one that the players agreed on later.
  fileprivate var isDrawOnTheBoard: Bool {
    switch self {
    case .stalemate, .repetition, .fiftyMoves, .insufficientMaterial: true
    case .checkmate, .resignation, .timeout, .agreement: false
    }
  }
}

extension Position {
  /// In standard notation.
  func name(of move: ChessMove) -> String {
    var next = self
    next.perform(move)
    let isCheck = next.isInCheck(next.turn)
    return Notation.name(
      of: move, in: self, isCheck: isCheck, isMate: isCheck && next.legalMoves().isEmpty)
  }
}
