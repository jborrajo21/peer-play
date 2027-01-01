import Foundation
import GameCore

public struct Tally: Codable, Equatable, Sendable {
  public var wins = 0
  public var losses = 0
  public var draws = 0

  public init(wins: Int = 0, losses: Int = 0, draws: Int = 0) {
    self.wins = wins
    self.losses = losses
    self.draws = draws
  }
}

/// Results against each opponent, kept on this phone only.
public struct TallyStore {
  // Not private: Swift 6.4 crashes in debug builds when another file uses this store.
  struct Contents: Codable, Equatable {
    var tallies: [String: [String: Tally]] = [:]
    /// Matches already counted, newest last, so that a reconnect never counts one twice.
    var counted: [UUID] = []
  }

  private static let remembered = 500
  private let file: SavedFile<Contents>

  public init(folder: URL) {
    file = SavedFile(url: folder.appendingPathComponent("tallies.json"), format: 1)
  }

  public func tally(against opponent: UUID, in game: Game) -> Tally {
    contents.tallies[opponent.uuidString]?[game.rawValue] ?? Tally()
  }

  /// Co-op outcomes are not counted.
  public func record(
    _ outcome: Outcome, for player: Player, match: UUID, game: Game, against opponent: UUID
  ) throws {
    // Saving now would replace results that are only out of reach for a moment.
    guard !file.isUnreadable else { throw CocoaError(.fileReadNoPermission) }
    var contents = contents
    guard !contents.counted.contains(match) else { return }
    var tally = contents.tallies[opponent.uuidString]?[game.rawValue] ?? Tally()
    switch outcome {
    case .win(let winner):
      if winner == player { tally.wins += 1 } else { tally.losses += 1 }
    case .draw: tally.draws += 1
    case .teamWin, .teamLoss, .winners: return
    }
    contents.tallies[opponent.uuidString, default: [:]][game.rawValue] = tally
    contents.counted = (contents.counted + [match]).suffix(Self.remembered)
    try file.save(contents)
  }

  private var contents: Contents {
    if case .loaded(let contents) = file.load() { contents } else { Contents() }
  }
}
