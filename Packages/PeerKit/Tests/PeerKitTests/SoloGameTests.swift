import AirHockeyRules
import BlackjackRules
import CheckersRules
import ChessRules
import ConnectFourRules
import CrazyEightsRules
import DominoesRules
import DotsAndBoxesRules
import Foundation
import GameCore
import LiarsDiceRules
import PingPongRules
import PokerRules
import PoolRules
import ScopaRules
import Testing

@testable import BattleshipsRules
@testable import PeerKit

@MainActor @Suite(.timeLimit(.minutes(2))) struct SoloGameTests {
  private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
  private let me = PlayerIdentity(id: UUID(), name: "Ana")
  private var store: SessionStore { SessionStore(folder: folder) }
  private var tallies: TallyStore { TallyStore(folder: folder) }
  private let games = [
    GameDefinition(.battleships, rules: BattleshipsRules.self),
    GameDefinition(.checkers, rules: CheckersRules.self),
    GameDefinition(.chess, rules: ChessRules.self),
    GameDefinition(.connectFour, rules: ConnectFourRules.self),
    GameDefinition(.dotsAndBoxes, rules: DotsAndBoxesRules.self),
    GameDefinition(.liarsDice, rules: LiarsDiceRules.self),
    GameDefinition(.dominoes, rules: DominoesRules.self),
    GameDefinition(.pool, rules: PoolRules.self),
    GameDefinition(.crazyEights, rules: CrazyEightsRules.self),
    GameDefinition(.poker, rules: PokerRules.self),
    GameDefinition(.blackjack, rules: BlackjackRules.self),
    GameDefinition(.scopa, rules: ScopaRules.self),
    .airHockey, .pingPong,
  ]

  private func newGame(_ game: Game, _ difficulty: Difficulty) -> SoloGame {
    SoloGame(
      game, against: difficulty, me: me, games: games, store: store, tallies: tallies,
      thinkingTime: .zero)
  }

  /// The person plays as well as the easy computer.
  private func play<Rules: ComputerPlayable>(
    _ rules: Rules.Type, _ solo: SoloGame, until isDone: (Match<Rules>) -> Bool
  ) async -> Bool {
    var generator = SplitMix64(seed: 1)
    return await eventually(within: .seconds(60)) {
      guard let match = solo.session.match as? Match<Rules>, let view = match.view else {
        return false
      }
      if isDone(match) { return true }
      if match.outcome == nil,
        let move = Rules.computerMove(
          in: view, for: match.me, difficulty: .easy, using: &generator)
      {
        match.play(move)
      }
      return false
    }
  }

  @Test("S15-04: a game against the computer finishes, and counts for its level only")
  func wholeGame() async throws {
    let solo = newGame(.crazyEights, .hard)
    solo.start()
    #expect(await play(CrazyEightsRules.self, solo) { $0.outcome != nil })
    let finished = tallies.tally(against: Difficulty.hard.computer.id, in: .crazyEights)
    #expect(finished.wins + finished.losses + finished.draws == 1)
    #expect(tallies.tally(against: Difficulty.easy.computer.id, in: .crazyEights) == Tally())
    #expect(solo.session.opponent?.name == "Computer")

    // The computer is ready for another one.
    let first = try #require(solo.session.match?.id)
    solo.session.rematch()
    #expect(solo.session.match?.id != first)
    #expect(await play(CrazyEightsRules.self, solo) { $0.outcome != nil })
    solo.stop()
  }

  @Test("S15-04: the computer answers in every game with turns", arguments: Difficulty.allCases)
  func answers(difficulty: Difficulty) async {
    func check<Rules: ComputerPlayable>(
      _ rules: Rules.Type, _ game: Game, _ isDone: (Rules.PlayerView) -> Bool
    ) async {
      let solo = newGame(game, difficulty)
      solo.start()
      #expect(await play(rules, solo) { $0.view.map(isDone) ?? false }, "\(game)")
      solo.stop()
    }
    await check(BattleshipsRules.self, .battleships) { $0.opponentShots.count > 2 }
    await check(CheckersRules.self, .checkers) { $0.lastMove.first.map { $0.row > 4 } ?? false }
    await check(LiarsDiceRules.self, .liarsDice) { $0.round > 1 }
    await check(PokerRules.self, .poker) { $0.handNumber > 1 }
    await check(BlackjackRules.self, .blackjack) { $0.round > 1 }
    await check(ScopaRules.self, .scopa) { $0.round > 1 }

    let solo = newGame(.chess, difficulty)
    solo.start()
    #expect(await eventually { solo.session.match is Match<ChessRules> })
    (solo.session.match as? Match<ChessRules>)?.play(.chooseTime(.fiveMinutes))
    #expect(await play(ChessRules.self, solo) { ($0.view?.history.count ?? 0) >= 6 })
    solo.stop()
  }

  @Test("S19-05: the computer plays a whole game at each level", arguments: Difficulty.allCases)
  func connectFour(difficulty: Difficulty) async {
    let solo = newGame(.connectFour, difficulty)
    solo.start()
    #expect(await play(ConnectFourRules.self, solo) { $0.outcome != nil })
    solo.stop()
  }

  @Test("S20-05: the computer plays a whole game at each level", arguments: Difficulty.allCases)
  func dotsAndBoxes(difficulty: Difficulty) async {
    let solo = newGame(.dotsAndBoxes, difficulty)
    solo.start()
    #expect(await play(DotsAndBoxesRules.self, solo) { $0.outcome != nil })
    solo.stop()
  }

  @Test("S21-07: the computer plays whole rounds at each level", arguments: Difficulty.allCases)
  func dominoes(difficulty: Difficulty) async {
    let solo = newGame(.dominoes, difficulty)
    solo.start()
    #expect(await play(DominoesRules.self, solo) { $0.outcome != nil || $0.view?.round == 3 })
    solo.stop()
  }

  @Test(
    "S22-08: the computer breaks, waits for the balls and answers", arguments: Difficulty.allCases)
  func pool(difficulty: Difficulty) async {
    let solo = newGame(.pool, difficulty)
    solo.start()
    #expect(
      await play(PoolRules.self, solo) {
        $0.outcome != nil || ($0.view?.last?.number ?? 0) > 2 && $0.view?.last?.player == .guest
      })
    solo.stop()
  }

  @Test("S15-04: the computer plays air hockey and ping pong, and stops while paused")
  func realTime() async throws {
    let hockey = newGame(.airHockey, .hard)
    hockey.start()
    // Nobody guards this side, so the computer scores.
    #expect(
      await eventually(within: .seconds(60)) {
        guard let match = hockey.session.match as? AirHockeyMatch else { return false }
        // Sends the puck over when it is this side's turn.
        match.advance(by: 0.01, paddleTo: match.table.puck?.position ?? Vector(0.9, 0.8))
        return match.crossings > 3
      })
    let match = try #require(hockey.session.match as? AirHockeyMatch)
    hockey.isPaused = true
    // What was sent before may take a while to arrive when many tests run.
    try await Task.sleep(for: .seconds(1))
    let paddle = match.opponentPaddle
    try await Task.sleep(for: .milliseconds(200))
    #expect(match.opponentPaddle == paddle)
    hockey.stop()

    let tennis = newGame(.pingPong, .medium)
    tennis.start()
    #expect(
      await eventually(within: .seconds(60)) {
        guard let match = tennis.session.match as? PingPongMatch else { return false }
        match.advance(by: 0.01, batTo: match.table.goodTarget)
        return match.score.of(.host) > 0
      })
    tennis.stop()
  }

  @Test("S15-04: while paused, the computer does not move and its clock stands still")
  func pausedClock() async throws {
    // Slow enough to be paused before its first move.
    let solo = SoloGame(
      .chess, against: .easy, me: me, games: games, store: nil, tallies: nil,
      thinkingTime: .milliseconds(300))
    solo.start()
    #expect(await eventually { solo.session.match is Match<ChessRules> })
    let match = try #require(solo.session.match as? Match<ChessRules>)
    match.play(.chooseTime(.fiveMinutes))
    if match.view?.turn == .host, let move = match.view?.legalMoves.first {
      match.play(.move(move))
    }
    #expect(match.view?.turn == .guest)
    let moves = match.view?.history.count
    solo.isPaused = true
    let time = match.rulesState.map { ChessRules.view(of: $0, for: .host).clocks }
    try await Task.sleep(for: .seconds(1))
    #expect(match.view?.history.count == moves)
    #expect(match.rulesState.map { ChessRules.view(of: $0, for: .host).clocks } == time)

    solo.isPaused = false
    #expect(await eventually { (match.view?.history.count ?? 0) > (moves ?? 0) })
    solo.stop()
  }

  @Test("S15-05: a saved game goes on with the same position and level")
  func saved() async throws {
    let first = newGame(.checkers, .medium)
    first.start()
    #expect(
      await play(CheckersRules.self, first) { match in
        match.view.map { $0.turn == .host && $0.board.pieces.count < 24 } ?? false
      })
    let view = (first.session.match as? Match<CheckersRules>)?.view
    // As if the app was closed: nothing is said to anyone.
    first.isPaused = true

    guard case .loaded(let saved) = store.load() else {
      Issue.record("Nothing was saved")
      return
    }
    let second = try SoloGame(
      saved: saved, me: me, games: games, store: store, tallies: tallies, thinkingTime: .zero)
    #expect(second.difficulty == .medium)
    #expect((second.session.match as? Match<CheckersRules>)?.view == view)
    second.start()
    #expect(await play(CheckersRules.self, second) { $0.outcome != nil })
    second.stop()
    #expect(store.load() == .nothing)
    first.stop()
  }

  @Test("S15-05: a session with a person is not taken for one with the computer")
  func notSolo() {
    let saved = SavedSession(
      id: UUID(), role: .host, code: "123456",
      opponent: PlayerIdentity(id: UUID(), name: "Computer"),
      match: nil)
    #expect(throws: PeerError.self) {
      try SoloGame(saved: saved, me: me, games: games, store: nil, tallies: nil)
    }
  }

  @Test("S15-05: after the phone was asleep, the game goes on by itself")
  func reconnects() async throws {
    let solo = newGame(.checkers, .easy)
    solo.start()
    #expect(await play(CheckersRules.self, solo) { !($0.view?.lastMove.isEmpty ?? true) })
    await solo.session.link?.drop()
    #expect(await eventually { solo.session.status != .connected })
    #expect(await eventually { solo.session.status == .connected })
    #expect(await play(CheckersRules.self, solo) { $0.outcome != nil })
    solo.stop()
  }

  @Test("S15-06: levels are different opponents, and co-op games are left out")
  func levels() {
    #expect(Set(Difficulty.allCases.map(\.computer.id)).count == 3)
    #expect(Difficulty.easy.computer.id.uuidString == "00000000-0000-4000-8000-000000000001")
    #expect(Set(Game.allCases).subtracting(SoloGame.games) == [.tiltMaze, .reactor, .wavelength])
  }
}
