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
import PingPongRules
import PokerRules
import PoolRules
import ScopaRules

extension Difficulty {
  /// The computer is a different opponent at each level, so each has its own results. These
  /// never change, because results are stored under them.
  public var computer: PlayerIdentity {
    let last =
      switch self {
      case .easy: 1
      case .medium: 2
      case .hard: 3
      }
    let bytes: uuid_t = (0, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, UInt8(last))
    return PlayerIdentity(id: UUID(uuid: bytes), name: "Computer")
  }
}

/// One person against the computer, on one phone and without any network.
///
/// Both have a session, connected in memory. So the computer plays by the same rules as a person
/// on another phone, and only knows what that person would.
@MainActor
public final class SoloGame {
  /// The games that make sense against the computer. The others are about helping each other.
  public static let games: [Game] = [
    .battleships, .checkers, .chess, .connectFour, .dotsAndBoxes, .liarsDice, .dominoes, .pool,
    .crazyEights, .poker, .blackjack, .scopa, .airHockey, .pingPong,
  ]

  /// The person's side. It hosts.
  public private(set) var session: Session!
  public let difficulty: Difficulty
  /// Set while the app is not on screen. The computer waits, and so do the clocks.
  public var isPaused = false {
    didSet { session.isPaused = isPaused }
  }
  private var computer: Session!
  /// To start once connected. Nil when a saved one goes on.
  private var firstGame: Game?
  private let thinkingTime: Duration
  private var waiting: [Player: CheckedContinuation<any ByteTransport, any Error>] = [:]
  private var play: Task<Void, Never>?
  /// The last position in which the computer had nothing to do, so that it thinks only once.
  private var idle: (match: UUID, view: any Equatable)?
  private var generator = SplitMix64(seed: .random(in: .min ... .max))
  private var hockey: ComputerHockeyPlayer
  private var pingPong: ComputerPingPongPlayer

  /// `thinkingTime` is how long the computer waits before each move, so that people can follow.
  public init(
    _ game: Game, against difficulty: Difficulty, me: PlayerIdentity, games: [GameDefinition],
    store: SessionStore?, tallies: TallyStore?, thinkingTime: Duration = .milliseconds(700)
  ) {
    (self.difficulty, firstGame, self.thinkingTime) = (difficulty, game, thinkingTime)
    hockey = ComputerHockeyPlayer(difficulty: difficulty, seed: generator.next())
    pingPong = ComputerPingPongPlayer(difficulty: difficulty, seed: generator.next())
    session = Session(
      role: .host, code: .nearby(.random()), me: me,
      configuration: configuration(.host, games, store, tallies))
    makeComputer(games)
  }

  /// Goes on with a saved game. Fails if it was not against the computer, or is damaged.
  public init(
    saved: SavedSession, me: PlayerIdentity, games: [GameDefinition], store: SessionStore?,
    tallies: TallyStore?, thinkingTime: Duration = .milliseconds(700)
  ) throws {
    guard let level = Difficulty.allCases.first(where: { $0.computer.id == saved.opponent.id }),
      saved.role == .host, saved.match != nil
    else { throw PeerError.malformedMessage }
    (difficulty, self.thinkingTime) = (level, thinkingTime)
    hockey = ComputerHockeyPlayer(difficulty: level, seed: generator.next())
    pingPong = ComputerPingPongPlayer(difficulty: level, seed: generator.next())
    session = try Session(
      saved: saved, me: me, configuration: configuration(.host, games, store, tallies))
    makeComputer(games)
  }

  private func makeComputer(_ games: [GameDefinition]) {
    computer = Session(
      role: .guest, code: session.code, me: difficulty.computer,
      configuration: configuration(.guest, games, nil, nil))
  }

  private func configuration(
    _ role: Player, _ games: [GameDefinition], _ store: SessionStore?, _ tallies: TallyStore?
  ) -> Session.Configuration {
    var configuration = Session.Configuration(games: games, store: store, tallies: tallies) {
      [weak self] in
      guard let self else { throw CancellationError() }
      return try await connect(role)
    }
    configuration.retryDelay = .milliseconds(50)
    return configuration
  }

