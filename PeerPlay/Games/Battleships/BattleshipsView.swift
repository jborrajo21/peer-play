import BattleshipsRules
import GameCore
import PeerKit
import SwiftUI

struct BattleshipsView: View {
  let match: Match<BattleshipsRules>
  let opponent: String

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
    return ScrollView {
      VStack(spacing: 16) {
        Text(status(view))
          .font(.headline)
          .accessibilityIdentifier("status")
        GridView(
          ships: view.revealedFleet ?? view.sunkShips, shots: view.myShots, name: "target",
          emptyValue: match.outcome == nil ? "not fired at" : "empty"
        ) { cell in
          if canFire { match.play(.fire(cell)) }
        }
        .opacity(canFire || match.outcome != nil ? 1 : 0.6)
        .accessibilityLabel("Enemy waters")
        Text("Your fleet")
          .font(.subheadline)
        GridView(ships: view.myFleet, shots: view.opponentShots, name: "own")
          .frame(maxWidth: 220)
          .accessibilityLabel("Your fleet")
      }
      .padding()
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
    Grid(horizontalSpacing: 1, verticalSpacing: 1) {
      ForEach(0..<Cell.boardSize, id: \.self) { y in
        GridRow {
          ForEach(0..<Cell.boardSize, id: \.self) { x in
            let cell = Cell(x: x, y: y)
            square(cell, hasShip: occupied.contains(cell), result: results[cell])
          }
        }
      }
    }
    .aspectRatio(1, contentMode: .fit)
    .accessibilityElement(children: .contain)
  }

  @ViewBuilder
  private func square(
    _ cell: Cell, hasShip: Bool, result: BattleshipsRules.ShotResult?
  ) -> some View {
    let content = ZStack {
      Rectangle().fill(hasShip ? Color.gray : Color.blue.opacity(0.25))
      if let result { mark(result).transition(.scale(scale: 2).combined(with: .opacity)) }
    }
    .animation(.spring(duration: 0.3), value: result)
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

  /// Different shapes as well as colours, for colour-blind players.
  private func mark(_ result: BattleshipsRules.ShotResult) -> some View {
    GeometryReader { proxy in
      let size = proxy.size.width
      Image(systemName: symbol(for: result))
        .font(.system(size: size * (result == .miss ? 0.4 : 0.7), weight: .bold))
        .foregroundStyle(result == .miss ? Color.primary : .red)
        .frame(width: size, height: size)
        .background(result == .miss ? .clear : Color(.systemBackground).opacity(0.7))
    }
  }

  private func symbol(for result: BattleshipsRules.ShotResult) -> String {
    switch result {
    case .miss: "circle"
    case .hit: "xmark"
    case .sunk: "flame.fill"
    }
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

extension Cell {
  /// Like "B4": a letter for the column and a number for the row.
  var name: String {
    let column = Unicode.Scalar(UInt8(ascii: "A") + UInt8(clamping: min(max(x, 0), 25)))
    return "\(Character(column))\(y &+ 1)"
  }
}
