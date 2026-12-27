import ChessRules
import Foundation
import GameCore
import Testing

@testable import PeerPlay

@MainActor @Suite struct ChessReviewTests {
  /// Fool's mate.
  private func game() throws -> ChessReviewModel.Game {
    var state = ChessRules.initial(seed: 1, firstPlayer: .host)
    try ChessRules.apply(.chooseTime(.untimed), by: .host, to: &state)
    for name in ["f2f3", "e7e5", "g2g4", "d8h4"] {
      let view = ChessRules.view(of: state, for: .host)
      let move = try #require(view.legalMoves.first { $0.from.name + $0.to.name == name })
      try ChessRules.apply(.move(move), by: view.turn, to: &state)
    }
    return .init(
      id: UUID(), view: ChessRules.view(of: state, for: .host), side: .white,
      names: [.white: "Ana", .black: "Bo"])
  }

  @Test("S14-08: the review is made once, also if it is closed and opened again")
  func openingAgain() async throws {
    let app = AppModel(
      folder: .temporaryDirectory.appending(path: UUID().uuidString),
      defaults: try #require(UserDefaults(suiteName: UUID().uuidString)))
    let game = try game()
    app.review(game)
    let model = try #require(app.chessReview)
    #expect(app.isReviewing && model.review == nil && model.move == nil)
    for _ in 0..<600 where model.review == nil { try await Task.sleep(for: .milliseconds(50)) }
    let review = try #require(model.review)
    #expect(review.moves.count == 4 && !model.hasFailed)
    model.shown = 3
    #expect(model.move?.name == "g4" && model.moment.lastMove?.to.name == "g4")
    app.closeReview()
    #expect(!app.isReviewing)
    app.review(game)
    #expect(app.isReviewing && app.chessReview === model)
    // Another game gets another one.
    app.review(try self.game())
    #expect(app.chessReview !== model)
  }

  @Test("S14-01: moves are named with their number")
  func names() {
    let moves = ["e4", "e5", "Nf3"]
    #expect(
      (0...4).map { MoveList.name(of: $0, in: moves) } == ["", "1. e4", "1… e5", "2. Nf3", ""])
  }
}
