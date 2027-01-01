import ChessRules
import GameCore
import SwiftUI

/// Goes through a finished game and shows how good each move was.
struct ChessReviewView: View {
  let app: AppModel
  @Bindable var model: ChessReviewModel

  var body: some View {
    NavigationStack {
      GamePage(spacing: 10) {
        bar(for: model.game.side.other)
        board
        bar(for: model.game.side)
        if let review = model.review {
          verdict(review)
          ScoreGraph(review: review, shown: $model.shown)
          QualityTable(review: review, sides: [model.game.side, model.game.side.other], name: name)
        } else {
          loading
        }
      }
      .background(Color(.background).ignoresSafeArea())
      .safeAreaInset(edge: .bottom) { controls }
      .measuresPage()
      .navigationTitle("Game review")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close", action: app.closeReview)
        }
      }
    }
    .accessibilityAddTraits(.isModal)
    .onChange(of: app.hasGameBehindReview) { _, isWaiting in
      if isWaiting { AccessibilityNotification.Announcement("A new game has started").post() }
    }
  }

  private func name(_ side: Side) -> String { model.game.names[side] ?? side.rawValue }

  private func bar(for side: Side) -> some View {
    PlayerBar(name: name(side), side: side, moment: model.moment, isActive: false) {
      if let accuracy = model.review?.accuracy(of: side) {
        Text(accuracy.formatted(.number.precision(.fractionLength(1))) + "%")
          .font(.headline.monospacedDigit())
          .accessibilityLabel(
            "Accuracy \(accuracy.formatted(.number.precision(.fractionLength(1)))) percent")
      }
    }
    .accessibilityIdentifier(side == model.game.side ? "my-accuracy" : "opponent-accuracy")
  }

  // MARK: The board

  private var board: some View {
    let moment = model.moment
    let layout = BoardLayout(isFlipped: model.game.side == .black)
    let move = model.move
    return BoardView(
      layout: layout, selected: nil, targets: [],
      lastMove: Set(moment.lastMove.map { [$0.from, $0.to] } ?? []),
      describe: moment.describe, onTap: { _ in },
      piece: { square in
        if let piece = moment.board[square] { PieceView(piece: piece) }
      }
    )
    .overlay {
      GeometryReader { proxy in
        let size = (proxy.size.width - 2 * Spacing.board) / 8
        if let better = move?.better {
          BetterMoveArrow(
            from: center(of: better.from, layout, size), to: center(of: better.to, layout, size),
            size: size)
        }
        if let move, let square = moment.lastMove?.to {
          let place = center(of: square, layout, size)
          // On the corner of its square, but never beyond the edge of the screen.
          QualityBadge(quality: move.quality, size: size * 0.46)
            .position(
              x: min(place.x + size * 0.4, proxy.size.width - size * 0.24),
              y: max(place.y - size * 0.4, size * 0.24))
        }
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }
  }

  private func center(of square: Square, _ layout: BoardLayout, _ size: CGFloat) -> CGPoint {
    let place = layout.position(of: square)
    return CGPoint(
      x: Spacing.board + (CGFloat(place.column) + 0.5) * size,
      y: (CGFloat(place.row) + 0.5) * size)
  }

  // MARK: Texts

  private var loading: some View {
    VStack(spacing: 8) {
      if model.hasFailed {
        Text("This game couldn’t be reviewed.")
      } else {
        ProgressView(value: model.progress) { Text("Looking at every move…") }
      }
    }
    .padding(.horizontal, Spacing.text)
    .frame(minHeight: 64)
    .accessibilityIdentifier("review-progress")
  }

  private func verdict(_ review: GameReview) -> some View {
    VStack(spacing: 2) {
      HStack(spacing: 8) {
        if let move = model.move {
          QualityBadge(quality: move.quality, size: 22).accessibilityHidden(true)
          Text(
            "\(MoveList.name(of: model.shown, in: review.moves.map(\.name))) \(move.quality.verdict)"
          )
          .font(.headline)
          Spacer(minLength: 8)
          Text(move.score.text)
            .font(.headline.monospacedDigit())
            .accessibilityLabel(move.score.description)
        } else {
          Text("Start of the game").font(.headline)
          Spacer(minLength: 0)
        }
      }
      Text(detail(review))
        .font(.subheadline)
        .foregroundStyle(.palette(.secondaryText))
        .lineLimit(1, reservesSpace: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .minimumScaleFactor(0.6)
    .lineLimit(1)
    .padding(.horizontal, Spacing.text)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("verdict")
  }

  private func detail(_ review: GameReview) -> String {
    if let better = model.move?.betterName { return "Better was \(better)" }
    if model.move == nil || model.move?.quality == .book { return review.opening ?? "" }
    return ""
  }

  // MARK: Controls

  private var controls: some View {
    VStack(spacing: 4) {
      if app.hasGameBehindReview {
        Button("A new game has started. Go to it", action: app.closeReview)
          .buttonStyle(.gameProminent)
          .accessibilityIdentifier("go-to-game")
          .padding(.horizontal, Spacing.text)
      }
      HStack {
        ForEach([StepButton.Step.start, .back, .forward, .end], id: \.self) { step in
          StepButton(step, shown: model.shown, count: model.moments.count - 1) { model.shown = $0 }
            .frame(maxWidth: .infinity)
        }
      }
    }
    .padding(.vertical, 6)
    .frame(maxWidth: .infinity)
    .background(.regularMaterial)
  }
}

/// Shows what should have been played.
private struct BetterMoveArrow: View {
  let from: CGPoint
  let to: CGPoint
  let size: CGFloat

  var body: some View {
    ZStack {
      shape.stroke(.palette(.background), style: StrokeStyle(lineWidth: 3, lineJoin: .round))
      shape.fill(.palette(.exit))
    }
    .opacity(0.85)
  }

  private var shape: Path {
    let (dx, dy) = (to.x - from.x, to.y - from.y)
    let length = max(1, hypot(dx, dy))
    let (width, head) = (size * 0.09, size * 0.24)
    // Drawn to the right, then turned.
    let path = Path { path in
      path.addLines([
        CGPoint(x: size * 0.2, y: -width), CGPoint(x: length - head * 1.6, y: -width),
        CGPoint(x: length - head * 1.6, y: -head), CGPoint(x: length, y: 0),
        CGPoint(x: length - head * 1.6, y: head), CGPoint(x: length - head * 1.6, y: width),
        CGPoint(x: size * 0.2, y: width),
      ])
      path.closeSubpath()
    }
    return path.applying(
      CGAffineTransform(translationX: from.x, y: from.y).rotated(by: atan2(dy, dx)))
  }
}

/// How good a move is, as a sign that does not depend on its colour.
struct QualityBadge: View {
  let quality: GameReview.Quality
  let size: CGFloat

  var body: some View {
    Circle()
      .fill(.palette(quality.palette))
      .strokeBorder(.palette(.background), lineWidth: 1)
      .overlay {
        Group {
          switch quality {
          case .book: Image(systemName: "book.fill")
          case .brilliant: Text("!!")
          case .great: Text("!")
          case .best: Image(systemName: "star.fill")
          case .excellent: Image(systemName: "hand.thumbsup.fill")
          case .good: Image(systemName: "checkmark")
          case .inaccuracy: Text("?!")
          case .mistake: Text("?")
          case .blunder: Text("??")
          }
        }
        .font(.system(size: size * 0.52, weight: .heavy, design: .rounded))
        .foregroundStyle(.palette(.background))
      }
      .frame(width: size, height: size)
  }
}

/// Who was ahead during the game: white fills it from the bottom. Drag to go through the game.
private struct ScoreGraph: View {
  let review: GameReview
  @Binding var shown: Int
  @Environment(\.page) private var page

  var body: some View {
    // The start counts as even.
    let chances = [0.5] + review.moves.map(\.score.whiteChance)
    GeometryReader { proxy in
      let (width, height) = (proxy.size.width, proxy.size.height)
      let step = width / CGFloat(max(1, chances.count - 1))
      let point = { (index: Int) in
        CGPoint(x: CGFloat(index) * step, y: (1 - chances[index]) * height)
      }
      ZStack(alignment: .topLeading) {
        Rectangle().fill(.palette(.blackPiece))
        Path { path in
          path.move(to: CGPoint(x: 0, y: height))
          for index in chances.indices { path.addLine(to: point(index)) }
          path.addLine(to: CGPoint(x: width, y: height))
          path.closeSubpath()
        }
        .fill(.palette(.whitePiece))
        Rectangle().fill(.gray).frame(height: 1).offset(y: height / 2)
        // Seen on white and on black.
        Rectangle().fill(.palette(.highlight)).strokeBorder(.palette(.blackPiece), lineWidth: 1)
          .frame(width: 5)
          .offset(x: min(max(0, CGFloat(shown) * step - 2.5), width - 5))
        ForEach(review.moves.indices, id: \.self) { index in
          if [.mistake, .blunder].contains(review.moves[index].quality) {
            Circle()
              .fill(.palette(.highlight))
              .stroke(.palette(.blackPiece), lineWidth: 1)
              .frame(width: 8, height: 8)
              .position(point(index + 1))
          }
        }
      }
      .contentShape(.rect)
      .gesture(
        DragGesture(minimumDistance: 0).onChanged { drag in
          shown = min(max(0, Int((drag.location.x / step).rounded())), chances.count - 1)
        })
    }
    .frame(height: 60 * page.scale)
    .clipShape(.rect(cornerRadius: 8))
    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.palette(.line)) }
    .padding(.horizontal, Spacing.text)
    .accessibilityElement()
    .accessibilityLabel("Who was ahead")
    .accessibilityValue(
      review.moves.indices.contains(shown - 1)
        ? review.moves[shown - 1].score.description : "Start"
    )
    .accessibilityAdjustableAction { direction in
      switch direction {
      case .increment: shown = min(shown + 1, review.moves.count)
      case .decrement: shown = max(shown - 1, 0)
      @unknown default: break
      }
    }
    .accessibilityIdentifier("score-graph")
  }
}

