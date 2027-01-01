import SwiftUI

/// Every colour the games use, with a light and a dark value.
enum Palette: String, CaseIterable {
  case background, surface, line
  case text, secondaryText, accent, onAccent, warning
  case boardLight, boardDark, highlight, whitePiece, blackPiece
  case sea, shipHull, shipDeck, hit, onHit
  case table, puck, opponent, wall, gate, exit
  case cover, onCover
  case tableTop, onTableTop, ball, batHandle
  case brilliant
  case fourth

  /// How strongly `warning` covers the squares of a planned move. Pieces must stay clear on it.
  static let plannedOpacity = 0.2
  /// Of the boxes that somebody has in Dots and Boxes.
  static let takenOpacity = 0.22

  /// Of this player and then the others, in games where everyone has a colour.
  static let players: [Palette] = [.accent, .opponent, .exit, .fourth]

  /// Written as 0xRRGGBB.
  var values: (light: UInt32, dark: UInt32) {
    switch self {
    case .background: (0xF6F5F1, 0x17191D)
    case .surface: (0xFFFFFF, 0x262A31)
    case .line: (0xD9D8D2, 0x3A3F48)
    case .text: (0x1D2126, 0xF1F0EC)
    case .secondaryText: (0x5C636D, 0xAEB4BD)
    case .accent: (0x2B5BD7, 0x8FB2FF)
    case .onAccent: (0xFFFFFF, 0x101B33)
    case .warning: (0xB3261E, 0xFF8A80)
    case .boardLight: (0xE6EAF3, 0xC6CEDF)
    case .boardDark: (0x6B84B0, 0x5B74A3)
    case .highlight: (0xF4A261, 0xE8935A)
    case .whitePiece: (0xFAFAFA, 0xF4F4F2)
    case .blackPiece: (0x2B2A29, 0x232221)
    case .sea: (0xCFE1F0, 0x22384D)
    case .shipHull: (0x4A5C70, 0xB5C3D3)
    case .shipDeck: (0x8C9DB0, 0x6F8297)
    case .hit: (0xC62828, 0xE5484D)
    case .onHit: (0xFFFFFF, 0xFFFFFF)
    case .table: (0xE7EDF6, 0x20262F)
    case .puck: (0x1D2126, 0xF1F0EC)
    case .opponent: (0xC2412D, 0xFF8F78)
    case .wall: (0x3B4452, 0xC3CAD5)
    case .gate: (0xB4540A, 0xFFB061)
    case .exit: (0x1F7A3D, 0x6FD08C)
    case .cover: (0x3B4E8C, 0x6379C9)
    case .onCover: (0xFFFFFF, 0xFFFFFF)
    case .tableTop: (0x1F5C52, 0x1B4A43)
    case .onTableTop: (0xFFFFFF, 0xF1F0EC)
    case .ball: (0xFFB45C, 0xFFB45C)
    case .batHandle: (0x8A5A33, 0xB98558)
    case .brilliant: (0x0B7285, 0x4FD1DE)
    case .fourth: (0x7A35B5, 0xD3A4FF)
    }
  }

  var uiColor: UIColor {
    let values = values
    return UIColor { traits in
      Self.uiColor(traits.userInterfaceStyle == .dark ? values.dark : values.light)
    }
  }

  private static func uiColor(_ value: UInt32) -> UIColor {
    func part(_ shift: UInt32) -> CGFloat { CGFloat(value >> shift & 0xFF) / 255 }
    return UIColor(red: part(16), green: part(8), blue: part(0), alpha: 1)
  }
}

extension Color {
  init(_ palette: Palette) { self.init(uiColor: palette.uiColor) }

  static let shipHull = Color(Palette.shipHull)
  static let shipDeck = Color(Palette.shipDeck)
}

extension ShapeStyle where Self == Color {
  static func palette(_ palette: Palette) -> Color { Color(palette) }
}

// MARK: Layout

enum Spacing {
  /// Beside boards, which get nearly all of the screen's width.
  static let board: CGFloat = 8
  static let text: CGFloat = 16
}

/// Centres a game on the screen, and scrolls only when it does not fit.
struct GamePage<Content: View>: View {
  var spacing: CGFloat = 16
  /// The height of everything but the board, on an iPad. Only for games with much around it.
  var others: CGFloat = 0
  @ViewBuilder let content: Content
  @Environment(\.page) private var page

  var body: some View {
    GeometryReader { proxy in
      ScrollView {
        VStack(spacing: spacing * page.scale) { content }
          .padding(.vertical, 8)
          .frame(maxWidth: page.width(beside: others))
          // Otherwise cards shrink to a few points before the page scrolls.
          .fixedSize(horizontal: false, vertical: page.isLarge)
          .frame(maxWidth: .infinity, minHeight: proxy.size.height)
      }
      .scrollBounceBehavior(.basedOnSize)
    }
  }
}

extension View {
  /// Marks what the player looks at and touches most, so that tests can check where it is.
  func playArea() -> some View {
    accessibilityElement(children: .contain).accessibilityIdentifier("play-area")
  }

  /// A rounded panel on the page's background.
  func panel() -> some View {
    padding(Spacing.text)
      .frame(maxWidth: .infinity)
      .background(Color(.surface), in: .rect(cornerRadius: 20))
  }
}

// MARK: Buttons

/// Large and flat. The main action is filled.
struct GameButtonStyle: ButtonStyle {
  let isProminent: Bool
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    let isDestructive = configuration.role == .destructive
    configuration.label
      .font(.body.weight(.semibold))
      .multilineTextAlignment(.center)
      .padding(.horizontal, 20)
      .padding(.vertical, 8)
      .frame(minHeight: 48)
      .foregroundStyle(
        isProminent
          ? Color(isEnabled ? .onAccent : .secondaryText)
          : Color(isEnabled ? (isDestructive ? .warning : .accent) : .secondaryText)
      )
      .background(
        Color(isProminent && isEnabled ? .accent : .surface), in: .rect(cornerRadius: 14)
      )
      .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.palette(.line)) }
      .opacity(configuration.isPressed ? 0.7 : 1)
      .contentShape(.rect)
  }
}

extension ButtonStyle where Self == GameButtonStyle {
  static var game: GameButtonStyle { GameButtonStyle(isProminent: false) }
  static var gameProminent: GameButtonStyle { GameButtonStyle(isProminent: true) }
}

// MARK: SpriteKit

/// SpriteKit keeps the colour a node was given, so nodes are painted again when dark mode
/// changes.
@MainActor
struct Painter {
  private var coats: [(Palette, (UIColor) -> Void)] = []

  mutating func add(_ palette: Palette, _ paint: @escaping (UIColor) -> Void) {
    coats.append((palette, paint))
  }

  func paint(for scheme: ColorScheme) {
    let traits = UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)
    for (palette, paint) in coats { paint(palette.uiColor.resolvedColor(with: traits)) }
  }
}
