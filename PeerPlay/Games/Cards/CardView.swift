import GameCore
import SwiftUI

/// A playing card. A nil card is face down. Without a width it fills the space it gets.
struct CardView: View {
  let card: Card?
  var width: CGFloat?

  var body: some View {
    GeometryReader { proxy in face(proxy.size.width) }
      .aspectRatio(1 / 1.4, contentMode: .fit)
      .frame(width: width)
      .accessibilityElement()
      .accessibilityLabel(card?.name ?? "Face-down card")
  }

  private func face(_ width: CGFloat) -> some View {
    let shape = RoundedRectangle(cornerRadius: width * 0.14)
    return ZStack {
      if let card {
        // Cards are white in dark mode too, like real ones.
        shape.fill(.white)
        VStack(spacing: width * 0.04) {
          Text(card.rank.symbol)
            .font(.system(size: width * 0.46, weight: .bold, design: .rounded))
          Image(systemName: card.suit.symbolName)
            .font(.system(size: width * 0.38))
        }
        .foregroundStyle(card.suit.isRed ? Color(red: 0.78, green: 0.07, blue: 0.12) : .black)
      } else {
        shape.fill(.palette(.cover))
        shape.inset(by: width * 0.1).stroke(.palette(.onCover).opacity(0.6), lineWidth: 1.5)
      }
      shape.strokeBorder(.black.opacity(0.25), lineWidth: 1)
    }
  }
}

/// A card that turns over when it gets a face.
struct FlippingCardView: View {
  let card: Card?
  let width: CGFloat
  var delay = 0.0
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    TurnedCard(card: card, width: width, angle: card == nil ? 0 : 180)
      .animation(reduceMotion ? nil : .easeInOut(duration: 0.5).delay(delay), value: card)
  }
}

/// Shows the back up to a quarter turn, and then the face.
private struct TurnedCard: View, Animatable {
  let card: Card?
  let width: CGFloat
  var angle: Double

  nonisolated var animatableData: Double {
    get { angle }
    set { angle = newValue }
  }

  var body: some View {
    let isFaceUp = angle >= 90
    CardView(card: isFaceUp ? card : nil, width: width)
      .rotation3DEffect(.degrees(isFaceUp ? angle - 180 : angle), axis: (x: 0, y: 1, z: 0))
  }
}

/// The player's cards in rows, sorted, so that every card is fully visible.
struct HandView: View {
  let cards: [Card]
  let isPlayable: (Card) -> Bool
  let onTap: (Card) -> Void

  var body: some View {
    CentredGrid(columns: cards.count <= 8 ? 4 : cards.count <= 15 ? 5 : 7) {
      ForEach(cards.sorted(by: Card.isBefore), id: \.self) { card in
        let playable = isPlayable(card)
        Button {
          onTap(card)
        } label: {
          CardView(card: card)
            .overlay {
              if playable {
                RoundedRectangle(cornerRadius: 10).strokeBorder(.palette(.accent), lineWidth: 3)
              }
            }
            .offset(y: playable ? -4 : 0)
        }
        .buttonStyle(CardButtonStyle())
        .disabled(!playable)
        .accessibilityLabel(card.name)
        .accessibilityIdentifier("card-\(card.rank.symbol)-\(card.suit.rawValue)")
      }
    }
  }
}

/// Unlike the system's styles, it does not dim disabled cards. Players plan with those too.
private struct CardButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.scaleEffect(configuration.isPressed ? 0.94 : 1)
  }
}

extension Suit {
  var symbolName: String {
    switch self {
    case .clubs: "suit.club.fill"
    case .diamonds: "suit.diamond.fill"
    case .hearts: "suit.heart.fill"
    case .spades: "suit.spade.fill"
    }
  }

  var name: String { rawValue.capitalized }
}

extension Rank {
  /// Like "10" or "K".
  var symbol: String {
    switch self {
    case .jack: "J"
    case .queen: "Q"
    case .king: "K"
    case .ace: "A"
    default: "\(rawValue)"
    }
  }

  var name: String {
    switch self {
    case .jack: "Jack"
    case .queen: "Queen"
    case .king: "King"
    case .ace: "Ace"
    default: "\(rawValue)"
    }
  }
}

extension Card {
  /// Like "Queen of Hearts".
  var name: String { "\(rank.name) of \(suit.name)" }

  /// By suit and then rank, for showing a hand.
  static func isBefore(_ left: Card, _ right: Card) -> Bool {
    left.suit == right.suit ? left.rank < right.rank : left.suit.rawValue < right.suit.rawValue
  }
}
