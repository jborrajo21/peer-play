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
import PokerRules
import PoolRules
import ScopaRules
import Testing
import WavelengthRules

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
    configuration.randomFirstPlayer = { _ in .host }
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

  @Test func chess() async throws {
    let outcomes = try await playMatchAndRematch(.chess, ChessRules.self, dropAfter: 15) {
      view, me, generator in
      if view.timeControl == nil { return me == .host ? .chooseTime(.untimed) : nil }
      guard view.turn == me, !view.legalMoves.isEmpty else { return nil }
      // Random games are long, so players resign after a while.
      if view.notation.count > 60 { return .resign }
      return .move(view.legalMoves[generator.next(below: view.legalMoves.count)])
    }
    #expect(outcomes.count == 2)
  }

  @Test("S5-09: position, turn and clocks survive a disconnect and a host relaunch")
  func chessResumes() async throws {
    let meeting = Meeting()
    let chess = [GameDefinition(.chess, rules: ChessRules.self)]
    let identity = PlayerIdentity(id: UUID(), name: "Host")
    var host = try Phone(.host, at: meeting, me: identity, definitions: chess)
    let guest = try Phone(.guest, at: meeting, definitions: chess)
    func match(_ phone: Phone) -> Match<ChessRules>? { phone.session.match as? Match<ChessRules> }
    func connect() async throws {
      try #require(
        await eventually {
          host.session.status == .connected && guest.session.status == .connected
            && match(guest)?.view
              == match(host).flatMap {
                $0.rulesState.map { ChessRules.view(of: $0, for: .guest) }
              }
            && match(guest)?.view != nil
        })
    }
    host.session.start()
    guest.session.start()
    try #require(await eventually { host.session.status == .connected })
    host.session.startMatch(of: .chess)
    try await connect()

    match(host)?.play(.chooseTime(.fiveMinutes))
    host.session.tick(.milliseconds(1_250))
    for _ in 0..<3 {
      for phone in [host, guest] {
        try await connect()
        let move = try #require(match(phone)?.view?.legalMoves.first)
        match(phone)?.play(.move(move))
        try #require(await eventually { match(phone)?.view?.turn != match(phone)?.me })
        host.session.tick(.milliseconds(2_750))
      }
    }
    let before = try #require(match(host)?.rulesState)
    let view = try #require(match(host)?.view)
    #expect(view.notation.count == 6)
    #expect(view.clocks[.host] == .milliseconds(300_000 - 1_250 - 3 * 2_750))
    #expect(view.clocks[.guest] == .milliseconds(300_000 - 3 * 2_750))

    meeting.isBlocked = true
    meeting.drop()
    try #require(await eventually { host.session.status == .waiting })
    host.session.tick(.seconds(60))
    meeting.isBlocked = false
    try await connect()
    #expect(match(host)?.rulesState == before)

    // The host app is killed and opened again from what it had saved.
    let copy = host.folder.appendingPathExtension("copy")
    try FileManager.default.copyItem(at: host.folder, to: copy)
    meeting.isBlocked = true
    meeting.drop()
    host.session.leave()
    #expect(await eventually { !meeting.isWaiting(.host) })
    host = try Phone(
      .host, at: meeting, me: identity, folder: copy, resume: true, definitions: chess)
    #expect(match(host)?.rulesState == before)
    host.session.start()
    meeting.isBlocked = false
    try await connect()
    #expect(match(guest)?.view?.turn == view.turn)
    #expect(match(guest)?.view?.clocks == view.clocks)
    #expect(match(guest)?.view?.board == view.board)
  }

  @Test func liarsDice() async throws {
    let outcomes = try await playMatchAndRematch(
      .liarsDice, LiarsDiceRules.self, dropAfter: 12
    ) { view, me, generator in
      if view.reveal != nil { return view.isReady ? nil : .nextRound }
      guard view.turn == me else { return nil }
      if let bid = view.bid, bid.count == view.totalDice || generator.next(below: 3) == 0 {
        return .callLiar
      }
      return .bid(.init(count: (view.bid?.count ?? 0) + 1, face: generator.next(below: 6) + 1))
    }
    #expect(outcomes.count == 2)
  }

  @Test func crazyEights() async throws {
    let outcomes = try await playMatchAndRematch(
      .crazyEights, CrazyEightsRules.self, dropAfter: 12
    ) { view, me, generator in
      guard view.turn == me else { return nil }
      let playable = view.myHand.filter {
        CrazyEightsRules.isPlayable($0, on: view.topCard, suit: view.suit)
      }
      if let card = playable.first {
        let suit = card.rank == .eight ? Suit.allCases[generator.next(below: 4)] : nil
        return .play(card, suit: suit)
      }
      return view.canDraw ? .draw : .pass
    }
    #expect(outcomes.count == 2)
  }

  @Test("S17-04: the number of messages does not tell how often the host hits")
  func blackjackSilentHits() throws {
    var (hits, stands) = (0, 0)
    for _ in 0..<200 {
      var sent = 0
      let match = Match<BlackjackRules>(
        id: UUID(), game: .blackjack, firstPlayer: .host, seed: 1,
        channel: MatchChannel(
          send: { _, _ in sent += 1 }, save: {}, outcomeChanged: {}))
      match.connected()
      match.tick(.zero)
      let before = sent
      while let view = match.view, view.canHit, HandTotal(view.myCards).total < 12 {
        match.play(.hit)
        guard match.view?.isDone == false else { break }
        hits += 1
        #expect(sent == before)
      }
      guard match.view?.isDone == false else { continue }
      match.play(.stand)
      stands += 1
      #expect(sent == before + 1)
    }
    #expect(hits > 20 && stands > 100)
  }

  @Test("S17-06: a match and a rematch finish over a link that breaks")
  func blackjack() async throws {
    let outcomes = try await playMatchAndRematch(
      .blackjack, BlackjackRules.self, dropAfter: 6
    ) { view, _, generator in
      if view.result != nil { return view.isReady ? nil : .nextRound }
      guard view.round > 0, !view.isDone else { return nil }
      if view.canDouble, generator.next(below: 5) == 0 { return .double }
      return view.canHit && HandTotal(view.myCards).total < 16 ? .hit : .stand
    }
    #expect(outcomes.count == 2)
  }

  @Test("S18-07: a match and a rematch finish over a link that breaks")
  func scopa() async throws {
    let outcomes = try await playMatchAndRematch(
      .scopa, ScopaRules.self, dropAfter: 6
    ) { view, me, generator in
      if view.result != nil { return view.isReady ? nil : .nextRound }
      return view.round > 0 && view.turn == me ? generator.pick(view.plays) : nil
    }
    #expect(outcomes.count == 2)
  }

  @Test("S19-05: a match and a rematch finish over a link that breaks")
  func connectFour() async throws {
    let outcomes = try await playMatchAndRematch(
      .connectFour, ConnectFourRules.self, dropAfter: 4
    ) { view, me, generator in
      view.turn == me ? generator.pick(view.grid.openColumns).map { .init(column: $0) } : nil
    }
    #expect(outcomes.count == 2)
  }

  @Test("S20-05: a match and a rematch finish over a link that breaks")
  func dotsAndBoxes() async throws {
    let outcomes = try await playMatchAndRematch(
      .dotsAndBoxes, DotsAndBoxesRules.self, dropAfter: 20
    ) { view, me, generator in
      let free = DotsAndBoxesRules.Line.all.filter { !view.lines.contains($0) }
      return view.turn == me ? generator.pick(free).map { .init(line: $0) } : nil
    }
    #expect(outcomes.count == 2)
  }

  @Test("S21-07: a match and a rematch finish over a link that breaks")
  func dominoes() async throws {
    let outcomes = try await playMatchAndRematch(
      .dominoes, DominoesRules.self, dropAfter: 9
    ) { view, me, generator in
      if view.result != nil { return view.isReady ? nil : .nextRound }
      guard view.round > 0, view.turn == me else { return nil }
      return generator.pick(view.plays) ?? (view.pileCount > 0 ? .draw : .pass)
    }
    #expect(outcomes.count == 2)
  }

  /// Real time has to pass during each shot, so both try to lose quickly by pocketing the 8.
  @Test("S22-08: a match and a rematch finish over a link that breaks", .timeLimit(.minutes(3)))
  func pool() async throws {
    let outcomes = try await playMatchAndRematch(.pool, PoolRules.self, dropAfter: 2) {
      view, me, generator in
      guard view.turn == me, !view.isRolling else { return nil }
      if view.isBreak { return .shoot(.init(angle: -.pi / 2, power: 0.6), cueBall: nil) }
      var shots: [PoolTable.Shot] = []
      for _ in 0..<300 {
        shots.append(.init(angle: generator.fraction() * 6.28, power: generator.fraction()))
      }
      let quick = shots.first { PoolTable.run($0, on: view.balls).pocketed.contains(8) }
      return .shoot(quick ?? .init(angle: 0, power: 0), cueBall: nil)
    }
    #expect(outcomes.count == 2)
  }

  @Test("S24-05: a match and a rematch finish over a link that breaks")
  func wavelength() async throws {
    let outcomes = try await playMatchAndRematch(
      .wavelength, WavelengthRules.self, dropAfter: 9
    ) { view, me, generator in
      if view.guess != nil { return view.isReady ? nil : .nextRound }
      if view.guide == me { return generator.pick(view.choices).map { .choose($0) } }
      return view.scale == nil ? nil : .guess(Place(generator.next(below: 101)))
    }
    #expect(outcomes.count == 2)
    #expect(outcomes.allSatisfy { $0 == .teamWin || $0 == .teamLoss })
  }

  @Test("S8-08: no message to the guest contains a seed")
  func pokerMessages() throws {
    var sent: [Data] = []
    let match = Match<PokerRules>(
      id: UUID(), game: .poker, firstPlayer: .host, seed: 1_234_567_890_123_456_789,
      channel: MatchChannel(send: { _, data in sent.append(data) }, save: {}, outcomeChanged: {}))
    match.connected()
    for hand in 0..<10 {
      match.tick(.milliseconds(100))
      if match.view?.turn == .host { match.play(.fold) }
      let guest = Data(#"{"number":\#(hand / 2 + 1),"move":{"fold":{}}}"#.utf8)
      if match.view?.turn == .guest { try match.receive(.move, guest) }
      match.play(.nextHand)
      match.connected()
    }
    #expect(sent.count > 10)
    // Chips, counts and card ranks are small. A seed under any name would be a huge number.
    func numbers(in value: Any) -> [Double] {
      switch value {
      case let list as [Any]: list.flatMap(numbers)
      case let fields as [String: Any]: fields.values.flatMap(numbers)
      case let number as NSNumber: [number.doubleValue]
      default: []
      }
    }
    for data in sent {
      let object = try JSONSerialization.jsonObject(with: data)
      #expect(numbers(in: object).allSatisfy { abs($0) <= 2_000_000 })
      let keys = try #require(object as? [String: Any]).keys
      #expect(Set(keys).isSubset(of: ["view", "outcome", "guestMoves", "wasRejected"]))
    }
  }

  @Test("S8-08: the host shuffles every hand with a different seed")
  func poker() async throws {
    var deals: [Set<Card>] = []
    var lastHand = 0
    let outcomes = try await playMatchAndRematch(
      .poker, PokerRules.self, dropAfter: 12
    ) { view, me, generator in
      if me == .host, view.handNumber != lastHand {
        lastHand = view.handNumber
        deals.append(Set(view.myCards))
      }
      if view.result != nil { return view.isReady ? nil : .nextHand }
      guard view.turn == me else { return nil }
      // Small bets at first, so that both matches last for many hands.
      if let limits = view.raiseLimits, generator.next(below: 4) == 0 {
        return .raise(to: view.handNumber > 15 ? limits.upperBound : limits.lowerBound)
      }
      return view.toCall > 0 ? .call : .check
    }
    #expect(outcomes.count == 2)
    #expect(deals.count > 20)
    // With one seed, the host would hold the same two hands again and again.
    #expect(Set(deals).count > deals.count / 2)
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
