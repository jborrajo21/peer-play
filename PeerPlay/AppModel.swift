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
import Observation
import PeerKit
import PokerRules
import PoolRules
import ScopaRules
import UIKit
import WavelengthRules

@MainActor @Observable
final class AppModel {
  private(set) var me: PlayerIdentity
  private(set) var session: Session?
  /// A session from an earlier launch that can be resumed.
  private(set) var saved: SavedSession?
  /// The saved session was damaged or from another version.
  private(set) var discardedSave = false
  /// The game against the computer, whose `session` is shown like any other.
  private(set) var solo: SoloGame?
  /// A game against the computer from an earlier launch that can go on.
  private(set) var savedSolo: SavedSession?
  /// That game was damaged or from another version.
  private(set) var discardedSolo = false

  /// The last chess game that was reviewed. It belongs to the app and not to its match, so that
  /// it stays open when the other player starts a new game or leaves.
  private(set) var chessReview: ChessReviewModel?
  private(set) var isReviewing = false

  /// Where online games meet, or nil if this copy of the app has none.
  private(set) var relay: RelayAddress?
  /// Playing online is hidden for now, as the owner asked. Only its UI tests show it.
  private(set) var showsOnline = false

  let games: [GameDefinition]
  private let identities: IdentityStore
  fileprivate let store: SessionStore
  fileprivate let tallies: TallyStore
  /// Its own place, so that it never replaces a session with another phone.
  private let soloStore: SessionStore

  init(
    games: [GameDefinition] = GameCatalog.definitions,
    folder: URL = .applicationSupportDirectory.appending(path: "PeerPlay"),
    defaults: UserDefaults = .standard
  ) {
    self.games = games
    soloStore = SessionStore(folder: folder.appending(path: "solo"))
    identities = IdentityStore(defaults: defaults)
    store = SessionStore(folder: folder)
    tallies = TallyStore(folder: folder)
    // Set in Config/Local.xcconfig, see docs/relay.md.
    relay = (Bundle.main.object(forInfoDictionaryKey: "RelayHost") as? String)
      .flatMap(RelayAddress.init)
    me = identities.load(defaultName: UIDevice.current.name)
    switch store.load() {
    case .nothing: break
    case .loaded(let session): saved = session
    case .discarded: discardedSave = true
    }
    loadSavedSolo()
  }

  /// The screen stays on from the start of a match until its result.
  var keepsScreenOn: Bool {
    guard let session, let match = session.match else { return false }
    if case .ended = session.status { return false }
    return match.outcome == nil
  }

  func rename(to name: String) {
    me = identities.rename(me, to: name)
  }

  func startSession(
    role: Player, code: SessionCode, id: UUID?, transport: any ByteTransport, host: PeerHost? = nil
  ) {
    saved = nil
    let session = Session(
      role: role, code: code, me: me, id: id,
      configuration: configuration(
        role: role, code: code,
        sessionID: { [weak self] in
          self?.session?.id
        }, host: host))
    self.session = session
    session.start(with: transport)
  }

  func resumeSavedSession() {
    guard let saved, let code = SessionCode(saved.code) else { return }
    self.saved = nil
    do {
      let session = try Session(
        saved: saved, me: me,
        configuration: configuration(role: saved.role, code: code, sessionID: { saved.id }))
      self.session = session
      session.start()
    } catch {
      store.delete()
      discardedSave = true
    }
  }

  func forgetSavedSession() {
    saved = nil
    store.delete()
  }

  func closeSession() {
    solo?.stop()
    solo = nil
    session?.leave()
    session = nil
  }

  // MARK: Playing alone

  func startSolo(_ game: Game, against difficulty: Difficulty) {
    // Two quick taps must not start two games.
    guard session == nil else { return }
    forgetSavedSolo()
    begin(
      SoloGame(
        game, against: difficulty, me: me, games: games, store: soloStore, tallies: tallies))
  }

