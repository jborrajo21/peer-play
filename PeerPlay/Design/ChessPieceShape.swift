import ChessRules
import SwiftUI

/// Our own flat chess pieces, drawn in a square from 0 to 1 that grows downwards.
struct ChessPieceShape: Shape {
  let kind: Kind

  func path(in rect: CGRect) -> Path {
    Self.outline(of: kind).applying(Self.fit(rect))
  }

  /// Lines drawn on top of the piece, such as a bishop's cut.
  struct Details: Shape {
    let kind: Kind

    func path(in rect: CGRect) -> Path {
      ChessPieceShape.details(of: kind).applying(ChessPieceShape.fit(rect))
    }
  }

  private static func fit(_ rect: CGRect) -> CGAffineTransform {
    let size = min(rect.width, rect.height)
    return CGAffineTransform(
      a: size, b: 0, c: 0, d: size, tx: rect.midX - size / 2, ty: rect.midY - size / 2)
  }

  static func outline(of kind: Kind) -> Path {
    switch kind {
    case .pawn: pawn
    case .knight: knight
    case .bishop: bishop
    case .rook: rook
    case .queen: queen
    case .king: king
    }
  }

  private static func details(of kind: Kind) -> Path {
    Path { path in
      switch kind {
      case .pawn: break
      case .knight:
        path.addEllipse(in: CGRect(x: 0.375, y: 0.28, width: 0.045, height: 0.045))
        path.move(to: CGPoint(x: 0.6, y: 0.24))
        path.addQuadCurve(to: CGPoint(x: 0.7, y: 0.66), control: CGPoint(x: 0.75, y: 0.42))
      case .bishop:
        path.move(to: CGPoint(x: 0.5, y: 0.28))
        path.addLine(to: CGPoint(x: 0.5, y: 0.46))
        path.move(to: CGPoint(x: 0.42, y: 0.37))
        path.addLine(to: CGPoint(x: 0.58, y: 0.37))
      case .rook:
        path.move(to: CGPoint(x: 0.34, y: 0.33))
        path.addLine(to: CGPoint(x: 0.66, y: 0.33))
        path.move(to: CGPoint(x: 0.33, y: 0.72))
        path.addLine(to: CGPoint(x: 0.67, y: 0.72))
      case .queen:
        path.move(to: CGPoint(x: 0.29, y: 0.7))
        path.addQuadCurve(to: CGPoint(x: 0.71, y: 0.7), control: CGPoint(x: 0.5, y: 0.65))
      case .king:
        path.move(to: CGPoint(x: 0.5, y: 0.4))
        path.addLine(to: CGPoint(x: 0.5, y: 0.64))
        path.move(to: CGPoint(x: 0.29, y: 0.71))
        path.addQuadCurve(to: CGPoint(x: 0.71, y: 0.71), control: CGPoint(x: 0.5, y: 0.66))
      }
    }
  }

  // MARK: Parts

  private static func bar(_ left: CGFloat, _ top: CGFloat, _ right: CGFloat, _ bottom: CGFloat)
    -> Path
  {
    let rect = CGRect(x: left, y: top, width: right - left, height: bottom - top)
    return Path(roundedRect: rect, cornerRadius: min(rect.width, rect.height) * 0.35)
  }

