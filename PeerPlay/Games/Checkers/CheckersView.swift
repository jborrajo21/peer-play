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
      ScrollView {
        VStack(spacing: 16) {
          Text(status(view))
            .font(.headline)
            .accessibilityIdentifier("status")
          board(view)
          counts(view)
        }
        .padding()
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
    let canMove = view.turn == match.me && !match.isMovePending
    let paths = canMove ? view.legalMoves.map(\.path) : []
    return BoardView(
      layout: BoardLayout(isFlipped: match.me == .guest),
      selected: selection.path.last,
      targets: selection.targets(in: paths),
      lastMove: Set(view.lastMove),
      describe: { view[$0].map(describe) },
      onTap: { square in
        if let path = selection.tap(square, legalPaths: paths) {
          match.play(CheckersRules.Move(path: path))
        }
      },
      piece: { square in
        if let piece = view[square] { CheckerPiece(piece: piece) }
      })
  }

  private func counts(_ view: CheckersRules.PlayerView) -> some View {
    let pieces = view.board.compactMap { $0 }
    let mine = pieces.filter { $0.owner == match.me }.count
    return Text("You have \(mine), \(opponent) has \(pieces.count - mine)")
      .foregroundStyle(.secondary)
  }

  private func status(_ view: CheckersRules.PlayerView) -> String {
    if match.outcome != nil { return "Game over" }
    guard view.turn == match.me else { return "\(opponent)’s turn" }
    if selection.path.count > 1 { return "Keep jumping" }
    let mustCapture = view.legalMoves.contains { move in
      zip(move.path, move.path.dropFirst()).contains { abs($0.row - $1.row) == 2 }
    }
    return mustCapture ? "Your turn. You must capture" : "Your turn"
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
        Circle().fill(isLight ? Color.white : .black)
        Circle().strokeBorder(isLight ? Color.black : .white, lineWidth: 1)
        if isLight { Circle().strokeBorder(Color.gray, lineWidth: 1).padding(size * 0.12) }
        if piece.isKing {
          Image(systemName: "crown.fill")
            .font(.system(size: size * 0.38))
            .foregroundStyle(isLight ? .black : .white)
        }
      }
      .padding(size * 0.1)
      .frame(width: size, height: size)
    }
  }
}
