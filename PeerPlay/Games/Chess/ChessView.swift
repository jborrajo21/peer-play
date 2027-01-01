import ChessRules
import GameCore
import PeerKit
import SwiftUI

struct ChessView: View {
  let match: Match<ChessRules>
  let myName: String
  let opponent: String
  @State private var selection = PathSelection()
  @State private var promoting: [ChessMove] = []
  /// Chosen during the opponent's turn. Only this phone knows about it.
  @State private var premove: ChessMove?
  @State private var isResigning = false
  /// How many moves the player has gone back to see. Nil shows the game as it is now.
  @State private var lookingAt: Int?
  @Environment(\.page) private var page

  var body: some View {
    if let view = match.view {
      if view.timeControl == nil {
        choosingTime
      } else {
        playing(view)
      }
    } else {
      ProgressView()
    }
  }

  // MARK: Before the game

  @ViewBuilder private var choosingTime: some View {
    if match.me == .host {
      List {
        Section("Time for each player") {
          ForEach(ChessRules.TimeControl.allCases, id: \.self) { control in
            Button(control.title) { match.play(.chooseTime(control)) }
          }
        }
      }
      .readableRows()
      .scrollContentBackground(.hidden)
    } else {
      ProgressView("\(opponent) is choosing the time…")
    }
  }

  // MARK: The game

  private func playing(_ view: ChessRules.PlayerView) -> some View {
    let moments = view.moments
    let past = lookingAt.flatMap { moments.indices.contains($0) ? moments[$0] : nil }
    // Both names, the status, the buttons and the arrows.
    return GamePage(spacing: 10, others: 130 + 122 * page.scale) {
      bar(view, for: match.me.other, at: past ?? moments.last)
      if let past { board(past, view) } else { board(view) }
      bar(view, for: match.me, at: past ?? moments.last)
      Text(past == nil ? status(view) : pastStatus(view))
        .font(.headline)
        .multilineTextAlignment(.center)
        // After the game, the result needs the space below.
        .lineLimit(2, reservesSpace: view.ending == nil)
        .minimumScaleFactor(0.5)
        .accessibilityIdentifier("status")
      if view.ending == nil { actions(view) }
      MoveList(moves: view.notation, shown: lookingAt ?? view.notation.count) {
        lookingAt = $0 == view.notation.count ? nil : $0
      }
    }
    .toolbar {
      if view.ending != nil { ToolbarItem(placement: .topBarTrailing) { share(view) } }
    }
    .sensoryFeedback(.impact, trigger: view.notation.count)
    .onChange(of: view.notation) { _, notation in
      promoting = []
      // A new move is never missed.
      lookingAt = nil
      // A piece picked up during the opponent's turn stays picked up, if it is still there.
      if let square = selection.path.first, view.board[square]?.side != view.side(of: match.me) {
        selection = PathSelection()
      }
      playPremove(view)
      guard view.ending == nil, let move = notation.last else { return }
      AccessibilityNotification.Announcement("\(move). \(status(view))").post()
    }
    // The host's move can arrive while a draw offer of this phone still waits for its answer.
    .onChange(of: match.isMovePending) { playPremove(view) }
    .onChange(of: view.ending) {
      // The opponent can end the game while a question is on screen.
      selection = PathSelection()
      promoting = []
      premove = nil
      isResigning = false
    }
    .onChange(of: view.drawOffer) { _, player in
      guard player == match.me.other else { return }
      AccessibilityNotification.Announcement("\(opponent) offers a draw").post()
    }
    .confirmationDialog(
      "Promote to", isPresented: isPromoting, titleVisibility: .visible, presenting: promoting
    ) { moves in
      ForEach(moves, id: \.self) { move in
        Button(move.promotion?.title ?? "") { match.play(.move(move)) }
      }
    }
    .confirmationDialog("Resign this game?", isPresented: $isResigning, titleVisibility: .visible) {
      Button("Resign", role: .destructive) { match.play(.resign) }
    } message: {
      Text("It counts as a loss.")
    }
  }

  private var isPromoting: Binding<Bool> {
    Binding(get: { !promoting.isEmpty }, set: { if !$0 { promoting = [] } })
  }

  private func bar(
    _ view: ChessRules.PlayerView, for player: Player, at moment: Moment?
  ) -> some View {
    let isActive = view.turn == player && view.ending == nil
    return PlayerBar(
      name: player == match.me ? myName : opponent, side: view.side(of: player), moment: moment,
      isActive: isActive
    ) {
      if let time = view.clocks[player] {
        Text(time.formatted(.time(pattern: .minuteSecond)))
          .font(.title3.monospacedDigit())
          .fontWeight(isActive ? .bold : .regular)
          .foregroundStyle(.palette(time < .seconds(30) ? .warning : .text))
      }
    }
    .accessibilityIdentifier(player == match.me ? "my-bar" : "opponent-bar")
  }

  /// An earlier position. Nothing can be played there, so a tap goes back to the game.
  private func board(_ moment: Moment, _ view: ChessRules.PlayerView) -> some View {
    BoardView(
      layout: BoardLayout(isFlipped: view.side(of: match.me) == .black),
      selected: nil, targets: [],
      lastMove: Set(moment.lastMove.map { [$0.from, $0.to] } ?? []),
      describe: moment.describe, onTap: { _ in lookingAt = nil },
      piece: { square in
        if let piece = moment.board[square] { PieceView(piece: piece) }
      })
  }

  private func pastStatus(_ view: ChessRules.PlayerView) -> String {
    let count = lookingAt ?? 0
    let place =
      count == 0 ? "Start of the game" : "After \(MoveList.name(of: count, in: view.notation))"
    // The result has only one line, and the page must not move.
    if view.ending != nil { return place }
    if view.drawOffer == match.me.other { return "\(place)\n\(opponent) offers a draw" }
    return "\(place)\nTap the board to return"
  }

