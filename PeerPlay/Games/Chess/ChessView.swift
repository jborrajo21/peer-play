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
  @State private var isResigning = false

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
    } else {
      ProgressView("\(opponent) is choosing the time…")
    }
  }

  // MARK: The game

  private func playing(_ view: ChessRules.PlayerView) -> some View {
    ScrollView {
      VStack(spacing: 12) {
        PlayerBar(
          name: opponent, side: view.side(of: match.me.other), time: view.clocks[match.me.other],
          isActive: view.turn != match.me && view.ending == nil)
        board(view)
        PlayerBar(
          name: myName, side: view.side(of: match.me), time: view.clocks[match.me],
          isActive: view.turn == match.me && view.ending == nil)
        Text(status(view))
          .font(.headline)
          .lineLimit(2, reservesSpace: true)
          .accessibilityIdentifier("status")
        if view.ending == nil { actions(view) } else { export(view) }
        if !view.notation.isEmpty {
          Text(moveList(view.notation))
            .font(.callout.monospaced())
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("moves")
        }
      }
      .padding()
    }
    .sensoryFeedback(.impact, trigger: view.notation.count)
    .onChange(of: view.notation) { _, notation in
      selection = PathSelection()
      promoting = []
      guard view.ending == nil, let move = notation.last else { return }
      AccessibilityNotification.Announcement("\(move). \(status(view))").post()
    }
    .onChange(of: view.ending) {
      // The opponent can end the game while a question is on screen.
      selection = PathSelection()
      promoting = []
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

  private func board(_ view: ChessRules.PlayerView) -> some View {
    let moves = view.turn == match.me && !match.isMovePending ? view.legalMoves : []
    let paths = moves.map { [$0.from, $0.to] }
    return BoardView(
      layout: BoardLayout(isFlipped: view.side(of: match.me) == .black),
      selected: selection.path.last,
      targets: selection.targets(in: paths),
      lastMove: Set(view.lastMove.map { [$0.from, $0.to] } ?? []),
      describe: { view.board[$0].map { "\($0.side.rawValue) \($0.kind.rawValue)" } },
      onTap: { square in
        guard let path = selection.tap(square, legalPaths: paths) else { return }
        let chosen = moves.filter { [$0.from, $0.to] == path }
        // Only a promotion offers more than one move between the same squares.
        if chosen.count == 1 { match.play(.move(chosen[0])) } else { promoting = chosen }
      },
      piece: { square in
        if let piece = view.board[square] { PieceView(piece: piece) }
      })
  }

  @ViewBuilder private func actions(_ view: ChessRules.PlayerView) -> some View {
    if view.drawOffer == match.me.other {
      HStack {
        Text("\(opponent) offers a draw.")
        Button("Accept draw") { match.play(.acceptDraw) }
          .buttonStyle(.borderedProminent)
      }
      Text("Make a move to decline.")
        .font(.footnote)
    }
    HStack {
      Button(view.drawOffer == match.me ? "Draw offered" : "Offer draw") { match.play(.offerDraw) }
        .disabled(!view.canOfferDraw)
      Button("Resign", role: .destructive) { isResigning = true }
    }
    .buttonStyle(.bordered)
    .disabled(match.isMovePending)
  }

  private func export(_ view: ChessRules.PlayerView) -> some View {
    let pgn = Notation.pgn(
      moves: view.notation, outcome: match.outcome, white: view.white,
      whiteName: view.white == match.me ? myName : opponent,
      blackName: view.white == match.me ? opponent : myName,
      date: Date.now.formatted(
        Date.VerbatimFormatStyle(
          format: "\(year: .defaultDigits).\(month: .twoDigits).\(day: .twoDigits)",
          timeZone: .current, calendar: Calendar(identifier: .gregorian))))
    return ShareLink("Share the game (PGN)", item: pgn)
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
    let turn = view.turn == match.me ? "Your turn" : "\(opponent)’s turn"
    return view.isCheck ? "Check! \(turn)" : turn
  }

  private func moveList(_ moves: [String]) -> String {
    moves.enumerated()
      .map { $0.isMultiple(of: 2) ? "\($0 / 2 + 1). \($1)" : $1 }
      .joined(separator: " ")
  }
}

private struct PlayerBar: View {
  let name: String
  let side: Side
  let time: Duration?
  let isActive: Bool

  var body: some View {
    HStack {
      Image(systemName: side == .white ? "circle" : "circle.fill")
        .accessibilityLabel(side.rawValue)
      Text(name)
        .fontWeight(isActive ? .bold : .regular)
      Spacer()
      if let time {
        Text(time.formatted(.time(pattern: .minuteSecond)))
          .font(.title3.monospacedDigit())
          .fontWeight(isActive ? .bold : .regular)
          .foregroundStyle(time < .seconds(30) ? Color.red : .primary)
      }
    }
    .accessibilityElement(children: .combine)
  }
}

/// White pieces are white with a dark outline; black pieces are solid.
private struct PieceView: View {
  let piece: Piece

  var body: some View {
    GeometryReader { proxy in
      let size = proxy.size.width
      let symbol = Text(verbatim: piece.kind.symbol).font(.system(size: size * 0.95))
      ZStack {
        if piece.side == .white {
          ForEach(0..<8, id: \.self) { step in
            let angle = Double(step) * .pi / 4
            symbol.foregroundStyle(.black)
              .offset(x: cos(angle) * size * 0.025, y: sin(angle) * size * 0.025)
          }
        }
        symbol.foregroundStyle(piece.side == .white ? Color.white : .black)
      }
      .frame(width: size, height: size)
    }
  }
}

extension Kind {
  /// The solid chess symbol. The last character stops iOS from showing the pawn as an emoji.
  fileprivate var symbol: String {
    let symbol =
      switch self {
      case .pawn: "♟"
      case .knight: "♞"
      case .bishop: "♝"
      case .rook: "♜"
      case .queen: "♛"
      case .king: "♚"
      }
    return symbol + "\u{FE0E}"
  }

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

extension ChessRules.PlayerView {
  func side(of player: Player) -> Side { player == white ? .white : .black }
}
