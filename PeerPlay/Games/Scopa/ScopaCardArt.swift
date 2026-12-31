import GameCore
import ScopaRules
import SwiftUI

/// Draws the cards of an Italian deck, in the manner of the ones from Naples: as many coins, cups,
/// swords or clubs as the card is worth, and a jack, a knight on a horse or a king.
/// Everything is drawn on a card that is 100 wide and 160 high.
struct ScopaCardArt {
  static let size = CGSize(width: 100, height: 160)

  static let paper = Color(red: 0.985, green: 0.96, blue: 0.89)
  static let ink = Color(red: 0.17, green: 0.13, blue: 0.11)
  private static let gold = Color(red: 0.93, green: 0.71, blue: 0.2)
  private static let bronze = Color(red: 0.72, green: 0.47, blue: 0.1)
  private static let red = Color(red: 0.78, green: 0.18, blue: 0.16)
  private static let blue = Color(red: 0.18, green: 0.38, blue: 0.67)
  private static let steel = Color(red: 0.72, green: 0.82, blue: 0.9)
  private static let green = Color(red: 0.25, green: 0.54, blue: 0.29)
  private static let skin = Color(red: 0.96, green: 0.81, blue: 0.66)
  private static let brown = Color(red: 0.45, green: 0.27, blue: 0.14)

  let context: GraphicsContext

  func draw(_ card: Card) {
    let value = card.scopaValue
    switch value {
    case 1: pip(card.suit, at: CGPoint(x: 50, y: 80), size: card.suit == .diamonds ? 34 : 50)
    case 2...7:
      let (places, size) = Self.layout(of: value)
      for place in places { pip(card.suit, at: place, size: size) }
    case 8: jack(card.suit)
    case 9: knight(card.suit)
    default: king(card.suit)
    }
  }

  private static func layout(of value: Int) -> ([CGPoint], Double) {
    let (places, size): ([(Double, Double)], Double) =
      switch value {
      case 2: ([(50, 48), (50, 112)], 25)
      case 3: ([(27, 40), (50, 80), (73, 120)], 19)
      case 4: ([(28, 46), (72, 46), (28, 114), (72, 114)], 20)
      case 5: ([(27, 40), (73, 40), (50, 80), (27, 120), (73, 120)], 17)
      case 6: ([(30, 40), (70, 40), (30, 80), (70, 80), (30, 120), (70, 120)], 18)
      default:
        ([(26, 37), (74, 37), (50, 59), (26, 82), (74, 82), (26, 122), (74, 122)], 15)
      }
    return (places.map { CGPoint(x: $0.0, y: $0.1) }, size)
  }

  // MARK: Suits

  /// `size` is about half the height.
  private func pip(_ suit: Suit, at centre: CGPoint, size: Double) {
    var moved = context
    moved.translateBy(x: centre.x, y: centre.y)
    moved.scaleBy(x: size / 20, y: size / 20)
    let art = ScopaCardArt(context: moved)
    switch suit {
    case .diamonds: art.coin()
    case .hearts: art.cup()
    case .spades: art.sword()
    case .clubs: art.club()
    }
  }

  // The four suits are drawn around zero, from -20 to 20.

  private func coin() {
    circle(0, 0, 19, Self.gold)
    circle(0, 0, 15.5, Self.red, line: 0.6)
    for index in 0..<8 {
      var turned = context
      turned.rotate(by: .degrees(Double(index) * 45))
      ScopaCardArt(context: turned).shape(
        "M0 -4 C6 -8 4 -14 0 -15 C-4 -14 -6 -8 0 -4 Z", Self.gold, 0.6)
    }
    circle(0, 0, 5.5, Self.blue, line: 0.6)
    circle(0, 0, 2.6, Self.gold, line: 0.4)
  }

  private func cup() {
    shape("M-4 5 L4 5 L3 12 L-3 12 Z", Self.gold)
    shape("M-11 19 C-10 13 -4 11 0 11 C4 11 10 13 11 19 Z", Self.red)
    shape("M-14 -15 C-15 -2 -8 7 0 7 C8 7 15 -2 14 -15 Z", Self.gold)
    shape("M-13.6 -8 L13.6 -8 C13 -4 12 -2 11 0 L-11 0 C-12 -2 -13 -4 -13.6 -8 Z", Self.blue, 0.7)
    for x in [-7.5, 0, 7.5] { circle(x, -4, 2.2, Self.gold, line: 0.4) }
    ellipse(0, -15, 14, 4, Self.red)
  }

