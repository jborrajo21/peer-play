/// The games in the app, in menu order. Raw values are sent between phones and saved to disk.
public enum Game: String, CaseIterable, Codable, Sendable {
  case battleships, checkers, chess, connectFour, dotsAndBoxes, liarsDice, dominoes, pool,
    crazyEights,
    poker,
    blackjack, scopa,
    airHockey, pingPong, tiltMaze, reactor, wavelength

  public var title: String {
    switch self {
    case .battleships: "Battleships"
    case .checkers: "Checkers"
    case .chess: "Chess"
    case .connectFour: "Connect Four"
    case .dotsAndBoxes: "Dots and Boxes"
    case .liarsDice: "Liar’s Dice"
    case .dominoes: "Dominoes"
    case .pool: "8-Ball Pool"
    case .crazyEights: "Crazy Eights"
    case .poker: "Poker"
    case .blackjack: "Blackjack"
    case .scopa: "Scopa"
    case .airHockey: "Air Hockey"
    case .pingPong: "Ping Pong"
    case .tiltMaze: "Tilt Maze"
    case .reactor: "Reactor"
    case .wavelength: "Wavelength"
    }
  }
}
