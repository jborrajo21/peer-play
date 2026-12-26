import SwiftUI

/// Rows of equally wide views. A row that is not full is centred.
struct CentredGrid: Layout {
  let columns: Int
  var spacing: CGFloat = 6

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.replacingUnspecifiedDimensions().width
    let rows = CGFloat((subviews.count + columns - 1) / columns)
    guard rows > 0 else { return CGSize(width: width, height: 0) }
    return CGSize(
      width: width, height: rows * itemSize(width, subviews).height + (rows - 1) * spacing)
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    let size = itemSize(bounds.width, subviews)
    for index in subviews.indices {
      let row = index / columns
      let inRow = CGFloat(min(columns, subviews.count - row * columns))
      let start = bounds.midX - (inRow * size.width + (inRow - 1) * spacing) / 2
      subviews[index].place(
        at: CGPoint(
          x: start + CGFloat(index % columns) * (size.width + spacing),
          y: bounds.minY + CGFloat(row) * (size.height + spacing)),
        proposal: ProposedViewSize(size))
    }
  }

  private func itemSize(_ width: CGFloat, _ subviews: Subviews) -> CGSize {
    let width = max(0, (width - CGFloat(columns - 1) * spacing) / CGFloat(columns))
    let height = subviews.first?.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
    return CGSize(width: width, height: height ?? 0)
  }
}