  private func sword() {
    var turned = context
    turned.rotate(by: .degrees(28))
    let art = ScopaCardArt(context: turned)
    art.shape("M0 -23 L3.6 -17 L3 8 L-3 8 L-3.6 -17 Z", Self.steel)
    art.shape("M0 -23 L3.6 -17 L3 8 L0 8 Z", Self.blue, 0.5)
    art.shape("M-10 7 C-6 10 6 10 10 7 L10 11 C6 13 -6 13 -10 11 Z", Self.gold)
    art.shape("M-2.2 12 L2.2 12 L2.2 19 L-2.2 19 Z", Self.red)
    art.circle(0, 20.5, 3, Self.gold)
  }

  private func club() {
    var turned = context
    turned.rotate(by: .degrees(28))
    let art = ScopaCardArt(context: turned)
    art.shape("M-5 -9 L-13 -15 L-10 -19 L-3 -14 Z", Self.green)
    art.shape("M4 -2 L12 -8 L14 -3 L5 5 Z", Self.green)
    art.shape(
      "M-5 -20 C-2 -23 4 -23 6 -20 C8 -12 6 -6 5 0 C5 8 4 14 3 21 L-3 21 C-3 14 -5 8 -5 0 C-7 -8 -7 -14 -5 -20 Z",
      Self.green)
    art.ellipse(0.5, -20.5, 5, 2.4, Self.gold)
    art.ellipse(-11.5, -17, 1.8, 2.8, Self.gold, line: 0.6)
    art.ellipse(13, -5.5, 1.8, 2.8, Self.gold, line: 0.6)
    art.shape("M-4.6 10 L4.3 10 L3.8 15 L-4 15 Z", Self.red, 0.7)
    art.line("M-2 -14 C-1 -8 -2 -4 -1 2 M2 -10 C3 -4 1 0 2 6", 0.6)
  }

  // MARK: People

  private func clothes(_ suit: Suit) -> (coat: Color, trim: Color, legs: Color) {
    switch suit {
    case .diamonds: (Self.red, Self.gold, Self.blue)
    case .hearts: (Self.blue, Self.gold, Self.red)
    case .spades: (Self.green, Self.red, Self.blue)
    case .clubs: (Self.gold, Self.red, Self.green)
    }
  }

  private func jack(_ suit: Suit) {
    let (coat, trim, legs) = clothes(suit)
    ground()
    shape("M36 66 C26 80 22 100 20 122 L44 114 Z", trim)
    shape("M39 104 L49 104 L48 142 L40 142 Z", legs)
    shape("M52 104 L62 104 L60 142 L53 142 Z", legs)
    shape("M41 140 L48 140 L48 148 L31 148 C32 143 37 142 41 140 Z", Self.brown)
    shape("M53 140 L60 140 C64 142 69 143 70 148 L53 148 Z", Self.brown)
    // The hand that holds the card's suit.
    shape("M58 65 L74 72 L82 58 L76 54 L71 61 L62 58 Z", coat)
    shape("M37 63 C44 58 57 58 63 63 L62 86 L69 110 C58 116 42 116 31 110 L39 86 Z", coat)
    shape("M39 84 L62 84 L63 90 L38 90 Z", trim)
    shape("M32.5 104 L67 104 L69 110 C58 116 42 116 31 110 Z", trim, 0.7)
    shape("M38 63 L28 78 L38 92 L42 87 L36 78 L44 69 Z", coat)
    circle(41, 90, 3.2, Self.skin, line: 0.8)
    line("M50 61 L50 83", 0.8)
    for y in [66.0, 72, 78] { circle(50, y, 1.5, Self.gold, line: 0.4) }
    head(x: 50, y: 46)
    shape("M37 41 C36 28 60 24 64 40 C56 37 46 37 37 41 Z", trim)
    shape("M60 32 C68 22 78 24 80 30 C74 29 68 34 63 38 Z", Self.paper)
    pip(suit, at: CGPoint(x: 80, y: 48), size: 14)
    circle(79, 58, 3.4, Self.skin, line: 0.8)
  }

