import GameCore
import ScopaRules
import SwiftUI

/// A card with an Italian suit. It shows its value, because that is what is added up.
struct ScopaCardView: View {
  let card: Card
  var width: CGFloat?

  var body: some View {
    GeometryReader { proxy in face(proxy.size.width) }
      .aspectRatio(1 / 1.4, contentMode: .fit)
      .frame(width: width)
      .accessibilityElement()
      .accessibilityLabel(card.scopaName)
  }

  private func face(_ width: CGFloat) -> some View {
    let shape = RoundedRectangle(cornerRadius: width * 0.14)
    return ZStack {
      // Cards are white in dark mode too, like real ones.
      shape.fill(.white)
      VStack(spacing: width * 0.04) {
        Text("\(card.scopaValue)")
          .font(.system(size: width * 0.44, weight: .bold, design: .rounded))
        ItalianSuitShape(suit: card.suit)
          .fill(style: FillStyle(eoFill: true))
          .frame(width: width * 0.42, height: width * 0.42)
        if card.scopaValue > 7 {
          Text(card.scopaRankName)
            .font(.system(size: width * 0.17, weight: .semibold, design: .rounded))
        }
      }
      .foregroundStyle(card.suit.italianColor)
      shape.strokeBorder(.black.opacity(0.25), lineWidth: 1)
    }
  }
}

/// A coin, a cup, a sword or a club.
struct ItalianSuitShape: Shape {
  let suit: Suit

  func path(in rect: CGRect) -> Path {
    let size = min(rect.width, rect.height)
    var path = Path()
    switch suit {
    case .diamonds:
      for inset in [0, 0.14, 0.3] {
        path.addEllipse(in: CGRect(x: inset, y: inset, width: 1 - 2 * inset, height: 1 - 2 * inset))
      }
    case .hearts:
      path.move(to: CGPoint(x: 0.14, y: 0.04))
      path.addLine(to: CGPoint(x: 0.86, y: 0.04))
      path.addCurve(
        to: CGPoint(x: 0.57, y: 0.6), control1: CGPoint(x: 0.88, y: 0.38),
        control2: CGPoint(x: 0.76, y: 0.55))
      path.addLine(to: CGPoint(x: 0.57, y: 0.8))
      path.addQuadCurve(to: CGPoint(x: 0.8, y: 0.96), control: CGPoint(x: 0.78, y: 0.82))
      path.addLine(to: CGPoint(x: 0.2, y: 0.96))
      path.addQuadCurve(to: CGPoint(x: 0.43, y: 0.8), control: CGPoint(x: 0.22, y: 0.82))
      path.addLine(to: CGPoint(x: 0.43, y: 0.6))
      path.addCurve(
        to: CGPoint(x: 0.14, y: 0.04), control1: CGPoint(x: 0.24, y: 0.55),
        control2: CGPoint(x: 0.12, y: 0.38))
      path.closeSubpath()
    case .spades:
      path.addLines([
        CGPoint(x: 0.5, y: 0), CGPoint(x: 0.6, y: 0.14), CGPoint(x: 0.6, y: 0.62),
        CGPoint(x: 0.82, y: 0.62), CGPoint(x: 0.82, y: 0.74), CGPoint(x: 0.57, y: 0.74),
        CGPoint(x: 0.57, y: 1), CGPoint(x: 0.43, y: 1), CGPoint(x: 0.43, y: 0.74),
        CGPoint(x: 0.18, y: 0.74), CGPoint(x: 0.18, y: 0.62), CGPoint(x: 0.4, y: 0.62),
        CGPoint(x: 0.4, y: 0.14),
      ])
      path.closeSubpath()
      path = path.rotated(by: .pi / 5)
    case .clubs:
      // Thick at the top, with the stump of a branch on each side.
      path.addLines([
        CGPoint(x: 0.36, y: 0), CGPoint(x: 0.64, y: 0), CGPoint(x: 0.7, y: 0.14),
        CGPoint(x: 0.66, y: 0.28), CGPoint(x: 0.84, y: 0.22), CGPoint(x: 0.88, y: 0.34),
        CGPoint(x: 0.63, y: 0.46), CGPoint(x: 0.6, y: 0.94), CGPoint(x: 0.5, y: 1),
        CGPoint(x: 0.4, y: 0.94), CGPoint(x: 0.38, y: 0.62), CGPoint(x: 0.16, y: 0.52),
        CGPoint(x: 0.2, y: 0.4), CGPoint(x: 0.36, y: 0.45), CGPoint(x: 0.34, y: 0.28),
        CGPoint(x: 0.3, y: 0.14),
      ])
      path.closeSubpath()
      path = path.rotated(by: .pi / 10)
    }
    return path.applying(
      .init(translationX: rect.midX - size / 2, y: rect.midY - size / 2).scaledBy(x: size, y: size))
  }
}

extension Path {
  /// Around the middle of the unit square.
  fileprivate func rotated(by angle: Double) -> Path {
    applying(
      .init(translationX: 0.5, y: 0.5).rotated(by: angle).translatedBy(x: -0.5, y: -0.5))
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

  /// Always on white.
  fileprivate var italianColor: Color {
    switch self {
    case .diamonds: Color(red: 0.6, green: 0.4, blue: 0)
    case .hearts: Color(red: 0.75, green: 0.1, blue: 0.14)
    case .spades: Color(red: 0.13, green: 0.32, blue: 0.72)
    case .clubs: Color(red: 0.1, green: 0.42, blue: 0.2)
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
