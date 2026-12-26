import Foundation
import Testing

@testable import GameCore

@Test func boardsKeepTheirPieces() throws {
  var board = Board<Int> { $0.row == $0.column ? $0.row : nil }
  board[Square(row: 0, column: 7)] = 9
  let copy = try JSONDecoder().decode(Board<Int>.self, from: JSONEncoder().encode(board))
  #expect(copy == board)
  #expect(copy[Square(row: 3, column: 3)] == 3 && copy[Square(row: 3, column: 4)] == nil)
  #expect(copy.firstSquare(with: 9)?.name == "h1")
  #expect(copy.pieces.count == 9)
}

@Test(arguments: ["[]", "[1]", "[null,1,2]"]) func boardsOfTheWrongSizeAreRefused(json: String) {
  #expect(throws: DecodingError.self) {
    try JSONDecoder().decode(Board<Int>.self, from: Data(json.utf8))
  }
}

@Test func squaresOffTheBoardAreRefused() throws {
  for (row, column) in [(8, 0), (0, 200), (-1, 3), (Int.max, Int.min)] {
    let json = Data(#"{"row":\#(row),"column":\#(column)}"#.utf8)
    #expect(throws: DecodingError.self) { try JSONDecoder().decode(Square.self, from: json) }
    #expect(Square(row: row, column: column).name == "?")
  }
  let json = Data(#"{"row":3,"column":4}"#.utf8)
  #expect(try JSONDecoder().decode(Square.self, from: json).name == "e4")
}