  private static func ball(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> Path {
    Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
  }

  /// A skirt that widens in a curve from the neck to the base.
  private static func skirt(neck: CGFloat, top: CGFloat, foot: CGFloat) -> Path {
    Path { path in
      path.move(to: CGPoint(x: 0.5 - neck, y: top))
      path.addLine(to: CGPoint(x: 0.5 + neck, y: top))
      path.addCurve(
        to: CGPoint(x: 0.5 + foot, y: 0.86), control1: CGPoint(x: 0.5 + neck, y: 0.68),
        control2: CGPoint(x: 0.5 + foot * 0.8, y: 0.74))
      path.addLine(to: CGPoint(x: 0.5 - foot, y: 0.86))
      path.addCurve(
        to: CGPoint(x: 0.5 - neck, y: top), control1: CGPoint(x: 0.5 - foot * 0.8, y: 0.74),
        control2: CGPoint(x: 0.5 - neck, y: 0.68))
      path.closeSubpath()
    }
  }

  private static func joined(_ parts: Path...) -> Path {
    parts.dropFirst().reduce(parts[0]) { $0.union($1) }
  }

  private static let pawn = joined(
    ball(0.5, 0.36, 0.145), bar(0.35, 0.46, 0.65, 0.535), skirt(neck: 0.085, top: 0.5, foot: 0.22),
    bar(0.24, 0.82, 0.76, 0.93))

  private static let rook = joined(
    bar(0.22, 0.09, 0.375, 0.27), bar(0.4225, 0.09, 0.5775, 0.27), bar(0.625, 0.09, 0.78, 0.27),
    bar(0.22, 0.19, 0.78, 0.335),
    Path { path in
      path.addLines([
        CGPoint(x: 0.32, y: 0.3), CGPoint(x: 0.68, y: 0.3), CGPoint(x: 0.71, y: 0.85),
        CGPoint(x: 0.29, y: 0.85),
      ])
      path.closeSubpath()
    },
    bar(0.25, 0.72, 0.75, 0.85), bar(0.19, 0.82, 0.81, 0.93))

  private static let bishop = joined(
    ball(0.5, 0.12, 0.055),
    Path { path in
      path.move(to: CGPoint(x: 0.5, y: 0.14))
      path.addCurve(
        to: CGPoint(x: 0.6, y: 0.58), control1: CGPoint(x: 0.66, y: 0.24),
        control2: CGPoint(x: 0.76, y: 0.44))
      path.addLine(to: CGPoint(x: 0.4, y: 0.58))
      path.addCurve(
        to: CGPoint(x: 0.5, y: 0.14), control1: CGPoint(x: 0.24, y: 0.44),
        control2: CGPoint(x: 0.34, y: 0.24))
      path.closeSubpath()
    },
    bar(0.34, 0.56, 0.66, 0.635), skirt(neck: 0.095, top: 0.6, foot: 0.24),
    bar(0.2, 0.82, 0.8, 0.93))

  private static let queen = joined(
    ball(0.12, 0.27, 0.05), ball(0.3, 0.16, 0.05), ball(0.5, 0.12, 0.055), ball(0.7, 0.16, 0.05),
    ball(0.88, 0.27, 0.05),
    Path { path in
      path.addLines([
        CGPoint(x: 0.12, y: 0.27), CGPoint(x: 0.29, y: 0.48), CGPoint(x: 0.3, y: 0.16),
        CGPoint(x: 0.42, y: 0.44), CGPoint(x: 0.5, y: 0.12), CGPoint(x: 0.58, y: 0.44),
        CGPoint(x: 0.7, y: 0.16), CGPoint(x: 0.71, y: 0.48), CGPoint(x: 0.88, y: 0.27),
        CGPoint(x: 0.76, y: 0.7), CGPoint(x: 0.74, y: 0.86), CGPoint(x: 0.26, y: 0.86),
        CGPoint(x: 0.24, y: 0.7),
      ])
      path.closeSubpath()
    },
    bar(0.19, 0.82, 0.81, 0.93))

  private static let king = joined(
    bar(0.465, 0.07, 0.535, 0.34), bar(0.4, 0.125, 0.6, 0.195),
    Path { path in
      path.move(to: CGPoint(x: 0.5, y: 0.36))
      path.addCurve(
        to: CGPoint(x: 0.76, y: 0.7), control1: CGPoint(x: 0.68, y: 0.18),
        control2: CGPoint(x: 1.06, y: 0.4))
      path.addLine(to: CGPoint(x: 0.74, y: 0.86))
      path.addLine(to: CGPoint(x: 0.26, y: 0.86))
      path.addLine(to: CGPoint(x: 0.24, y: 0.7))
      path.addCurve(
        to: CGPoint(x: 0.5, y: 0.36), control1: CGPoint(x: -0.06, y: 0.4),
        control2: CGPoint(x: 0.32, y: 0.18))
      path.closeSubpath()
    },
    Path { path in
      path.move(to: CGPoint(x: 0.5, y: 0.24))
      path.addQuadCurve(to: CGPoint(x: 0.5, y: 0.46), control: CGPoint(x: 0.64, y: 0.33))
      path.addQuadCurve(to: CGPoint(x: 0.5, y: 0.24), control: CGPoint(x: 0.36, y: 0.33))
    },
    bar(0.19, 0.82, 0.81, 0.93))

  private static let knight = joined(
    Path { path in
      path.move(to: CGPoint(x: 0.27, y: 0.86))
      path.addCurve(
        to: CGPoint(x: 0.47, y: 0.5), control1: CGPoint(x: 0.27, y: 0.68),
        control2: CGPoint(x: 0.46, y: 0.64))
      path.addCurve(
        to: CGPoint(x: 0.27, y: 0.6), control1: CGPoint(x: 0.4, y: 0.53),
        control2: CGPoint(x: 0.34, y: 0.54))
      path.addCurve(
        to: CGPoint(x: 0.14, y: 0.5), control1: CGPoint(x: 0.21, y: 0.64),
        control2: CGPoint(x: 0.13, y: 0.58))
      path.addCurve(
        to: CGPoint(x: 0.31, y: 0.22), control1: CGPoint(x: 0.16, y: 0.4),
        control2: CGPoint(x: 0.25, y: 0.34))
      path.addLine(to: CGPoint(x: 0.33, y: 0.08))
      path.addLine(to: CGPoint(x: 0.44, y: 0.16))
      path.addCurve(
        to: CGPoint(x: 0.77, y: 0.86), control1: CGPoint(x: 0.76, y: 0.16),
        control2: CGPoint(x: 0.88, y: 0.5))
      path.closeSubpath()
    },
    bar(0.2, 0.82, 0.82, 0.93))
}
