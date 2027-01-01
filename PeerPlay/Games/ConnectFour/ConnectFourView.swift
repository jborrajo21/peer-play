import ConnectFourRules
import GameCore
import PeerKit
import SwiftUI

struct ConnectFourView: View {
  let match: Match<ConnectFourRules>
  let opponent: String
  @Environment(\.page) private var page

  var body: some View {
    if let view = match.view {
      GamePage {
        HStack(spacing: 8) {
          name("You", match.me)
          Spacer(minLength: 0)
          name(opponent, match.me.other)
        }
        .padding(.horizontal, Spacing.text)
        ConnectFourGrid(view: view, describe: describe) { column in
          guard isMyTurn(view), view.grid.openColumns.contains(column) else { return }
          match.play(.init(column: column))
        }
        .padding(.horizontal, Spacing.board)
        .playArea()
        Text(status(view))
          .font(.headline)
          .multilineTextAlignment(.center)
          // Otherwise the grid moves under the player's finger when the text changes.
          .lineLimit(2, reservesSpace: true)
          .accessibilityIdentifier("status")
      }
      .sensoryFeedback(.impact, trigger: view.last)
      .onChange(of: view.last) { _, last in
        // The result screen announces the end.
        guard match.outcome == nil, let last, view.turn == match.me else { return }
        AccessibilityNotification.Announcement(
          "\(opponent) played column \(last.column + 1). \(status(view))"
        ).post()
      }
    } else {
      ProgressView()
    }
  }

  private func name(_ name: String, _ player: Player) -> some View {
    HStack(spacing: 8) {
      ConnectFourDisc(player: player).frame(width: 24 * page.scale, height: 24 * page.scale)
      Text(name).lineLimit(1)
    }
    .accessibilityElement(children: .combine)
  }

  private func isMyTurn(_ view: ConnectFourRules.PlayerView) -> Bool {
    view.turn == match.me && match.outcome == nil && !match.isMovePending
  }

  private func status(_ view: ConnectFourRules.PlayerView) -> String {
    if match.outcome != nil { return "Game over" }
    return isMyTurn(view) ? "Your turn" : "\(opponent)’s turn"
  }

  private func describe(_ player: Player) -> String { player == match.me ? "yours" : opponent }
}

/// The blue grid, which the discs fall behind.
private struct ConnectFourGrid: View {
  let view: ConnectFourRules.PlayerView
  let describe: (Player) -> String
  let onTap: (Int) -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private static let columns = CGFloat(ConnectFourRules.columnCount)
  private static let rows = CGFloat(ConnectFourRules.rowCount)

  var body: some View {
    GeometryReader { proxy in
      let cell = proxy.size.width / Self.columns
      ZStack(alignment: .topLeading) {
        ForEach(places, id: \.self) { place in
          disc(at: place, cell)
        }
        GridShape()
          .fill(.palette(.cover), style: FillStyle(eoFill: true))
          .allowsHitTesting(false)
        ForEach(view.winningLine, id: \.self) { place in
          Circle()
            .strokeBorder(.palette(.onCover), lineWidth: 4)
            .padding(cell * GridShape.margin)
            .frame(width: cell, height: cell)
            .offset(offset(of: place, cell))
        }
        HStack(spacing: 0) {
          ForEach(0..<ConnectFourRules.columnCount, id: \.self) { column in
            Button {
              onTap(column)
            } label: {
              Color.clear.contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onTap(column) }
            .accessibilityLabel("Column \(column + 1)")
            .accessibilityValue(contents(of: column))
            .accessibilityIdentifier("column-\(column)")
          }
        }
      }
      .clipShape(.rect(cornerRadius: 16))
      .animation(reduceMotion ? nil : .easeIn(duration: 0.35), value: view.grid)
    }
    .aspectRatio(Self.columns / Self.rows, contentMode: .fit)
  }

  private var places: [ConnectFourRules.Place] {
    view.grid.columns.enumerated().flatMap { column, discs in
      discs.indices.map { .init(column: column, row: $0) }
    }
  }

  private func offset(of place: ConnectFourRules.Place, _ cell: CGFloat) -> CGSize {
    CGSize(width: CGFloat(place.column) * cell, height: (Self.rows - 1 - CGFloat(place.row)) * cell)
  }

  @ViewBuilder private func disc(at place: ConnectFourRules.Place, _ cell: CGFloat) -> some View {
    if let player = view.grid[place] {
      let position = offset(of: place, cell)
      ConnectFourDisc(player: player, isLast: view.last == place)
        .padding(cell * (GridShape.margin - 0.03))
        .frame(width: cell, height: cell)
        .offset(position)
        // It falls in from above the grid.
        .transition(
          .asymmetric(insertion: .offset(y: -position.height - cell), removal: .identity))
    }
  }

  private func contents(of column: Int) -> String {
    let discs = view.grid.columns[column]
    guard !discs.isEmpty else { return "empty" }
    let names = discs.map(describe).joined(separator: ", ")
    return "\(names)\(discs.count == ConnectFourRules.rowCount ? ". Full" : "")"
  }
}

/// A rectangle with a round hole for every place.
private struct GridShape: Shape {
  /// Around each hole, as a part of its cell.
  static let margin = 0.1

  func path(in rect: CGRect) -> Path {
    var path = Path(rect)
    let cell = rect.width / CGFloat(ConnectFourRules.columnCount)
    for column in 0..<ConnectFourRules.columnCount {
      for row in 0..<ConnectFourRules.rowCount {
        let square = CGRect(
          x: rect.minX + CGFloat(column) * cell, y: rect.minY + CGFloat(row) * cell, width: cell,
          height: cell)
        path.addEllipse(in: square.insetBy(dx: cell * Self.margin, dy: cell * Self.margin))
      }
    }
    return path
  }
}

/// The host's discs are red with a ring, and the guest's yellow without one, so colour is not
/// the only difference.
private struct ConnectFourDisc: View {
  let player: Player
  var isLast = false

  var body: some View {
    GeometryReader { proxy in
      let size = proxy.size.width
      let isHost = player == .host
      ZStack {
        Circle().fill(.palette(isHost ? .hit : .ball))
        if isHost {
          Circle().strokeBorder(.palette(.onHit), lineWidth: size * 0.05).padding(size * 0.2)
        }
        if isLast {
          Circle().fill(.palette(isHost ? .onHit : .blackPiece)).padding(size * 0.42)
        }
      }
    }
    .aspectRatio(1, contentMode: .fit)
  }
}
