import CheckersRules
import GameCore
import PeerKit
import SwiftUI

struct CheckersView: View {
  let match: Match<CheckersRules>
  let opponent: String
  @State private var selection = PathSelection()

  var body: some View {
    if let view = match.view {
      GamePage {
          Text(status(view))
            .font(.headline)
            // Otherwise the board moves under the player's finger when the text changes.
            .lineLimit(2, reservesSpace: true)
            .accessibilityIdentifier("status")
          board(view)
          counts(view)
      }
      .sensoryFeedback(.impact, trigger: view.lastMove)
      .onChange(of: view) { _, view in
        selection = PathSelection()
        // The result screen announces the end.
        guard match.outcome == nil else { return }
        AccessibilityNotification.Announcement(announcement(view)).post()
      }
    } else {
      ProgressView()
    }
  }

  private func board(_ view: CheckersRules.PlayerView) -> some View {
    let paths = canMove(view) ? view.legalMoves.map(\.path) : []
    let shown = preview(view)
    return BoardView(
      layout: BoardLayout(isFlipped: match.me == .guest),
      selected: selection.path.last,
      targets: selection.targets(in: paths),
      lastMove: Set(view.lastMove),
      hints: canMove(view) && mustCapture(view) ? Set(paths.compactMap(\.first)) : [],
      describe: { shown[$0].map(describe) },
      onTap: { square in
        if let path = selection.tap(square, legalPaths: paths) {
          match.play(CheckersRules.Move(path: path))
        } else if selection.path.count > 1 {
          AccessibilityNotification.Announcement("\(square.name). Keep jumping").post()
        }
      },
      piece: { square in
        if let piece = shown[square] { CheckerPiece(piece: piece) }
      })
  }

  private func canMove(_ view: CheckersRules.PlayerView) -> Bool {
    view.turn == match.me && !match.isMovePending
  }

  private func mustCapture(_ view: CheckersRules.PlayerView) -> Bool {
    view.legalMoves.contains { move in
      zip(move.path, move.path.dropFirst()).contains { abs($0.row - $1.row) == 2 }
    }
  }

  /// The board with the jumps chosen so far already made.
  private func preview(_ view: CheckersRules.PlayerView) -> Board<CheckersRules.Piece> {
    var board = view.board
    for (from, to) in zip(selection.path, selection.path.dropFirst()) {
      board[to] = board[from]
      board[from] = nil
      board[Square(row: (from.row + to.row) / 2, column: (from.column + to.column) / 2)] = nil
    }
    return board
  }

  private func counts(_ view: CheckersRules.PlayerView) -> some View {
    let pieces = view.board.pieces
    let mine = pieces.filter { $0.owner == match.me }.count
    return Text("You have \(mine), \(opponent) has \(pieces.count - mine)")
      .foregroundStyle(.palette(.secondaryText))
  }

  private func status(_ view: CheckersRules.PlayerView) -> String {
    if match.outcome != nil { return "Game over" }
    guard canMove(view) else { return "\(opponent)’s turn" }
    if selection.path.count > 1 { return "Keep jumping" }
    return mustCapture(view) ? "Your turn. You must capture" : "Your turn"
  }

  private func announcement(_ view: CheckersRules.PlayerView) -> String {
    guard let from = view.lastMove.first, let to = view.lastMove.last else { return status(view) }
    return "\(from.name) to \(to.name). \(status(view))"
  }

  private func describe(_ piece: CheckersRules.Piece) -> String {
    let owner = piece.owner == match.me ? "your" : "\(opponent)’s"
    return "\(owner) \(piece.isKing ? "king" : "man")"
  }
}

/// The host plays light with a ring, the guest dark without one, so colour is not the only
/// difference.
private struct CheckerPiece: View {
  let piece: CheckersRules.Piece

  var body: some View {
    let isLight = piece.owner == .host
    GeometryReader { proxy in
      let size = proxy.size.width
      ZStack {
        Circle().fill(.palette(isLight ? .whitePiece : .blackPiece))
        Circle().strokeBorder(.palette(isLight ? .blackPiece : .whitePiece), lineWidth: 1.5)
        if isLight {
          Circle().strokeBorder(.palette(.blackPiece), lineWidth: 1).padding(size * 0.12)
        }
        if piece.isKing {
          Image(systemName: "crown.fill")
            .font(.system(size: size * 0.38))
            .foregroundStyle(.palette(isLight ? .blackPiece : .whitePiece))
        }
      }
      .padding(size * 0.07)
      .frame(width: size, height: size)
    }
  }
}
