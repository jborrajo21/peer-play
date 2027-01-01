import BattleshipsRules
import GameCore
import PeerKit
import SwiftUI

struct BattleshipsView: View {
  let match: Match<BattleshipsRules>
  let opponent: String
  @Environment(\.page) private var page

  var body: some View {
    if let view = match.view {
      if view.myFleet.isEmpty {
        PlacementView(isPending: match.isMovePending) { match.play(.placeFleet($0)) }
      } else if !view.opponentIsReady {
        ProgressView("Waiting for \(opponent) to place ships…")
      } else {
        firing(view)
      }
    } else {
      ProgressView()
    }
  }

  private func firing(_ view: BattleshipsRules.PlayerView) -> some View {
    let canFire = view.turn == match.me && match.outcome == nil && !match.isMovePending
    return GeometryReader { proxy in
      GamePage(spacing: 12, others: others) {
        Text(status(view))
          .font(.headline)
          .multilineTextAlignment(.center)
          .padding(.horizontal, Spacing.text)
          .accessibilityIdentifier("status")
        GridView(
          ships: view.revealedFleet ?? view.sunkShips, shots: view.myShots, name: "target",
          emptyValue: match.outcome == nil ? "not fired at" : "empty"
        ) { cell in
          if canFire { match.play(.fire(cell)) }
        }
        .opacity(canFire || match.outcome != nil ? 1 : 0.6)
        .padding(.horizontal, Spacing.board)
        .accessibilityLabel("Enemy waters")
        .playArea()
        Text("Your fleet")
          .font(.subheadline)
          .foregroundStyle(.palette(.secondaryText))
        // A small overview, in the space that is left.
        GridView(ships: view.myFleet, shots: view.opponentShots, name: "own")
          .frame(width: overview(in: proxy.size))
          .accessibilityLabel("Your fleet")
      }
    }
    .sensoryFeedback(trigger: view.myShots) { _, shots in feedback(for: shots.last) }
    .sensoryFeedback(trigger: view.opponentShots) { _, shots in
      shots.last?.result == .miss ? .impact(weight: .light) : .impact(weight: .heavy)
    }
    .onChange(of: view) { old, view in
      // The result screen announces the end.
      guard match.outcome == nil else { return }
      var news: [String] = []
      if view.myShots.count > old.myShots.count, let shot = view.myShots.last {
        news.append("You fired at \(shot.cell.name): \(shot.result.rawValue).")
      }
      if view.opponentShots.count > old.opponentShots.count, let shot = view.opponentShots.last {
        news.append("\(opponent) fired at \(shot.cell.name): \(shot.result.rawValue).")
      }
      news.append(status(view))
      AccessibilityNotification.Announcement(news.joined(separator: " ")).post()
    }
  }

  /// The texts and the smallest overview.
  private var others: CGFloat { 210 + 40 * page.scale }

  private func overview(in size: CGSize) -> CGFloat {
    let left = size.height - (page.width(beside: others) ?? size.width) - 100 * page.scale
    return min(max(left, 140), 260 * page.scale)
  }

  private func status(_ view: BattleshipsRules.PlayerView) -> String {
    if match.outcome != nil { return "Game over" }
    if view.turn == match.me {
      return switch view.myShots.last?.result {
      case .hit: "Hit! Fire again"
      case .sunk: "Sunk! Fire again"
      default: "Your turn. Tap a square to fire"
      }
    }
    return switch view.opponentShots.last?.result {
    case .hit: "\(opponent) hit you and fires again"
    case .sunk: "\(opponent) sank a ship and fires again"
    default: "\(opponent)’s turn"
    }
  }

  private func feedback(for shot: BattleshipsRules.Shot?) -> SensoryFeedback? {
    switch shot?.result {
    case .miss: .impact(weight: .light)
    case .hit: .impact(weight: .heavy)
    case .sunk: .success
    case nil: nil
    }
  }
}

/// A 10x10 grid with ships and shots. Cells are buttons when `onTap` is set.
struct GridView: View {
  let ships: [Ship]
  let shots: [BattleshipsRules.Shot]
  let name: String
  var emptyValue = "empty"
  var onTap: ((Cell) -> Void)?