  /// Both sides meet here. They do so again after the app was suspended for a while.
  private func connect(_ role: Player) async throws -> any ByteTransport {
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        if Task.isCancelled { return continuation.resume(throwing: CancellationError()) }
        waiting[role] = continuation
        guard let first = waiting[.host], let second = waiting[.guest] else { return }
        waiting = [:]
        let pair = FakeTransport.pair()
        first.resume(returning: pair.0)
        second.resume(returning: pair.1)
      }
    } onCancel: {
      Task { @MainActor in
        self.waiting.removeValue(forKey: role)?.resume(throwing: CancellationError())
      }
    }
  }

  // MARK: Playing

  public func start() {
    guard play == nil else { return }
    session.start()
    computer.start()
    play = Task { [weak self] in
      let clock = ContinuousClock()
      var last = clock.now
      while !Task.isCancelled {
        guard let self else { return }
        let now = clock.now
        let elapsed = (now - last) / .seconds(1)
        last = now
        let isMoving = await act(after: elapsed)
        try? await Task.sleep(for: .milliseconds(isMoving ? 8 : 100))
      }
    }
  }

  /// Ends the game for good.
  public func stop() {
    play?.cancel()
    session.leave()
    computer.leave()
    for continuation in waiting.values { continuation.resume(throwing: CancellationError()) }
    waiting = [:]
  }

  /// Returns whether the computer has to act again at once.
  private func act(after seconds: Double) async -> Bool {
    guard !isPaused, session.status == .connected, computer.status == .connected else {
      return false
    }
    if let game = firstGame {
      firstGame = nil
      session.startMatch(of: game)
    }
    guard let match = computer.match, match.outcome == nil else { return false }
    switch match {
    case let match as Match<BattleshipsRules>: await move(in: match)
    case let match as Match<CheckersRules>: await move(in: match)
    case let match as Match<ChessRules>: await move(in: match)
    case let match as Match<ConnectFourRules>: await move(in: match)
    case let match as Match<DotsAndBoxesRules>: await move(in: match)
    case let match as Match<LiarsDiceRules>: await move(in: match)
    case let match as Match<DominoesRules>: await move(in: match)
    case let match as Match<PoolRules>: await move(in: match)
    case let match as Match<CrazyEightsRules>: await move(in: match)
    case let match as Match<PokerRules>: await move(in: match)
    case let match as Match<BlackjackRules>: await move(in: match)
    case let match as Match<ScopaRules>: await move(in: match)
    case let match as AirHockeyMatch:
      let target = hockey.target(on: match.table, farPuck: match.visiblePuck, after: seconds)
      match.advance(by: seconds, paddleTo: target)
      return true
    case let match as PingPongMatch:
      match.advance(by: seconds, batTo: pingPong.target(on: match.table, after: seconds))
      return true
    default: break
    }
    return false
  }

  private func move<Rules: ComputerPlayable>(in match: Match<Rules>) async {
    guard !match.isMovePending, let view = match.view else { return }
    if let idle, idle.match == match.id, idle.view as? Rules.PlayerView == view { return }
    let (me, difficulty) = (match.me, difficulty)
    var generator = SplitMix64(seed: generator.next())
    self.generator = generator
    let start = ContinuousClock.now
    // Away from the main thread, which has to keep drawing.
    let move = await Task.detached(priority: .userInitiated) {
      Rules.computerMove(in: view, for: me, difficulty: difficulty, using: &generator)
    }.value
    guard let move else {
      idle = (match.id, view)
      return
    }
    let wait = Rules.isQuick(move) ? thinkingTime / 3 : thinkingTime
    try? await Task.sleep(until: start + wait, clock: .continuous)
    // The person may have quit, or offered a draw, in the meantime.
    guard !Task.isCancelled, !isPaused, computer.match === match, match.outcome == nil else {
      return
    }
    match.play(move)
  }
}