  private func knight(_ suit: Suit) {
    let (coat, trim, legs) = clothes(suit)
    let horse = suit == .diamonds || suit == .clubs ? Self.paper : Self.brown
    let mane = suit == .diamonds || suit == .clubs ? Self.bronze : Self.ink
    ground()
    shape("M84 94 C98 98 98 120 93 136 C89 124 88 112 80 106 Z", mane)
    // The far legs.
    shape("M36 114 L19 118 L15 131 L21 133 L25 125 L42 122 Z", horse)
    shape("M74 118 L70 134 L72 148 L79 148 L78 134 L84 118 Z", horse)
    shape(
      "M34 92 C42 86 72 84 82 92 C92 98 92 114 87 122 L88 134 L90 148 L82 148 L79 134 L75 122 C66 127 54 127 46 124 L44 134 L45 148 L37 148 L36 134 L33 118 C28 112 27 104 27 97 L20 93 C15 97 9 96 7 90 C9 80 16 73 23 69 L24 61 L30 67 C38 72 41 82 40 90 Z",
      horse)
    shape("M27 63 C39 66 46 80 44 94 L37 92 C38 80 34 73 26 69 Z", mane)
    circle(21, 78, 1.5, Self.ink, line: 0)
    line("M11 84 L20 92 M23 70 L16 88 M18 87 C28 92 38 88 48 84", 1.4, Self.red)
    shape("M46 87 L74 87 L78 110 C66 114 54 114 43 110 Z", trim)
    shape("M54 86 L66 86 L62 112 L62 122 L52 126 L48 123 L54 116 Z", legs)
    shape("M53 116 L63 117 L62 124 L48 127 C47 123 51 121 53 121 Z", Self.brown)
    shape("M68 54 C82 60 88 78 88 94 L70 84 Z", trim)
    shape("M52 58 L38 60 L30 50 L25 54 L35 69 L54 70 Z", coat)
    shape("M50 57 C56 52 66 52 71 57 L70 90 L51 90 Z", coat)
    shape("M51 78 L70 78 L70 83 L51 83 Z", Self.gold, 0.8)
    head(x: 60, y: 41)
    shape("M46 36 C46 25 70 20 75 35 C66 32 56 33 46 36 Z", trim)
    shape("M70 28 C78 18 88 22 89 30 C82 26 77 30 73 35 Z", Self.paper)
    pip(suit, at: CGPoint(x: 27, y: 39), size: 14)
    circle(28, 51, 3.4, Self.skin, line: 0.8)
  }

  private func king(_ suit: Suit) {
    let (coat, trim, legs) = clothes(suit)
    ground()
    shape("M34 64 C22 84 18 118 14 148 L86 148 C82 118 78 84 66 64 Z", trim)
    shape("M37 63 C44 58 56 58 63 63 L70 148 L30 148 Z", coat)
    shape("M44 62 L56 62 L58 148 L42 148 Z", Self.paper)
    for y in stride(from: 72.0, through: 140, by: 11) {
      shape("M50 \(y) L51.6 \(y + 5) L48.4 \(y + 5) Z", Self.ink, 0)
    }
    shape("M37 92 L63 92 L64 98 L36 98 Z", Self.gold)
    shape("M31 142 L69.5 142 L70 148 L30 148 Z", legs, 0.8)
    shape("M60 63 L72 74 L82 62 L77 56 L71 62 L64 58 Z", coat)
    shape("M40 63 L26 80 L36 94 L42 88 L36 80 L46 70 Z", coat)
    circle(41, 91, 3.4, Self.skin, line: 0.8)
    // Ermine around the shoulders.
    shape("M35 66 C42 74 58 74 65 66 C62 58 38 58 35 66 Z", Self.paper)
    head(x: 50, y: 45)
    shape(
      "M39.5 46 C40 62 46 68 50 68 C54 68 60 62 60.5 46 C57 53 54 52 50 52 C46 52 43 53 39.5 46 Z",
      Self.brown)
    line("M47.5 55 C49 56.5 51 56.5 52.5 55", 1, Self.red)
    shape("M37 38 L35 22 L43 30 L50 18 L57 30 L65 22 L63 38 C55 35 45 35 37 38 Z", Self.gold)
    circle(50, 30, 2.2, Self.red, line: 0.5)
    for (x, y) in [(35.0, 21.0), (50, 17), (65, 21)] { circle(x, y, 2, Self.blue, line: 0.5) }
    pip(suit, at: CGPoint(x: 81, y: 51), size: 14)
    circle(79.5, 60, 3.4, Self.skin, line: 0.8)
  }

