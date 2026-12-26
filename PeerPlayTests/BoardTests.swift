import CheckersRules
import GameCore
import Testing

@testable import PeerPlay

@Test("S4-05: the board maps taps to squares, with each player's pieces at the bottom")
func boardLayout() {
  let hostSide = BoardLayout(isFlipped: false)
  let guestSide = BoardLayout(isFlipped: true)
  #expect(hostSide.square(atRow: 7, column: 0) == Square(row: 0, column: 0))
  #expect(guestSide.square(atRow: 7, column: 0) == Square(row: 7, column: 7))

  let view = CheckersRules.view(
    of: CheckersRules.initial(seed: 0, firstPlayer: .host), for: .host)
  for (layout, me) in [(hostSide, Player.host), (guestSide, .guest)] {
    var seen = Set<Square>()
    for row in 0..<8 {
      for column in 0..<8 {
        let square = layout.square(atRow: row, column: column)
        seen.insert(square)
        #expect(layout.position(of: square) == (row, column))
        if let piece = view.board[square] { #expect(piece.owner == (row >= 5 ? me : me.other)) }
      }
    }
    #expect(seen == Set(Square.all))
  }
}

@Test func pathsAreBuiltSquareBySquare() {
  let (a, b, c, d) = (
    Square(row: 0, column: 0), Square(row: 2, column: 2), Square(row: 4, column: 4),
    Square(row: 0, column: 4)
  )
  let paths = [[a, b, c], [d, b]]
  var selection = PathSelection()
  #expect(selection.targets(in: paths).isEmpty)
  #expect(selection.tap(c, legalPaths: paths) == nil && selection.path.isEmpty)
  #expect(selection.tap(d, legalPaths: paths) == nil && selection.path == [d])
  #expect(selection.tap(a, legalPaths: paths) == nil && selection.path == [a])  // changes piece
  #expect(selection.targets(in: paths) == [b])
  #expect(selection.tap(b, legalPaths: paths) == nil && selection.path == [a, b])
  #expect(selection.targets(in: paths) == [c])
  #expect(selection.tap(c, legalPaths: paths) == [a, b, c])
  #expect(selection.path.isEmpty)
  _ = selection.tap(a, legalPaths: paths)
  _ = selection.tap(a, legalPaths: paths)  // a second tap lets go
  #expect(selection.path.isEmpty)
}
