import GameCore
import ScopaRules
import SwiftUI

/// A card from an Italian deck. The small number helps with the figures, which are worth 8 to 10.
struct ScopaCardView: View {
  static let height = 1.6

  let card: Card
  var width: CGFloat?

  var body: some View {
    Canvas { context, size in
      context.scaleBy(
        x: size.width / ScopaCardArt.size.width, y: size.height / ScopaCardArt.size.height)
      ScopaCardArt(context: context).draw(card)
      let number = context.resolve(
        Text("\(card.scopaValue)")
          .font(.system(size: 14, weight: .bold, design: .serif))
          .foregroundStyle(ScopaCardArt.ink))
      context.draw(number, at: CGPoint(x: 11, y: 12))
      // The figures stand there.
      guard card.scopaValue < 8 else { return }
      context.rotate(by: .degrees(180))
      context.draw(number, at: CGPoint(x: -89, y: -148))
    }
    // Cards are light in dark mode too, like real ones.
    .background(ScopaCardArt.paper)
    .aspectRatio(1 / Self.height, contentMode: .fit)
    .frame(width: width)
    .clipShape(.rect(cornerRadius: 6))
    .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.black.opacity(0.3), lineWidth: 1) }
    .accessibilityElement()
    .accessibilityLabel(card.scopaName)
  }
}

extension Suit {
  var italianName: String {
    switch self {
    case .diamonds: "Coins"
    case .hearts: "Cups"
    case .spades: "Swords"
    case .clubs: "Clubs"
    }
  }
}

extension Card {
  var scopaRankName: String {
    switch rank {
    case .ace: "Ace"
    case .jack: "Jack"
    case .queen: "Knight"
    case .king: "King"
    default: "\(rank.rawValue)"
    }
  }

  /// Like "7 of Coins" or "Knight of Cups".
  var scopaName: String { "\(scopaRankName) of \(suit.italianName)" }
}

extension [Card] {
  /// Like "3 of Cups and 4 of Swords".
  var scopaNames: String { map(\.scopaName).formatted(.list(type: .and)) }
}
