import SwiftUI

/// Arrows to look back, and the moves so far, hidden until the player asks for them.
struct MoveList: View {
  let moves: [String]
  /// How many of the moves are on the board.
  let shown: Int
  let show: (Int) -> Void
  @State private var isOpen = false
  @ScaledMetric private var height = 88.0

  /// Such as "3… Nf6" for the sixth move.
  static func name(of count: Int, in moves: [String]) -> String {
    guard moves.indices.contains(count - 1) else { return "" }
    return "\((count + 1) / 2)\(count.isMultiple(of: 2) ? "…" : ".") \(moves[count - 1])"
  }

  var body: some View {
    VStack(spacing: 8) {
      HStack {
        StepButton(.back, shown: shown, count: moves.count, show: show)
        Spacer()
        toggle
        Spacer()
        StepButton(.forward, shown: shown, count: moves.count, show: show)
      }
      .opacity(moves.isEmpty ? 0 : 1)
      if isOpen {
        // Always as high, so that a new line of moves does not move the board.
        ScrollView {
          Text(text)
            .font(.callout.monospaced())
            .frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
            .accessibilityIdentifier("moves")
        }
        .defaultScrollAnchor(.bottom)
        .frame(height: height)
        .panel()
      }
    }
    .padding(.horizontal, Spacing.text)
  }

  private var toggle: some View {
    Button {
      withAnimation(.snappy) { isOpen.toggle() }
    } label: {
      HStack(spacing: 6) {
        Text("Moves")
        Image(systemName: "chevron.down")
          .rotationEffect(.degrees(isOpen ? 180 : 0))
      }
      .font(.subheadline.weight(.semibold))
      .foregroundStyle(.palette(.secondaryText))
      .frame(minWidth: 88, minHeight: 44)
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .disabled(moves.isEmpty)
    .accessibilityLabel("Moves")
    .accessibilityValue(isOpen ? "shown" : "hidden")
    .accessibilityIdentifier("toggle-moves")
  }

  /// The move on the board stands out.
  private var text: AttributedString {
    var text = AttributedString()
    for (index, move) in moves.enumerated() {
      if index > 0 { text += AttributedString(" ") }
      if index.isMultiple(of: 2) { text += AttributedString("\(index / 2 + 1). ") }
      var word = AttributedString(move)
      if index == shown - 1 {
        word.font = .callout.monospaced().bold()
        word.foregroundColor = Color(.accent)
      }
      text += word
    }
    return text
  }
}

/// One move back or forward, or all the way. Holding it down keeps going.
struct StepButton: View {
  enum Step: String {
    case start, back, forward, end

    fileprivate var title: String {
      switch self {
      case .start: "Start of the game"
      case .back: "Previous move"
      case .forward: "Next move"
      case .end: "Last move"
      }
    }

    fileprivate var symbol: String {
      switch self {
      case .start: "backward.end.fill"
      case .back: "chevron.left"
      case .forward: "chevron.right"
      case .end: "forward.end.fill"
      }
    }
  }

  let step: Step
  let shown: Int
  let count: Int
  let show: (Int) -> Void

  init(_ step: Step, shown: Int, count: Int, show: @escaping (Int) -> Void) {
    (self.step, self.shown, self.count, self.show) = (step, shown, count, show)
  }

  private var target: Int {
    switch step {
    case .start: 0
    case .back: max(0, shown - 1)
    case .forward: min(count, shown + 1)
    case .end: count
    }
  }

  var body: some View {
    let isEnabled = target != shown
    Button {
      show(target)
    } label: {
      Image(systemName: step.symbol)
        .font(.title3.weight(.semibold))
        .foregroundStyle(.palette(isEnabled ? .accent : .line))
        .frame(width: 64, height: 44)
        .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .buttonRepeatBehavior(.enabled)
    .disabled(!isEnabled)
    .accessibilityLabel(step.title)
    .accessibilityIdentifier("step-\(step.rawValue)")
  }
}