  private func head(x: Double, y: Double) {
    shape(
      "M\(x - 12) \(y - 5) C\(x - 15) \(y + 6) \(x - 13) \(y + 13) \(x - 8) \(y + 13) L\(x + 8) \(y + 13) C\(x + 13) \(y + 13) \(x + 15) \(y + 6) \(x + 12) \(y - 5) Z",
      Self.brown)
    shape(
      "M\(x - 4) \(y + 7) L\(x + 4) \(y + 7) L\(x + 5) \(y + 16) L\(x - 5) \(y + 16) Z", Self.skin)
    ellipse(x, y + 1, 9, 10.5, Self.skin)
    for side in [-1.0, 1] {
      circle(x + side * 3.6, y, 1.1, Self.ink, line: 0)
      line("M\(x + side * 2) \(y - 3) L\(x + side * 5.4) \(y - 3)", 0.8)
    }
    line("M\(x) \(y) L\(x - 1.2) \(y + 4) L\(x + 0.6) \(y + 4)", 0.7)
    line(
      "M\(x - 2.4) \(y + 7) C\(x - 1) \(y + 8.2) \(x + 1) \(y + 8.2) \(x + 2.4) \(y + 7)", 1,
      Self.red)
  }

  private func ground() {
    shape("M8 148 C30 143 70 143 92 148 L92 152 L8 152 Z", Self.green, 0.8)
  }

  // MARK: Pen

  private func shape(_ text: String, _ color: Color, _ line: Double = 1.1) {
    draw(Path(drawing: text), color, line)
  }

  private func circle(
    _ x: Double, _ y: Double, _ radius: Double, _ color: Color, line: Double = 1.1
  ) {
    ellipse(x, y, radius, radius, color, line: line)
  }

  private func ellipse(
    _ x: Double, _ y: Double, _ width: Double, _ height: Double, _ color: Color, line: Double = 1.1
  ) {
    let rect = CGRect(x: x - width, y: y - height, width: 2 * width, height: 2 * height)
    draw(Path(ellipseIn: rect), color, line)
  }

  private func draw(_ path: Path, _ color: Color, _ line: Double) {
    context.fill(path, with: .color(color))
    if line > 0 {
      context.stroke(
        path, with: .color(Self.ink), style: StrokeStyle(lineWidth: line, lineJoin: .round))
    }
  }

  private func line(_ text: String, _ width: Double, _ color: Color = Self.ink) {
    context.stroke(
      Path(drawing: text), with: .color(color),
      style: StrokeStyle(lineWidth: width, lineCap: .round))
  }
}

extension Path {
  /// Reads "M x y", "L x y", "C x y x y x y" and "Z", with spaces between all numbers.
  fileprivate init(drawing text: String) {
    self.init()
    var command: Character = "M"
    var numbers: [Double] = []
    for word in text.split(separator: " ") {
      var word = word
      if let first = word.first, first.isLetter {
        command = first
        word = word.dropFirst()
      }
      if command == "Z" { closeSubpath() }
      guard let number = Double(word) else { continue }
      numbers.append(number)
      guard numbers.count == (command == "C" ? 6 : 2) else { continue }
      let points = stride(from: 0, to: numbers.count, by: 2).map {
        CGPoint(x: numbers[$0], y: numbers[$0 + 1])
      }
      numbers = []
      switch command {
      case "M": move(to: points[0])
      case "L": addLine(to: points[0])
      default: addCurve(to: points[2], control1: points[0], control2: points[1])
      }
    }
  }
}
