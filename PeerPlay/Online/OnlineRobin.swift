#if DEBUG
  import CheckersRules
  import Foundation
  import GameCore
  import PeerKit

  /// A relay inside this app, with a scripted player who hosts a match there. Used by UI tests:
  /// `-localRelay`.
  @MainActor
  final class OnlineRobin {
    static let code = OnlineCode("ABCD-EFGH-JKLM")!
    private let games: [GameDefinition]
    private var relay: LocalRelay?
    private var session: Session?
    private var bot: Task<Void, Never>?

    init(games: [GameDefinition]) { self.games = games }

    func start() async -> RelayAddress? {
      guard let relay = try? LocalRelay(), let address = try? await relay.start() else {
        return nil
      }
      self.relay = relay
      let session = Session(
        role: .host, code: .online(Self.code), me: PlayerIdentity(id: UUID(), name: "Robin"),
        configuration: .init(games: games, store: nil, tallies: nil) {
          try await RelayConnector.connect(to: address, code: Self.code, role: .host)
        })
      self.session = session
      session.start()
      bot = Task {
        var hasBroken = false
        while !Task.isCancelled {
          try? await Task.sleep(for: .milliseconds(200))
          guard session.status == .connected else { continue }
          guard let match = session.match else {
            // Gives the test time to see the list of games.
            try? await Task.sleep(for: .seconds(3))
            session.startMatch(of: .checkers)
            continue
          }
          // The connection breaks once, right after the other player's first move.
          if !hasBroken, let view = (match as? Match<CheckersRules>)?.view,
            view.lastMove.first.map({ $0.row > 4 }) == true
          {
            hasBroken = true
            relay.disconnectAll(outage: .seconds(3))
            continue
          }
          LoopbackBot.act(in: match)
        }
      }
      return address
    }
  }
#endif
