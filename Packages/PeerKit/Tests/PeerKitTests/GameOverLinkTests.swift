import BattleshipsRules
import CheckersRules
import Foundation
import GameCore
import Testing

@testable import PeerKit

/// Plays a match and a rematch between two sessions, breaking the connection in the middle of
/// each. `bot` returns a move for its player, or nil when there is nothing to do.
@MainActor
func playMatchAndRematch<Rules: GameRules>(
  _ game: Game, _ rules: Rules.Type, dropAfter movesBeforeDrop: Int,
  bot: (Rules.PlayerView, Player, inout SplitMix64) -> Rules.Move?
) async throws -> [Outcome] {
  let meeting = Meeting()
  func session(_ role: Player) -> Session {
    var configuration = Session.Configuration(
      games: [GameDefinition(game, rules: rules)], store: nil, tallies: nil,
      connect: { try await meeting.connect(role) })
    configuration.retryDelay = .milliseconds(1)
    configuration.tickInterval = .milliseconds(5)
    configuration.randomSeed = { 2_026 }
    configuration.randomFirstPlayer = { .host }
    return Session(
      role: role, code: Phone.code, me: PlayerIdentity(id: UUID(), name: role.rawValue),
      configuration: configuration)
  }
  let host = session(.host)
  let guest = session(.guest)
  func match(_ session: Session) -> Match<Rules>? { session.match as? Match<Rules> }
  host.start()
  guest.start()
  try #require(
    await eventually { host.status == .connected && guest.status == .connected })
  host.startMatch(of: game)

  var generator = SplitMix64(seed: 5)
  var outcomes: [Outcome] = []
  for round in 1...2 {
    try #require(
      await eventually { match(guest)?.id == match(host)?.id && match(guest)?.view != nil })
    var moves = 0
    let connections = meeting.connections
    let isFinished = await eventually(within: .seconds(60)) {
      for session in [host, guest] {
        guard session.status == .connected, let match = match(session), match.outcome == nil,
          !match.isMovePending, let view = match.view,
          let move = bot(view, match.me, &generator)
        else { continue }
        match.play(move)
        moves += 1
        if moves == movesBeforeDrop { meeting.drop() }
      }
      return match(host)?.outcome != nil && match(guest)?.outcome != nil
    }
    try #require(isFinished, "round \(round) did not finish")
    #expect(meeting.connections == connections + 1)
    #expect(match(host)?.outcome == match(guest)?.outcome)
    outcomes.append(try #require(match(host)?.outcome))
    if round == 1 {
      let finished = match(host)?.id
      guest.rematch()
      try #require(await eventually { match(host)?.id != finished })
    }
  }
  host.leave()
  return outcomes
}

@MainActor @Suite(.timeLimit(.minutes(3))) struct GameOverLinkTests {
  @Test("S3-06: Battleships and its rematch finish despite a disconnect in each")
  func battleships() async throws {
    let outcomes = try await playMatchAndRematch(
      .battleships, BattleshipsRules.self, dropAfter: 40
    ) { view, me, generator in
      if view.myFleet.isEmpty { return .placeFleet(Fleet.random(using: &generator)) }
      guard view.opponentIsReady, view.turn == me else { return nil }
      var cells = Cell.all.filter { cell in !view.myShots.contains { $0.cell == cell } }
      generator.shuffle(&cells)
      return cells.first.map { .fire($0) }
    }
    #expect(outcomes.count == 2)
  }

  @Test func checkers() async throws {
    let outcomes = try await playMatchAndRematch(
      .checkers, CheckersRules.self, dropAfter: 20
    ) { view, me, generator in
      guard view.turn == me, !view.legalMoves.isEmpty else { return nil }
      return view.legalMoves[generator.next(below: view.legalMoves.count)]
    }
    #expect(outcomes.count == 2)
  }
}
