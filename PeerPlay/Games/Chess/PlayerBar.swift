import ChessRules
import SwiftUI

/// A player's name, what they have taken, and their clock or accuracy.
struct PlayerBar<Trailing: View>: View {
  let name: String
  let side: Side
  let moment: Moment?
  let isActive: Bool
  @ViewBuilder let trailing: Trailing
  @Environment(\.page) private var page

  var body: some View {
    HStack(spacing: 8) {
      // The pieces' own colour, which does not change in dark mode.
      Circle()
        .fill(.palette(side == .white ? .whitePiece : .blackPiece))
        .strokeBorder(.palette(.secondaryText), lineWidth: 1.5)
        .frame(width: 16 * page.scale, height: 16 * page.scale)
        .accessibilityElement()
        .accessibilityLabel(side.rawValue)
      Text(name)
        .fontWeight(isActive ? .bold : .regular)
        .lineLimit(1)
        .layoutPriority(1)
      if let moment {
        TakenPieces(kinds: moment.taken(by: side), lead: moment.lead(of: side))
      }
      Spacer(minLength: 0)
      trailing
        .layoutPriority(2)
    }
    // As high with a clock as without, and with taken pieces as without.
    .frame(minHeight: 26 * page.scale)
    .padding(.horizontal, Spacing.text)
    .accessibilityElement(children: .combine)
  }
}

/// The pieces a player has taken, and by how much they are ahead.
private struct TakenPieces: View {
  let kinds: [Kind]
  let lead: Int
  @Environment(\.page) private var page

  var body: some View {
    // With little space, being ahead says more than the pieces.
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 6) {
        if !kinds.isEmpty { pieces }
        leadText
      }
      leadText
    }
    .accessibilityElement()
    .accessibilityLabel(description)
  }

  @ViewBuilder private var leadText: some View {
    if lead > 0 {
      Text("+\(lead)")
        .font(.footnote.weight(.semibold).monospacedDigit())
        .foregroundStyle(.palette(.secondaryText))
        .fixedSize()
    }
  }

  /// Pieces of one kind overlap, as in a hand of cards.
  private var pieces: some View {
    HStack(spacing: 1) {
      ForEach(groups, id: \.kind) { group in
        HStack(spacing: -11 * page.scale) {
          ForEach(0..<group.count, id: \.self) { _ in
            ChessPieceShape(kind: group.kind)
              .fill(.palette(.secondaryText))
              .stroke(.palette(.background), lineWidth: 1)
              .frame(width: 20 * page.scale, height: 20 * page.scale)
          }
        }
      }
    }
    .fixedSize()
  }

  private var groups: [(kind: Kind, count: Int)] {
    Kind.allCases.reversed().compactMap { kind in
      let count = kinds.count { $0 == kind }
      return count == 0 ? nil : (kind, count)
    }
  }

  private var description: String {
    guard !kinds.isEmpty || lead > 0 else { return "" }
    let list = groups.map { "\($0.count) \($0.kind.rawValue)\($0.count == 1 ? "" : "s")" }
    let taken = list.isEmpty ? "" : "has taken \(list.formatted(.list(type: .and)))"
    let ahead = lead > 0 ? "ahead by \(lead)" : ""
    return [taken, ahead].filter { !$0.isEmpty }.joined(separator: ", ")
  }
}