/// How many moves of each kind both players made.
private struct QualityTable: View {
  let review: GameReview
  let sides: [Side]
  let name: (Side) -> String

  var body: some View {
    Grid(horizontalSpacing: 12, verticalSpacing: 10) {
      GridRow {
        Text("Moves").frame(maxWidth: .infinity, alignment: .leading)
        ForEach(sides, id: \.self) { side in
          Text(name(side)).lineLimit(1).minimumScaleFactor(0.6)
        }
      }
      .font(.subheadline.weight(.semibold))
      .foregroundStyle(.palette(.secondaryText))
      ForEach(GameReview.Quality.allCases, id: \.self) { quality in
        GridRow {
          HStack(spacing: 8) {
            QualityBadge(quality: quality, size: 22).accessibilityHidden(true)
            Text(quality.rawValue.capitalized).lineLimit(1).minimumScaleFactor(0.4)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          ForEach(sides, id: \.self) { side in
            Text("\(review.count(of: quality, by: side))").monospacedDigit()
          }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("count-\(quality.rawValue)")
      }
    }
    .panel()
    .padding(.horizontal, Spacing.text)
  }
}

extension GameReview.Quality {
  /// Follows a move: "Nf3 is good".
  var verdict: String {
    switch self {
    case .book: "is a book move"
    case .brilliant: "is brilliant"
    case .great: "is a great move"
    case .best: "is the best move"
    case .excellent: "is excellent"
    case .good: "is good"
    case .inaccuracy: "is an inaccuracy"
    case .mistake: "is a mistake"
    case .blunder: "is a blunder"
    }
  }

  var palette: Palette {
    switch self {
    case .book: .secondaryText
    case .brilliant: .brilliant
    case .great: .accent
    case .best, .excellent, .good: .exit
    case .inaccuracy: .gate
    case .mistake: .opponent
    case .blunder: .warning
    }
  }
}

extension GameReview.Score {
  /// For VoiceOver.
  var description: String {
    switch self {
    case .pawns(let score):
      let pawns = (Double(abs(score)) / 100).formatted(.number.precision(.fractionLength(1)))
      return score == 0 ? "Even" : "\(score > 0 ? "White" : "Black") is ahead by \(pawns)"
    case .mate(let winner, 0): return "\(winner.rawValue.capitalized) has won"
    case .mate(let winner, let moves):
      return "\(winner.rawValue.capitalized) can give checkmate in \(moves)"
    }
  }
}
