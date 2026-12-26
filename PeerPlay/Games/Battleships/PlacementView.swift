import BattleshipsRules
import GameCore
import SwiftUI

/// Drag ships to move them and tap to turn them.
struct PlacementView: View {
  let isPending: Bool
  let onReady: ([Ship]) -> Void
  @State private var ships = Self.shuffled()
  /// Where each ship being dragged started. Resets itself even if a drag is interrupted.
  @GestureState private var dragStarts: [Int: Cell] = [:]

  var body: some View {
    ScrollView {
      VStack(spacing: 16) {
        Text("Drag ships to move them. Tap to turn them.")
          .font(.headline)
        board
        if !Fleet.isValid(ships) {
          Label("Ships can’t overlap", systemImage: "exclamationmark.triangle")
            .foregroundStyle(.red)
        }
        HStack {
          Button("Shuffle") { ships = Self.shuffled() }
            .buttonStyle(.bordered)
          Button("Ready") { onReady(ships) }
            .buttonStyle(.borderedProminent)
            .disabled(!Fleet.isValid(ships) || isPending)
        }
        .controlSize(.large)
      }
      .padding()
    }
    // Otherwise a drag near the edge scrolls instead of moving the ship.
    .scrollBounceBehavior(.basedOnSize)
  }

  private var board: some View {
    GridView(ships: [], shots: [], name: "place")
      .accessibilityHidden(true)
      .overlay {
        GeometryReader { proxy in
          let size = proxy.size.width / CGFloat(Cell.boardSize)
          ForEach(ships.indices, id: \.self) { index in
            shipView(index, cellSize: size)
          }
        }
      }
  }

  private func shipView(_ index: Int, cellSize: CGFloat) -> some View {
    let ship = ships[index]
    let long = cellSize * CGFloat(ship.length)
    return RoundedRectangle(cornerRadius: cellSize / 3)
      .fill(overlaps(index) ? Color.red : .gray)
      .strokeBorder(Color.primary, lineWidth: 1)
      .padding(2)
      .frame(
        width: ship.isVertical ? cellSize : long, height: ship.isVertical ? long : cellSize
      )
      .offset(x: CGFloat(ship.origin.x) * cellSize, y: CGFloat(ship.origin.y) * cellSize)
      .onTapGesture { turn(index) }
      .gesture(
        DragGesture()
          .updating($dragStarts) { _, starts, _ in
            if starts[index] == nil { starts[index] = ship.origin }
          }
          .onChanged { value in
            let start = dragStarts[index] ?? ship.origin
            let x = start.x + Int((value.translation.width / cellSize).rounded())
            let y = start.y + Int((value.translation.height / cellSize).rounded())
            ships[index].origin = kept(Cell(x: x, y: y), for: ships[index])
          }
      )
      .accessibilityElement()
      .accessibilityLabel("Ship of \(ship.length)")
      .accessibilityValue(
        "\(ship.origin.name), \(ship.isVertical ? "down" : "across")"
          + (overlaps(index) ? ", overlapping" : "")
      )
      .accessibilityIdentifier("ship-\(index)")
      .accessibilityAction(named: "Turn") { turn(index) }
      .accessibilityAction(named: "Move left") { move(index, -1, 0) }
      .accessibilityAction(named: "Move right") { move(index, 1, 0) }
      .accessibilityAction(named: "Move up") { move(index, 0, -1) }
      .accessibilityAction(named: "Move down") { move(index, 0, 1) }
  }

  private func turn(_ index: Int) {
    ships[index].isVertical.toggle()
    ships[index].origin = kept(ships[index].origin, for: ships[index])
  }

  private func move(_ index: Int, _ dx: Int, _ dy: Int) {
    let origin = ships[index].origin
    ships[index].origin = kept(Cell(x: origin.x + dx, y: origin.y + dy), for: ships[index])
  }

  /// The nearest origin that keeps the whole ship on the board.
  private func kept(_ origin: Cell, for ship: Ship) -> Cell {
    let last = Cell.boardSize - 1
    let end = Cell.boardSize - ship.length
    return Cell(
      x: min(max(origin.x, 0), ship.isVertical ? last : end),
      y: min(max(origin.y, 0), ship.isVertical ? end : last))
  }

  private func overlaps(_ index: Int) -> Bool {
    let cells = Set(ships[index].cells)
    return ships.indices.contains { $0 != index && !cells.isDisjoint(with: ships[$0].cells) }
  }

  private static func shuffled() -> [Ship] {
    var generator = SplitMix64(seed: .random(in: .min ... .max))
    return Fleet.random(using: &generator)
  }
}