  private func board(_ view: ChessRules.PlayerView) -> some View {
    let isMyTurn = view.turn == match.me
    let moves =
      match.isMovePending ? [] : isMyTurn ? view.legalMoves : view.premoves(for: match.me)
    let paths = moves.map { [$0.from, $0.to] }
    return BoardView(
      layout: BoardLayout(isFlipped: view.side(of: match.me) == .black),
      selected: selection.path.last,
      targets: selection.targets(in: paths),
      lastMove: Set(view.lastMove.map { [$0.from, $0.to] } ?? []),
      planned: Set(premove.map { [$0.from, $0.to] } ?? []),
      describe: { view.board[$0].map { "\($0.side.rawValue) \($0.kind.rawValue)" } },
      onTap: { square in
        // Any tap cancels the planned move, and can also start another one.
        premove = nil
        guard let path = selection.tap(square, legalPaths: paths) else { return }
        let chosen = moves.filter { [$0.from, $0.to] == path }
        guard isMyTurn else {
          premove = chosen.first
          AccessibilityNotification.Announcement(status(view)).post()
          return
        }
        // Only a promotion offers more than one move between the same squares.
        if chosen.count == 1 { match.play(.move(chosen[0])) } else { promoting = chosen }
      },
      piece: { square in
        if let piece = view.board[square] { PieceView(piece: piece) }
      })
  }

  private func playPremove(_ view: ChessRules.PlayerView) {
    guard let planned = premove, view.turn == match.me, !match.isMovePending else { return }
    premove = nil
    // Moving would decline a draw that the player has not seen yet.
    guard view.ending == nil, view.drawOffer != match.me.other else { return }
    if let move = view.move(for: planned, by: match.me) { match.play(.move(move)) }
  }

  /// Always as high, because a board that moves makes players tap the wrong square.
  private func actions(_ view: ChessRules.PlayerView) -> some View {
    HStack {
      if view.drawOffer == match.me.other {
        Button("Accept draw") { match.play(.acceptDraw) }
          .buttonStyle(.gameProminent)
      } else {
        Button(view.drawOffer == match.me ? "Draw offered" : "Offer draw") {
          match.play(.offerDraw)
        }
        .disabled(!view.canOfferDraw)
      }
      Button("Resign", role: .destructive) { isResigning = true }
    }
    .buttonStyle(.game)
    .disabled(match.isMovePending)
  }

  private func share(_ view: ChessRules.PlayerView) -> some View {
    let pgn = Notation.pgn(
      moves: view.notation, outcome: match.outcome, white: view.white,
      whiteName: view.white == match.me ? myName : opponent,
      blackName: view.white == match.me ? opponent : myName,
      date: Date.now.formatted(
        Date.VerbatimFormatStyle(
          format: "\(year: .defaultDigits).\(month: .twoDigits).\(day: .twoDigits)",
          timeZone: .current, calendar: Calendar(identifier: .gregorian))))
    return ShareLink(item: pgn) {
      Label("Share the game", systemImage: "square.and.arrow.up")
    }
  }

  private func status(_ view: ChessRules.PlayerView) -> String {
    switch view.ending {
    case .checkmate: return "Checkmate"
    case .resignation(let winner):
      return winner == match.me ? "\(opponent) resigned" : "You resigned"
    case .timeout(let winner):
      return winner == match.me ? "\(opponent) ran out of time" : "You ran out of time"
    case .stalemate: return "Stalemate"
    case .repetition: return "Draw: the same position three times"
    case .fiftyMoves: return "Draw: 50 moves without a capture or pawn move"
    case .insufficientMaterial: return "Draw: not enough pieces to win"
    case .agreement: return "Draw agreed"
    case nil: break
    }
    if let premove, view.turn != match.me {
      return "\(opponent)’s turn\nYour next move: \(premove.from.name) to \(premove.to.name)"
    }
    let turn = view.turn == match.me ? "Your turn" : "\(opponent)’s turn"
    if view.drawOffer == match.me.other {
      return "\(turn)\n\(opponent) offers a draw. Moving declines it."
    }
    return view.isCheck ? "Check! \(turn)" : turn
  }

}

/// White pieces have a dark outline, and black ones light details.
struct PieceView: View {
  let piece: Piece

  var body: some View {
    let isWhite = piece.side == .white
    GeometryReader { proxy in
      let line = min(proxy.size.width, proxy.size.height) * 0.024
      ZStack {
        ChessPieceShape(kind: piece.kind).fill(.palette(isWhite ? .whitePiece : .blackPiece))
        ChessPieceShape(kind: piece.kind)
          .stroke(.palette(.blackPiece), style: StrokeStyle(lineWidth: line, lineJoin: .round))
        ChessPieceShape.Details(kind: piece.kind)
          .stroke(
            isWhite ? Color(.blackPiece) : Color(white: 0.75),
            style: StrokeStyle(lineWidth: line, lineCap: .round))
      }
    }
  }
}

extension Kind {
  var title: String { rawValue.capitalized }
}

extension ChessRules.TimeControl {
  var title: String {
    switch self {
    case .untimed: "No clock"
    case .fiveMinutes: "5 minutes"
    case .tenMinutes: "10 minutes"
    }
  }
}

extension Moment {
  /// What VoiceOver says is on a square.
  func describe(_ square: Square) -> String? {
    board[square].map { "\($0.side.rawValue) \($0.kind.rawValue)" }
  }
}

extension ChessRules.PlayerView {
  func side(of player: Player) -> Side { player == white ? .white : .black }
}
