import GameCore

public enum Notation {
  /// The move in standard notation, such as "Nbd7", "exd6" or "O-O+".
  static func name(
    of move: ChessMove, in position: Position, isCheck: Bool, isMate: Bool
  ) -> String {
    let suffix = isMate ? "#" : isCheck ? "+" : ""
    guard let piece = position[move.from] else { return "" }
    if piece.kind == .king, abs(move.to.column - move.from.column) == 2 {
      return (move.to.column == 6 ? "O-O" : "O-O-O") + suffix
    }
    let file = String(move.from.name.prefix(1))
    if piece.kind == .pawn {
      let capture = move.from.column == move.to.column ? "" : "\(file)x"
      let promotion = move.promotion.map { "=\($0.letter)" } ?? ""
      return capture + move.to.name + promotion + suffix
    }

    // Say which piece, if another of the same kind could go there too.
    let rivals = position.legalMoves().filter {
      $0.to == move.to && $0.from != move.from && position[$0.from] == piece
    }
    var origin = ""
    if !rivals.isEmpty {
      if !rivals.contains(where: { $0.from.column == move.from.column }) {
        origin = file
      } else if !rivals.contains(where: { $0.from.row == move.from.row }) {
        origin = String(move.from.name.suffix(1))
      } else {
        origin = move.from.name
      }
    }
    let capture = position[move.to] == nil ? "" : "x"
    return piece.kind.letter + origin + capture + move.to.name + suffix
  }

  /// A finished or unfinished game as PGN. `date` is written as "2026.12.26".
  public static func pgn(
    moves: [String], outcome: Outcome?, white: Player, whiteName: String, blackName: String,
    date: String
  ) -> String {
    let result =
      switch outcome {
      case .win(white): "1-0"
      case .win: "0-1"
      case .draw: "1/2-1/2"
      case .teamWin, .teamLoss, .winners, nil: "*"
      }
    func escaped(_ text: String) -> String {
      text.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"")
    }
    let tags = [
      ("Event", "PeerPlay"), ("Site", "?"), ("Date", date), ("Round", "?"),
      ("White", escaped(whiteName)), ("Black", escaped(blackName)), ("Result", result),
    ]
    var words: [String] = []
    for (index, move) in moves.enumerated() {
      if index.isMultiple(of: 2) { words.append("\(index / 2 + 1).") }
      words.append(move)
    }
    words.append(result)

    // PGN lines must stay under 80 characters.
    var lines = [""]
    for word in words {
      let isFirst = lines[lines.count - 1].isEmpty
      if !isFirst, lines[lines.count - 1].count + 1 + word.count >= 80 { lines.append("") }
      lines[lines.count - 1] += lines[lines.count - 1].isEmpty ? word : " \(word)"
    }
    return tags.map { "[\($0.0) \"\($0.1)\"]\n" }.joined() + "\n"
      + lines.joined(separator: "\n") + "\n"
  }
}