  var body: some View {
    let occupied = Set(ships.flatMap(\.cells))
    let results = Dictionary(shots.map { ($0.cell, $0.result) }, uniquingKeysWith: { $1 })
    Grid(horizontalSpacing: 0, verticalSpacing: 0) {
      ForEach(0..<Cell.boardSize, id: \.self) { y in
        GridRow {
          ForEach(0..<Cell.boardSize, id: \.self) { x in
            let cell = Cell(x: x, y: y)
            square(cell, hasShip: occupied.contains(cell), result: results[cell])
          }
        }
      }
    }
    .overlay { drawings.allowsHitTesting(false).accessibilityHidden(true) }
    .aspectRatio(1, contentMode: .fit)
    .accessibilityElement(children: .contain)
  }

  /// Ships and marks lie on top of the squares, because a ship covers several.
  private var drawings: some View {
    GeometryReader { proxy in
      let size = proxy.size.width / CGFloat(Cell.boardSize)
      ZStack(alignment: .topLeading) {
        ForEach(ships.indices, id: \.self) { index in
          let ship = ships[index]
          ShipView(length: ship.length, isVertical: ship.isVertical, cellSize: size)
            .offset(x: CGFloat(ship.origin.x) * size, y: CGFloat(ship.origin.y) * size)
        }
        ForEach(shots, id: \.cell) { shot in
          ShotMark(result: shot.result, cellSize: size)
            .transition(.scale(scale: 2).combined(with: .opacity))
            .offset(x: CGFloat(shot.cell.x) * size, y: CGFloat(shot.cell.y) * size)
        }
      }
      .animation(.spring(duration: 0.3), value: shots.count)
    }
  }

  @ViewBuilder
  private func square(
    _ cell: Cell, hasShip: Bool, result: BattleshipsRules.ShotResult?
  ) -> some View {
    let content = Rectangle()
      .fill(.palette(.sea))
      .overlay { Rectangle().strokeBorder(.palette(.background), lineWidth: 0.75) }
      .contentShape(.rect)

    Group {
      if let onTap, result == nil {
        Button {
          onTap(cell)
        } label: {
          content
        }
        .buttonStyle(.plain)
      } else {
        content
      }
    }
    .accessibilityElement()
    .accessibilityLabel(cell.name)
    .accessibilityValue(value(hasShip: hasShip, result: result))
    .accessibilityAddTraits(onTap != nil && result == nil ? .isButton : [])
    .accessibilityAction { if result == nil { onTap?(cell) } }
    .accessibilityIdentifier("\(name)-\(cell.x)-\(cell.y)")
  }

  private func value(hasShip: Bool, result: BattleshipsRules.ShotResult?) -> String {
    switch result {
    case .miss: "miss"
    case .hit: "hit"
    case .sunk: "sunk"
    case nil: hasShip ? "ship" : emptyValue
    }
  }
}

/// A ring for a miss, a cross for a hit and a flame for a sunk ship, in the square's middle.
struct ShotMark: View {
  let result: BattleshipsRules.ShotResult
  let cellSize: CGFloat

  var body: some View {
    ZStack {
      switch result {
      case .miss:
        Circle()
          .strokeBorder(.palette(.text), lineWidth: max(1, cellSize * 0.07))
          .frame(width: cellSize * 0.36, height: cellSize * 0.36)
      case .hit: disc("xmark")
      case .sunk: disc("flame.fill")
      }
    }
    .frame(width: cellSize, height: cellSize)
  }

  private func disc(_ symbol: String) -> some View {
    ZStack {
      Circle().fill(.palette(.hit))
      Image(systemName: symbol)
        .resizable()
        .scaledToFit()
        .fontWeight(.heavy)
        .foregroundStyle(.palette(.onHit))
        .frame(width: cellSize * 0.38, height: cellSize * 0.38)
    }
    .frame(width: cellSize * 0.72, height: cellSize * 0.72)
  }
}

extension Cell {
  /// Like "B4": a letter for the column and a number for the row.
  var name: String {
    let column = Unicode.Scalar(UInt8(ascii: "A") + UInt8(clamping: min(max(x, 0), 25)))
    return "\(Character(column))\(y &+ 1)"
  }
}
