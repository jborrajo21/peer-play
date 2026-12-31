#if DEBUG
  import AirHockeyRules
  import BattleshipsRules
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
  import PeerKit
  import PingPongRules
  import PokerRules
  import PoolRules
  import ReactorRules
  import ScopaRules
  import TiltMazeRules
  import WavelengthRules

  /// Plays against a scripted player inside this app. Used by UI tests: `-loopback`.
  /// With `-playAsGuest <game>`, the scripted player hosts and starts that game.
  @MainActor
  final class Loopback {
    private(set) var host: Session!
    private(set) var guest: Session!
    private var ends: (FakeTransport, FakeTransport)?
    private var waiting: [Player: CheckedContinuation<any ByteTransport, any Error>] = [:]
    private var readyAt = ContinuousClock.now
    private var bot: Task<Void, Never>?
    private var finishedAt: ContinuousClock.Instant?
    private let gameToHost = UserDefaults.standard.string(forKey: "playAsGuest")
      .flatMap(Game.init)

    /// The person's side.
    var mine: Session { gameToHost == nil ? host : guest }
    private var theirs: Session { gameToHost == nil ? guest : host }

    init(me: PlayerIdentity, games: [GameDefinition]) {
      let robin = PlayerIdentity(id: UUID(), name: "Robin")
      let isHosting = gameToHost == nil
      let code = SessionCode("000000")!
      let folder = URL.temporaryDirectory.appending(path: "loopback-\(UUID().uuidString)")
      let seed = UserDefaults.standard.string(forKey: "seed").flatMap(UInt64.init)
      var games = games
      if let seed, let index = games.firstIndex(where: { $0.game == .reactor }) {
        // Counts up from the seed, so that a UI test knows the answers.
        var next = seed
        games[index] = .reactor(
          .init(randomSeed: {
            defer { next += 1 }
            return next
          }))
      }
      func configuration(_ role: Player) -> Session.Configuration {
        var configuration = Session.Configuration(
          games: games, store: nil,
          tallies: TallyStore(folder: folder.appending(path: role.rawValue))
        ) { [weak self] in
          guard let self else { throw CancellationError() }
          return try await connect(role)
        }
        configuration.randomFirstPlayer = { isHosting ? .host : .guest }
        if let seed { configuration.randomSeed = { seed } }
        return configuration
      }
      host = Session(
        role: .host, code: code, me: isHosting ? me : robin,
        configuration: configuration(.host))
      guest = Session(
        role: .guest, code: code, me: isHosting ? robin : me,
        configuration: configuration(.guest))
    }

    func start() {
      host.start()
      guest.start()
      bot = Task { [weak self] in
        while !Task.isCancelled, let self {
          if theirs.status == .connected {
            if let match = theirs.match {
              LoopbackBot.act(in: match)
              finish(match)
            } else if let gameToHost {
              theirs.startMatch(of: gameToHost)
            }
          }
          // In these games the scripted player moves all the time.
          let isRealTime =
            theirs.match is AirHockeyMatch || theirs.match is PingPongMatch
            || theirs.match is TiltMazeMatch
          try? await Task.sleep(for: .milliseconds(isRealTime ? 10 : 200))
        }
      }
    }

    /// The scripted player starts another game some time after one, with `-rematchAfter <seconds>`,
    /// or leaves, with `-leaveAfter <seconds>`.
    private func finish(_ match: any AnyMatch) {
      guard match.outcome != nil else {
        finishedAt = nil
        return
      }
      let finishedAt = finishedAt ?? .now
      self.finishedAt = finishedAt
      func isTime(_ key: String) -> Bool {
        let wait = UserDefaults.standard.double(forKey: key)
        return wait > 0 && finishedAt.duration(to: .now) >= .seconds(wait)
      }
      if isTime("rematchAfter") { theirs.rematch() }
      if isTime("leaveAfter") { theirs.leave() }
    }

    /// Breaks the connection. The phones find each other again after a few seconds.
    func drop() {
      readyAt = .now + .seconds(3)
      ends?.0.drop()
    }

    private func connect(_ role: Player) async throws -> any ByteTransport {
      try await Task.sleep(until: readyAt, clock: .continuous)
      return try await withCheckedThrowingContinuation { continuation in
        waiting[role] = continuation
        guard let first = waiting[.host], let second = waiting[.guest] else { return }
        waiting = [:]
        let pair = FakeTransport.pair()
        ends = pair
        first.resume(returning: pair.0)
        second.resume(returning: pair.1)
      }
    }
  }

  /// Makes the scripted guest's moves.
  @MainActor
  enum LoopbackBot {
    static func act(in match: any AnyMatch) {
      switch match {
      case let match as Match<BattleshipsRules>: play(match, battleships)
      case let match as Match<CheckersRules>:
        play(match) { view, me in view.turn == me ? view.legalMoves.first : nil }
      case let match as Match<ChessRules>: play(match, chess)
      case let match as Match<ConnectFourRules>:
        play(match) { view, me in
          view.turn == me ? view.grid.openColumns.first.map { .init(column: $0) } : nil
        }
      case let match as Match<DotsAndBoxesRules>:
        play(match) { view, me in
          view.turn == me
            ? DotsAndBoxesRules.Line.all.first { !view.lines.contains($0) }.map { .init(line: $0) }
            : nil
        }
      case let match as Match<LiarsDiceRules>: play(match, liarsDice)
      case let match as Match<DominoesRules>: play(match, dominoes)
      case let match as Match<PoolRules>: play(match, pool)
      case let match as Match<CrazyEightsRules>: play(match, crazyEights)
      case let match as Match<PokerRules>: play(match, poker)
      case let match as Match<BlackjackRules>: play(match, blackjack)
      case let match as Match<ScopaRules>: play(match, scopa)
      case let match as Match<WavelengthRules>: play(match, wavelength)
      case let match as AirHockeyMatch: airHockey(match)
      case let match as PingPongMatch: pingPong(match)
      case let match as TiltMazeMatch: tiltMaze(match)
      case let match as ReactorMatch: reactor(match)
      default: break
      }
    }

    private static func play<Rules>(
      _ match: Match<Rules>, _ choose: (Rules.PlayerView, Player) -> Rules.Move?
    ) {
      guard match.outcome == nil, !match.isMovePending, let view = match.view,
        let move = choose(view, match.me)
      else { return }
      match.play(move)
    }

    private static func dominoes(
      _ view: DominoesRules.PlayerView, _ me: Player
    ) -> DominoesRules.Move? {
      if view.result != nil { return view.isReady ? nil : .nextRound }
      guard view.round > 0, view.turn == me else { return nil }
      return view.plays.first ?? (view.pileCount > 0 ? .draw : .pass)
    }

    private static var poolGenerator = SplitMix64(seed: 1)

    private static func pool(_ view: PoolRules.PlayerView, _ me: Player) -> PoolRules.Move? {
      PoolRules.computerMove(in: view, for: me, difficulty: .easy, using: &poolGenerator)
    }

    /// With `-thinkingTime <seconds>`, the scripted player waits that long before a chess move.
    private static let thinkingTime = Duration.seconds(
      UserDefaults.standard.double(forKey: "thinkingTime"))
    private static var thinking = (moves: -1, since: ContinuousClock.now)

    /// Helps white promote a pawn: see ChessUITests.
    private static func chess(
      _ view: ChessRules.PlayerView, _ me: Player
    ) -> ChessRules.Move? {
      if view.timeControl == nil { return me == .host ? .chooseTime(.untimed) : nil }
      // With `-offersDraw YES`, during the player's second turn.
      if view.notation.count == 2, view.canOfferDraw,
        UserDefaults.standard.bool(forKey: "offersDraw")
      {
        return .offerDraw
      }
      guard view.turn == me else { return nil }
      if thinking.moves != view.notation.count { thinking = (view.notation.count, .now) }
      guard thinking.since.duration(to: .now) >= thinkingTime else { return nil }
      let script = ["a7a5", "d7d6", "g8f6", "c7c5", "b7b6", "b8a6", "h7h6"]
      let index = view.notation.count / 2
      let planned = view.legalMoves.first {
        index < script.count && $0.from.name + $0.to.name == script[index]
      }
      return (planned ?? view.legalMoves.first).map { .move($0) }
    }

    /// Bids one more of the same, and calls when more than half of the dice are claimed.
    private static func liarsDice(
      _ view: LiarsDiceRules.PlayerView, _ me: Player
    ) -> LiarsDiceRules.Move? {
      if view.reveal != nil { return view.isReady ? nil : .nextRound }
      guard view.turn == me else { return nil }
      guard let bid = view.bid else { return .bid(.init(count: 1, face: 3)) }
      if bid.count * 2 > view.totalDice || bid.count == view.totalDice { return .callLiar }
      return .bid(.init(count: bid.count + 1, face: bid.face))
    }

    /// Plays the first card that fits, keeping eights for last.
    private static func crazyEights(
      _ view: CrazyEightsRules.PlayerView, _ me: Player
    ) -> CrazyEightsRules.Move? {
      guard view.turn == me else { return nil }
      let playable = view.myHand.filter {
        CrazyEightsRules.isPlayable($0, on: view.topCard, suit: view.suit)
      }
      if let card = playable.first(where: { $0.rank != .eight }) { return .play(card, suit: nil) }
      if let eight = playable.first { return .play(eight, suit: .spades) }
      return view.canDraw ? .draw : .pass
    }

    /// Only checks and calls.
    private static func poker(_ view: PokerRules.PlayerView, _ me: Player) -> PokerRules.Move? {
      if view.result != nil { return view.isReady ? nil : .nextHand }
      guard view.turn == me else { return nil }
      return view.toCall > 0 ? .call : .check
    }

    /// Stands with whatever it gets.
    private static func blackjack(
      _ view: BlackjackRules.PlayerView, _ me: Player
    ) -> BlackjackRules.Move? {
      if view.result != nil { return view.isReady ? nil : .nextRound }
      return view.round > 0 && !view.isDone ? .stand : nil
    }

    /// Plays the first card, and takes the first thing it can.
    private static func scopa(_ view: ScopaRules.PlayerView, _ me: Player) -> ScopaRules.Move? {
      if view.result != nil { return view.isReady ? nil : .nextRound }
      return view.round > 0 && view.turn == me ? view.plays.first : nil
    }

    private static var guessing = (round: 0, since: ContinuousClock.now)

    /// Always guesses the middle, after the time it takes to say a clue.
    private static func wavelength(
      _ view: WavelengthRules.PlayerView, _ me: Player
    ) -> WavelengthRules.Move? {
      if view.guess != nil { return view.isReady ? nil : .nextRound }
      if view.guide == me { return view.choices.first.map { .choose($0) } }
      guard view.scale != nil else {
        guessing.round = 0
        return nil
      }
      if guessing.round != view.round { guessing = (view.round, .now) }
      return guessing.since.duration(to: .now) >= .seconds(2) ? .guess(Place(50)) : nil
    }

    /// Follows the puck and sends it back, a little slower than a person could.
    private static func airHockey(_ match: AirHockeyMatch) {
      var target = Vector(0.5, 1.2)
      if let puck = match.table.puck?.position {
        let paddle = match.table.paddle
        let isBehind = paddle.y > puck.y + 0.1
        target =
          isBehind ? puck : Vector(puck.x + (puck.x < 0.5 ? 0.2 : -0.2), HockeyTable.depth)
        // A target nearby keeps the paddle slow.
        let way = target - paddle
        target = paddle + way * min(1, 0.02 / max((way * way).sum().squareRoot(), 0.001))
      }
      match.advance(by: 0.01, paddleTo: target)
    }

    /// Misses in the first point, returns in the second, and so on.
    private static func pingPong(_ match: PingPongMatch) {
      let points = match.score.of(.host) + match.score.of(.guest)
      let returns = match.isServing || !points.isMultiple(of: 2)
      match.advance(
        by: 0.01, batTo: returns ? match.table.goodTarget : Vector(0, PingPongTable.depth))
    }

    /// Rolls the marble along the way through.
    private static func tiltMaze(_ match: TiltMazeMatch) {
      guard let board = match.board, let level = match.level else { return }
      match.advance(
        by: 0.01, acceleration: MazeGuide.acceleration(on: board, in: level, player: match.me))
    }

    /// As the operator, gives a wrong answer to the pulse every few seconds and so loses.
    private static func reactor(_ match: ReactorMatch) {
      guard match.isOperator, match.outcome == nil else { return }
      guard let view = match.operatorView else { return match.start(.one) }
      let time = (ReactorLevel.one.seconds ?? 0) - (view.secondsLeft ?? 0)
      guard time > Double(view.strikes + 1) * 4 else { return }
      for (index, item) in view.items.enumerated() where !item.isSolved {
        if case .pulse = item.module { match.submit(.number(view.strikes + 1), to: index) }
      }
    }

    /// One ship per row from the left edge, then shots from the bottom right.
    private static func battleships(
      _ view: BattleshipsRules.PlayerView, _ me: Player
    ) -> BattleshipsRules.Move? {
      if view.myFleet.isEmpty {
        return .placeFleet(
          zip(Fleet.lengths, 0...).map { length, y in
            Ship(origin: Cell(x: 0, y: y), length: length, isVertical: false)
          })
      }
      guard view.opponentIsReady, view.turn == me else { return nil }
      return Cell.all.last { cell in !view.myShots.contains { $0.cell == cell } }.map { .fire($0) }
    }
  }
#endif
