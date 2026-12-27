import BattleshipsRules
import CheckersRules
import ChessRules
import CrazyEightsRules
import Foundation
import GameCore
import LiarsDiceRules
import Observation
import PeerKit
import PokerRules
import UIKit

@MainActor @Observable
final class AppModel {
  private(set) var me: PlayerIdentity
  private(set) var session: Session?
  /// A session from an earlier launch that can be resumed.
  private(set) var saved: SavedSession?
  /// The saved session was damaged or from another version.
  private(set) var discardedSave = false
  /// The last chess game that was reviewed. It belongs to the app and not to its match, so that
  /// it stays open when the other player starts a new game or leaves.
  private(set) var chessReview: ChessReviewModel?
  private(set) var isReviewing = false

  let games: [GameDefinition]
  private let identities: IdentityStore
  private let store: SessionStore
  private let tallies: TallyStore

  init(
    games: [GameDefinition] = GameCatalog.definitions,
    folder: URL = .applicationSupportDirectory.appending(path: "PeerPlay"),
    defaults: UserDefaults = .standard
  ) {
    self.games = games
    identities = IdentityStore(defaults: defaults)
    store = SessionStore(folder: folder)
    tallies = TallyStore(folder: folder)
    me = identities.load(defaultName: UIDevice.current.name)
    switch store.load() {
    case .nothing: break
    case .loaded(let session): saved = session
    case .discarded: discardedSave = true
    }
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

  func startSession(role: Player, code: PairingCode, id: UUID?, transport: any ByteTransport) {
    saved = nil
    let session = Session(
      role: role, code: code, me: me, id: id,
      configuration: configuration(
        role: role, code: code,
        sessionID: { [weak self] in
          self?.session?.id
        }))
    self.session = session
    session.start(with: transport)
  }

  func resumeSavedSession() {
    guard let saved, let code = PairingCode(saved.code) else { return }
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
    session?.leave()
    session = nil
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

    func startLoopback() {
      let loopback = Loopback(me: me, games: games)
      self.loopback = loopback
      session = loopback.mine
      loopback.start()
    }
  #endif

  private func configuration(
    role: Player, code: PairingCode, sessionID: @escaping @MainActor () -> UUID?
  ) -> Session.Configuration {
    let name = me.name
    return Session.Configuration(games: games, store: store, tallies: tallies) {
      guard let id = sessionID() else { throw PeerError.unknownSession }
      return switch role {
      case .host: try await NearbyConnector.host(code: code, name: name, session: id)
      case .guest: try await NearbyConnector.join(session: id, code: code)
      }
    }
  }
}

/// The games that can be played, with how to run them.
@MainActor
enum GameCatalog {
  static let definitions = [
    GameDefinition(.battleships, rules: BattleshipsRules.self),
    GameDefinition(.checkers, rules: CheckersRules.self),
    GameDefinition(.chess, rules: ChessRules.self),
    GameDefinition(.liarsDice, rules: LiarsDiceRules.self),
    GameDefinition(.crazyEights, rules: CrazyEightsRules.self),
    GameDefinition(.poker, rules: PokerRules.self),
    .airHockey,
    .pingPong,
    .tiltMaze,
    .reactor(),
  ]
}
