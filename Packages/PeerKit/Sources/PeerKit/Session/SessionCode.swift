import GameCore

/// How the phones of a session find each other.
public enum SessionCode: Equatable, Sendable {
  case nearby(PairingCode)
  case online(OnlineCode)

  /// The two kinds have different lengths, so the text tells which one it is.
  public init?(_ text: String) {
    if let code = PairingCode(text) {
      self = .nearby(code)
    } else if let code = OnlineCode(text) {
      self = .online(code)
    } else {
      return nil
    }
  }

  public var text: String {
    switch self {
    case .nearby(let code): code.digits
    case .online(let code): code.text
    }
  }

  public var isOnline: Bool {
    if case .online = self { true } else { false }
  }
}

extension Game {
  /// The games with turns. In the others, a delay of a tenth of a second can be felt, or people
  /// have to hear each other.
  public static let online: [Game] = [
    .battleships, .checkers, .chess, .connectFour, .dotsAndBoxes, .liarsDice, .dominoes, .pool,
    .crazyEights, .poker, .blackjack, .scopa,
  ]
}