  func resumeSavedSolo() {
    guard let savedSolo, session == nil else { return }
    self.savedSolo = nil
    do {
      begin(
        try SoloGame(
          saved: savedSolo, me: me, games: games, store: soloStore, tallies: tallies))
    } catch {
      soloStore.delete()
      discardedSolo = true
    }
  }

  func forgetSavedSolo() {
    savedSolo = nil
    discardedSolo = false
    soloStore.delete()
  }

  func soloTally(in game: Game, against difficulty: Difficulty) -> Tally {
    tallies.tally(against: difficulty.computer.id, in: game)
  }

  private func begin(_ solo: SoloGame) {
    self.solo = solo
    session = solo.session
    solo.start()
  }

  private func loadSavedSolo() {
    switch soloStore.load() {
    case .nothing: break
    case .loaded(let session):
      if let match = session.match, match.id != session.lastFinished?.id {
        savedSolo = session
      } else {
        // Its result was seen and counted.
        soloStore.delete()
      }
    case .discarded: discardedSolo = true
    }
  }

  func review(_ game: ChessReviewModel.Game) {
    if chessReview?.game.id != game.id {
      chessReview?.stop()
      chessReview = ChessReviewModel(game)
    }
    isReviewing = true
  }

  func closeReview() { isReviewing = false }

  /// A game is waiting behind the review.
  var hasGameBehindReview: Bool {
    guard let match = session?.match else { return false }
    return match.outcome == nil && match.id != chessReview?.game.id
  }

  #if DEBUG
    private(set) var loopback: Loopback?
    private var robin: OnlineRobin?

    func useRelay(_ relay: RelayAddress?) {
      self.relay = relay
      showsOnline = true
    }

    /// Plays online within this app: a relay, and a scripted player who waits there.
    func startLocalRelay() async {
      let robin = OnlineRobin(games: games.filter { Game.online.contains($0.game) })
      self.robin = robin
      useRelay(await robin.start())
    }

    func startLoopback() {
      let loopback = Loopback(me: me, games: games)
      self.loopback = loopback
      session = loopback.mine
      loopback.start()
    }
  #endif

  private func configuration(
    role: Player, code anyCode: SessionCode, sessionID: @escaping @MainActor () -> UUID?,
    host: PeerHost? = nil
  ) -> Session.Configuration {
    let code: PairingCode
    switch anyCode {
    case .nearby(let nearby): code = nearby
    case .online(let online): return configuration(role: role, code: online)
    }
    let name = me.name
    var host = host
    var listener: NearbyListener?
    var configuration = Session.Configuration(games: games, store: store, tallies: tallies) {
      guard let id = sessionID() else { throw PeerError.unknownSession }
      guard role == .host else { return try await NearbyConnector.join(session: id, code: code) }
      let current =
        listener ?? NearbyListener(code: code, name: name, session: id, continuing: host)
      (listener, host) = (current, nil)
      return try await current.next()
    }
    configuration.stopConnecting = {
      listener?.stop()
      host?.stop()
      (listener, host) = (nil, nil)
    }
    configuration.maxPlayers = Player.allCases.count
    return configuration
  }
}

extension AppModel {
  /// Finds the other phone through the relay, now and after every lost connection.
  private func configuration(role: Player, code: OnlineCode) -> Session.Configuration {
    var configuration = Session.Configuration(
      games: games.filter { Game.online.contains($0.game) }, store: store, tallies: tallies
    ) { [weak self] in
      guard let relay = self?.relay else { throw PeerError.offline }
      return try await RelayConnector.connect(to: relay, code: code, role: role) {
        Task { @MainActor in self?.session?.reachedRelay() }
      }
    }
    // Mobile data can stop for a few seconds.
    configuration.heartbeat = .seconds(4)
    return configuration
  }
}

/// The games that can be played, with how to run them.
@MainActor
enum GameCatalog {
  static let definitions = [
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
    GameDefinition(.wavelength, rules: WavelengthRules.self),
    .airHockey,
    .pingPong,
    .tiltMaze,
    .reactor(),
  ]
}
