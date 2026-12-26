#if DEBUG
  import Foundation
  import GameCore
  import PeerKit

  /// Plays against a scripted guest inside this app. Used by UI tests: `-loopback`.
  @MainActor
  final class Loopback {
    private(set) var host: Session!
    private(set) var guest: Session!
    private var ends: (FakeTransport, FakeTransport)?
    private var waiting: [Player: CheckedContinuation<any ByteTransport, any Error>] = [:]
    private var readyAt = ContinuousClock.now
    private var bot: Task<Void, Never>?

    init(me: PlayerIdentity, games: [GameDefinition]) {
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
        configuration.randomFirstPlayer = { .host }
        if let seed { configuration.randomSeed = { seed } }
        return configuration
      }
      host = Session(role: .host, code: code, me: me, configuration: configuration(.host))
      guest = Session(
        role: .guest, code: code, me: PlayerIdentity(id: UUID(), name: "Robin"),
        configuration: configuration(.guest))
    }

    func start() {
      host.start()
      guest.start()
      bot = Task { [weak self] in
        while !Task.isCancelled, let self {
          if let match = guest.match, guest.status == .connected { LoopbackBot.act(in: match) }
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
    static func act(in match: any AnyMatch) {}
  }
#endif
