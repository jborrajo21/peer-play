#if DEBUG
  import BattleshipsRules
  import CheckersRules
  import Foundation
  import GameCore
  import PeerKit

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
    private let gameToHost = UserDefaults.standard.string(forKey: "playAsGuest")
      .flatMap(Game.init)

    /// The person's side.
    var mine: Session { gameToHost == nil ? host : guest }
    private var theirs: Session { gameToHost == nil ? guest : host }

    init(me: PlayerIdentity, games: [GameDefinition]) {
      let robin = PlayerIdentity(id: UUID(), name: "Robin")
      let isHosting = gameToHost == nil
      let code = PairingCode("000000")!
      let folder = URL.temporaryDirectory.appending(path: "loopback-\(UUID().uuidString)")
      let seed = UserDefaults.standard.string(forKey: "seed").flatMap(UInt64.init)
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
            } else if let gameToHost {
              theirs.startMatch(of: gameToHost)
            }
          }
          try? await Task.sleep(for: .milliseconds(200))
        }
      }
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
