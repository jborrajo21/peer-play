import GameCore
import PeerKit
import SwiftUI

/// Who plays a match, by name, for games with more than two players.
struct Seats: Equatable {
  let me: Player
  /// In the order of their turns.
  let players: [Player]
  private let names: [Player: String]

  init(me: Player, players: [Player], names: [Player: String]) {
    (self.me, self.players, self.names) = (me, players, names)
  }

  @MainActor
  init(_ session: Session, _ match: any AnyMatch) {
    self.init(
      me: session.role, players: match.players,
      names: match.players.reduce(into: [:]) { $0[$1] = session.name(of: $1) })
  }

  /// The others, starting with whoever comes after this player.
  var others: [Player] { players.following(me) }
  var isPair: Bool { players.count == 2 }

  func name(_ player: Player) -> String { names[player] ?? "The other player" }

  // MARK: Pairs, in games that four play two against two

  /// This player's side first, then the others in the order of their turns.
  var sides: [Player] { [mySide] + players.sides.following(mySide) }
  var mySide: Player { players.side(of: me) }

  /// Whoever plays on a side, starting with this player.
  func members(of side: Player) -> [Player] {
    ([me] + others).filter { players.side(of: $0) == side }
  }

  /// Like "You", "Robin" or "You and Sam".
  func name(ofSide side: Player) -> String {
    members(of: side).map { $0 == me ? "You" : name($0) }.formatted(.list(type: .and))
  }

  /// For the sides next to each other.
  func alignment(of side: Player) -> HorizontalAlignment {
    side == mySide ? .leading : side == sides.last ? .trailing : .center
  }

  // MARK: Texts

  /// Whom to wait for before the next round.
  var waitingName: String { isPair ? name(me.other) : "the others" }

  /// "Your turn" or "Robin’s turn".
  func turn(of player: Player) -> String {
    player == me ? "Your turn" : "\(name(player))’s turn"
  }
}

/// The other players side by side, when there is more than one. Whose turn it is stands out.
struct OthersGrid<Content: View>: View {
  let seats: Seats
  /// Nil when everyone plays at the same time.
  let turn: Player?
  @ViewBuilder let content: (Player) -> Content

  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      ForEach(seats.others, id: \.self) { player in
        VStack(spacing: 6) {
          Text(seats.name(player))
            .font(.subheadline.weight(player == turn ? .bold : .regular))
            .foregroundStyle(.palette(player == turn ? .accent : .secondaryText))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
          content(player)
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background(Color(.surface), in: .rect(cornerRadius: 14))
        .overlay {
          RoundedRectangle(cornerRadius: 14)
            .strokeBorder(
              .palette(player == turn ? .accent : .line), lineWidth: player == turn ? 2 : 1)
        }
      }
    }
  }
}
