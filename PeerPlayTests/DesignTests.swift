import ChessRules
import SwiftUI
import Testing

@testable import BattleshipsRules
@testable import PeerPlay

@MainActor @Suite struct DesignTests {
  // MARK: Colours

  private func luminance(_ value: UInt32) -> Double {
    let parts = [16, 8, 0].map { shift -> Double in
      let part = Double(value >> UInt32(shift) & 0xFF) / 255
      return part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
  }

  private func contrast(_ a: UInt32, _ b: UInt32) -> Double {
    let (a, b) = (luminance(a), luminance(b))
    return (max(a, b) + 0.05) / (min(a, b) + 0.05)
  }

  @Test("S12-06, S33-05: colours have light and dark values with enough contrast in both")
  func contrast() {
    #expect(abs(contrast(0x000000, 0xFFFFFF) - 21) < 0.01)
    #expect(abs(contrast(0x777777, 0xFFFFFF) - 4.48) < 0.01)

    let text: [(Palette, Palette)] = [
      (.text, .background), (.text, .surface), (.secondaryText, .background),
      (.secondaryText, .surface), (.secondaryText, .table), (.accent, .background),
      (.accent, .surface), (.onAccent, .accent), (.warning, .background), (.warning, .surface),
      (.onTableTop, .tableTop),
    ]
    // The outline of a white piece is black, so that it shows on light squares.
    let pieces: [(Palette, Palette)] =
      [
        (.blackPiece, .boardDark), (.blackPiece, .boardLight), (.whitePiece, .boardDark),
        (.blackPiece, .highlight), (.opponent, .table),
        (.blackPiece, .whitePiece), (.shipHull, .sea), (.hit, .sea), (.onHit, .hit), (.text, .sea),
        (.puck, .table), (.accent, .table), (.hit, .table), (.wall, .table), (.gate, .table),
        (.gate, .background),
        (.exit, .table), (.cover, .background), (.cover, .surface), (.onCover, .cover),
        (.ball, .tableTop), (.whitePiece, .tableTop), (.batHandle, .table),
        (.highlight, .blackPiece), (.blackPiece, .ball),
      ] + GameReview.Quality.allCases.map { ($0.palette, .background) }
      + Palette.players.map { ($0, .background) }
    for (pairs, minimum) in [(text, 4.5), (pieces, 3)] {
      for (a, b) in pairs {
        let light = contrast(a.values.light, b.values.light)
        let dark = contrast(a.values.dark, b.values.dark)
        #expect(light >= minimum, "\(a) on \(b) in light mode: \(light)")
        #expect(dark >= minimum, "\(a) on \(b) in dark mode: \(dark)")
      }
    }

    // The squares of a planned move, on which black pieces have no outline.
    func blend(
      _ top: UInt32, _ bottom: UInt32, _ opacity: Double = Palette.plannedOpacity
    ) -> UInt32 {
      [UInt32(16), 8, 0].reduce(0) { colour, shift in
        let (a, b) = (Double(top >> shift & 0xFF), Double(bottom >> shift & 0xFF))
        return colour | UInt32((b + (a - b) * opacity).rounded()) << shift
      }
    }
    for board in [Palette.boardDark, .boardLight] {
      let (top, bottom, piece) = (
        Palette.warning.values, board.values, Palette.blackPiece.values
      )
      #expect(contrast(piece.light, blend(top.light, bottom.light)) >= 3)
      #expect(contrast(piece.dark, blend(top.dark, bottom.dark)) >= 3)
    }

    // The last line in Dots and Boxes, next to boxes that somebody has.
    for owner in Palette.players {
      let (line, top, bottom) = (
        Palette.gate.values, owner.values, Palette.background.values
      )
      #expect(contrast(line.light, blend(top.light, bottom.light, Palette.takenOpacity)) >= 3)
      #expect(contrast(line.dark, blend(top.dark, bottom.dark, Palette.takenOpacity)) >= 3)
    }

    // What appears on screen is what was checked here.
    for palette in Palette.allCases {
      for (style, value) in [
        (UIUserInterfaceStyle.light, palette.values.light), (.dark, palette.values.dark),
      ] {
        let colour = palette.uiColor.resolvedColor(
          with: UITraitCollection(userInterfaceStyle: style))
        var (red, green, blue) = (CGFloat(0), CGFloat(0), CGFloat(0))
        colour.getRed(&red, green: &green, blue: &blue, alpha: nil)
        let shown = [red, green, blue].reduce(UInt32(0)) { $0 << 8 | UInt32(($1 * 255).rounded()) }
        #expect(shown == value)
      }
    }
  }

  // MARK: Pictures

  /// The pixels of a view, one per point times `scale`.
  private struct Picture {
    let width: Int
    let height: Int
    let scale: CGFloat
    private let bytes: [UInt8]

    @MainActor init(_ view: some View, scale: CGFloat = 4) throws {
      let renderer = ImageRenderer(content: view.environment(\.colorScheme, .light))
      renderer.scale = scale
      let image = try #require(renderer.cgImage)
      (width, height, self.scale) = (image.width, image.height, scale)
      var bytes = [UInt8](repeating: 0, count: width * height * 4)
      let context = try #require(
        CGContext(
          data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
          space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      self.bytes = bytes
    }

    func isClose(_ x: Int, _ y: Int, to value: UInt32) -> Bool {
      let start = (y * width + x) * 4
      return (0..<3).allSatisfy { part in
        let wanted = Int(value >> UInt32(16 - 8 * part) & 0xFF)
        return abs(Int(bytes[start + part]) - wanted) < 6
      } && bytes[start + 3] > 200
    }

    /// The box around all pixels of a colour, in points.
    func box(of value: UInt32) -> CGRect {
      var box = CGRect.null
      for y in 0..<height {
        for x in 0..<width where isClose(x, y, to: value) {
          box = box.union(CGRect(x: x, y: y, width: 1, height: 1))
        }
      }
      return box.applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
    }
  }

  @Test("S12-03: chess pieces fill 80% of their square, and pawns 65%")
  func pieceSizes() throws {
    for kind in Kind.allCases {
      for side in [Side.white, .black] {
        let view = PieceView(piece: Piece(side: side, kind: kind)).frame(width: 48, height: 48)
        let box = try Picture(view).box(
          of: side == .white ? Palette.whitePiece.values.light : Palette.blackPiece.values.light)
        #expect(box.height >= 48 * (kind == .pawn ? 0.65 : 0.8), "\(side) \(kind): \(box)")
        #expect(box.minX >= 0 && box.maxX <= 48 && box.maxY <= 48)
        #expect(abs(box.midX - 24) < 3, "\(kind) is off centre: \(box)")
      }
    }
  }

  @Test("S12-07: ships are one hull across their squares, and marks are centred")
  func shipsAndMarks() throws {
    let cell = 36.0
    let sea = Palette.sea.values.light
    for length in 2...5 {
      for isVertical in [false, true] {
        let ship = Ship(origin: Cell(x: 2, y: 3), length: length, isVertical: isVertical)
        let grid = GridView(ships: [ship], shots: [], name: "test")
          .frame(width: cell * 10, height: cell * 10)
        let picture = try Picture(grid, scale: 2)
        // From the middle of the first square to the middle of the last, without a gap.
        for step in 0...Int(Double(length - 1) * cell * 2) {
          let along = Int(cell) + step
          let x = Int(2 * cell * 2) + (isVertical ? Int(cell) : along)
          let y = Int(3 * cell * 2) + (isVertical ? along : Int(cell))
          #expect(!picture.isClose(x, y, to: sea), "gap at \(step) in a ship of \(length)")
        }
        // The squares beside it stay empty.
        for other in [Cell(x: 1, y: 3), Cell(x: 2, y: 2)] {
          #expect(
            picture.isClose(
              Int((Double(other.x) + 0.5) * cell * 2), Int((Double(other.y) + 0.5) * cell * 2),
              to: sea))
        }
      }
    }

    for (result, colour) in [
      (BattleshipsRules.ShotResult.miss, Palette.text), (.hit, .hit), (.sunk, .hit), (.hit, .onHit),
      (.sunk, .onHit),
    ] {
      let grid = GridView(
        ships: [], shots: [BattleshipsRules.Shot(cell: Cell(x: 4, y: 6), result: result)],
        name: "test"
      ).frame(width: cell * 10, height: cell * 10)
      let box = try Picture(grid).box(of: colour.values.light)
      #expect(abs(box.midX - 4.5 * cell) <= 1, "\(result) \(colour): \(box)")
      #expect(abs(box.midY - 6.5 * cell) <= 1, "\(result) \(colour): \(box)")
    }
  }
}
