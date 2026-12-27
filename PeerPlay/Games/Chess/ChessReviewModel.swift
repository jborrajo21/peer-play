import ChessRules
import Foundation
import Observation

/// A finished game, and what the engine thinks of it.
@MainActor @Observable
final class ChessReviewModel {
  struct Game {
    /// The match it comes from.
    let id: UUID
    let view: ChessRules.PlayerView
    /// The side shown at the bottom.
    let side: Side
    let names: [Side: String]
  }

  let game: Game
  let moments: [Moment]
  private(set) var progress = 0.0
  /// Nil until the whole game has been looked at.
  private(set) var review: GameReview?
  private(set) var hasFailed = false
  /// How many moves are on the board.
  var shown = 0
  @ObservationIgnored private var task: Task<Void, Never>?

  init(_ game: Game) {
    self.game = game
    moments = game.view.moments
    let (steps, continuation) = AsyncStream.makeStream(
      of: Double.self, bufferingPolicy: .bufferingNewest(1))
    let view = game.view
    let work = Task.detached(priority: .userInitiated) {
      defer { continuation.finish() }
      return try GameReview(of: view) { continuation.yield($0) }
    }
    task = Task { [weak self] in
      await withTaskCancellationHandler {
        for await step in steps { self?.progress = step }
        let result = await work.result
        guard !Task.isCancelled else { return }
        self?.review = try? result.get()
        self?.hasFailed = self?.review == nil
      } onCancel: {
        work.cancel()
      }
    }
  }

  func stop() { task?.cancel() }

  var moment: Moment { moments[min(shown, moments.count - 1)] }

  /// The move that led to what is on the board.
  var move: GameReview.Move? {
    guard let review, review.moves.indices.contains(shown - 1) else { return nil }
    return review.moves[shown - 1]
  }
}
