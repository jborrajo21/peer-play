/// Turns taps on the hand and the table into moves. Taps that lead to no allowed move do nothing.
public struct DominoesChoice: Equatable, Sendable {
  /// The one in the hand that waits for an end, because it fits at both.
  public private(set) var tile: DominoesRules.Tile?

  public init() {}

  public mutating func tapHand(
    _ tapped: DominoesRules.Tile, in view: DominoesRules.PlayerView
  ) -> DominoesRules.Move? {
    let ends = view.row.ends(for: tapped)
    guard view.myHand.contains(tapped), let end = ends.last else { return nil }
    // With the same number at both ends, it makes no difference.
    if ends.count == 1 || view.row.number(at: .left) == view.row.number(at: .right) {
      tile = nil
      return .play(tapped, at: end)
    }
    tile = tile == tapped ? nil : tapped
    return nil
  }

  public mutating func tapTable(
    _ end: DominoesRules.End, in view: DominoesRules.PlayerView
  ) -> DominoesRules.Move? {
    guard let chosen = tile, view.myHand.contains(chosen), view.row.ends(for: chosen).contains(end)
    else { return nil }
    tile = nil
    return .play(chosen, at: end)
  }
}
