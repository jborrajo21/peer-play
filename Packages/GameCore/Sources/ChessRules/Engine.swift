import GameCore

/// Finds good moves for the game review, on the phone itself.
///
/// It has its own board, which is about a hundred times faster than `Position`. It looks at a
/// fixed number of positions instead of a fixed time, so both phones get the same answers.
final class Engine {
  struct Answer: Equatable {
    /// In hundredths of a pawn, for the player to move. See `Engine.mate`.
    var bestScore: Int
    var playedScore: Int
    var best: ChessMove
    /// How many half-moves the engine looked ahead.
    var depth: Int
  }

  /// How a move compares with the others at first glance, which sees only captures.
  struct Glance {
    let score: Int
    /// Of the move that looks best.
    let bestScore: Int
  }

  /// The score of giving checkmate now. Every half-move before it costs one.
  static let mate = 30_000
  private static let isMate = 29_000
  private static let maximumPly = 64

  // Squares are row * 16 + column, so that `square & 0x88` tells whether one is off the board.
  // White pieces are 1...6 in the order of `kinds`, and black ones are negative.
  private static let kinds: [Kind] = [.pawn, .knight, .bishop, .rook, .queen, .king]
  private static let (pawn, knight, bishop, rook, queen, king) = (1, 2, 3, 4, 5, 6)
  private var board = [Int8](repeating: 0, count: 128)
  /// 1 for white and -1 for black.
  private var turn = 1
  /// White's king side and queen side, then black's.
  private var castling: UInt8 = 0
  /// Only set if a pawn stands ready to take. -1 if there is none.
  private var enPassant = -1
  private var kings = (white: 0, black: 0)
  private var hash: UInt64 = 0

  private struct Move: Equatable {
    var from: UInt8 = 0
    var to: UInt8 = 0
    var promotion: UInt8 = 0
  }

  private struct Undo {
    let taken: Int8
    let castling: UInt8
    let enPassant: Int
    let hash: UInt64
  }

  /// What is known about a position from earlier.
  private struct Memory {
    enum Bound: UInt8 { case exact, atLeast, atMost }
    var hash: UInt64 = 0
    var move = Move()
    var score: Int16 = 0
    var depth: Int8 = -1
    var bound = Bound.exact
  }

  private var memory = [Memory](repeating: Memory(), count: 1 << 17)
  private var killers = [Move](repeating: Move(), count: 2 * (maximumPly + 1))
  private var history = [Int](repeating: 0, count: 2 * 128 * 128)
  private var path: [UInt64] = []
  /// Positions looked at for this answer.
  private(set) var count = 0
  private var limit = Int.max
  private var isStopped = false

  /// The game before this position. Going back to it counts as a draw.
  private var earlier: [UInt64] = []

  init(_ position: Position, after earlier: [Position] = []) {
    self.earlier = earlier.map {
      set($0)
      return hash
    }
    set(position)
  }

  func set(_ position: Position) {
    for square in Square.all {
      let index = square.row * 16 + square.column
      board[index] = 0
      guard let piece = position[square], let kind = Self.kinds.firstIndex(of: piece.kind) else {
        continue
      }
      board[index] = Int8(piece.side == .white ? kind + 1 : -kind - 1)
      if piece.kind == .king {
        if piece.side == .white { kings.white = index } else { kings.black = index }
      }
    }
    turn = position.turn == .white ? 1 : -1
    castling = 0
    for (bit, corner) in [(0, 7), (0, 0), (7, 7), (7, 0)].enumerated()
    where position.castling.contains(Square(row: corner.0, column: corner.1)) {
      castling |= 1 << UInt8(bit)
    }
    enPassant = -1
    if let target = position.enPassant {
      let index = target.row * 16 + target.column
      if isPawnReady(toTake: index, by: turn) { enPassant = index }
    }
    hash = fullHash()
  }

  // MARK: Answers

  /// Compares the played move with the best one, after looking at up to `limit` positions for
  /// each. Nil if the played move is not legal.
  func compare(_ played: ChessMove, limit: Int) -> Answer? {
    let legal = legalMoves()
    guard var best = legal.first, let mine = legal.first(where: { chessMove($0) == played }) else {
      return nil
    }
    count = 0
    isStopped = false
    path = earlier + [hash]
    killers = [Move](repeating: Move(), count: killers.count)
    history = [Int](repeating: 0, count: history.count)
    var ordered = legal
    var answer: Answer?
    for depth in 1..<Self.maximumPly / 2 {
      // The first round is short and always finished, so that there is an answer.
      self.limit = depth == 1 ? .max : limit
      var alpha = -Self.mate
      for (index, move) in ordered.enumerated() {
        let undo = make(move)
        var score = -search(depth - 1, index == 0 ? -Self.mate : -alpha - 1, -alpha, 1)
        if index > 0, score > alpha { score = -search(depth - 1, -Self.mate, -alpha, 1) }
        unmake(move, undo)
        if isStopped { break }
        if index == 0 || score > alpha { (alpha, best) = (score, move) }
      }
      if isStopped { break }
      ordered.removeAll { $0 == best }
      ordered.insert(best, at: 0)

      var playedScore = alpha
      if mine != best {
        // Exactly as deep, because scores of different depths cannot be compared.
        self.limit = depth == 1 ? .max : count + limit
        let undo = make(mine)
        playedScore = -search(depth - 1, -Self.mate, Self.mate, 1)
        unmake(mine, undo)
        if isStopped { break }
      }
      // The second look can find a little more.
      if playedScore > alpha { (alpha, best) = (playedScore, mine) }
      answer = Answer(
        bestScore: alpha, playedScore: playedScore, best: chessMove(best), depth: depth)
      // A checkmate cannot get better, but the played move still needs a proper look.
      let isSettled = abs(alpha) > Self.isMate && Self.mate - abs(alpha) <= depth
      if count > limit / 2 || isSettled && (mine == best || depth >= 6) { break }
    }
    return answer
  }

  /// Nil if the move is not legal.
  func glance(at move: ChessMove) -> Glance? {
    count = 0
    limit = .max
    isStopped = false
    var (mine, best): (Int?, Int) = (nil, -Self.mate)
    for other in legalMoves() {
      let undo = make(other)
      // Anyone sees a checkmate.
      let isMate =
        isAttacked(turn > 0 ? kings.white : kings.black, by: -turn) && legalMoves().isEmpty
      let score = isMate ? Self.mate - 1 : -quiet(-Self.mate, Self.mate, 1)
      unmake(other, undo)
      best = max(best, score)
      if chessMove(other) == move { mine = score }
    }
    return mine.map { Glance(score: $0, bestScore: best) }
  }

  /// The best score without one of the moves, looking as far as in an earlier answer. Nil if
  /// there is no other move, or if it takes more than `limit` positions.
  func bestScore(without move: ChessMove, depth: Int, limit: Int) -> Int? {
    count = 0
    self.limit = limit
    isStopped = false
    path = [hash]
    var best: Int?
    for other in legalMoves() where chessMove(other) != move {
      let undo = make(other)
      let score = -search(depth - 1, -Self.mate, -(best ?? -Self.mate), 1)
      unmake(other, undo)
      if isStopped { return nil }
      best = max(best ?? score, score)
    }
    return best
  }

  /// Every move with its score, after looking `depth` half-moves ahead.
  func scores(depth: Int) -> [(move: ChessMove, score: Int)] {
    (count, limit, isStopped, path) = (0, .max, false, earlier + [hash])
    return legalMoves().map { move in
      let undo = make(move)
      defer { unmake(move, undo) }
      return (chessMove(move), -search(depth - 1, -Self.mate, Self.mate, 1))
    }
  }

  /// For tests, which compare them with `Position.legalMoves()`.
  func legalChessMoves() -> [ChessMove] { legalMoves().map(chessMove) }

  /// How many positions there are after `depth` half-moves. For tests.
  func countPositions(depth: Int) -> Int {
    guard depth > 0 else { return hash == fullHash() ? 1 : 0 }
    return legalMoves().reduce(0) { total, move in
      let undo = make(move)
      defer { unmake(move, undo) }
      return total + countPositions(depth: depth - 1)
    }
  }

  private func chessMove(_ move: Move) -> ChessMove {
    func square(_ index: UInt8) -> Square { Square(row: Int(index >> 4), column: Int(index & 7)) }
    return ChessMove(
      from: square(move.from), to: square(move.to),
      promotion: move.promotion == 0 ? nil : Self.kinds[Int(move.promotion) - 1])
  }

  // MARK: Search

  /// The score for the player to move, exact if it is between `alpha` and `beta`.
  private func search(
    _ depth: Int, _ alpha: Int, _ beta: Int, _ ply: Int, canPass: Bool = true
  ) -> Int {
    if path.contains(hash) || hasTooFewPieces { return 0 }
    let isCheck = isAttacked(turn > 0 ? kings.white : kings.black, by: -turn)
    // Look further while in check, because the position is not quiet.
    let depth = isCheck ? depth + 1 : depth
    if depth <= 0 || ply >= Self.maximumPly { return quiet(alpha, beta, ply) }
    count += 1
    if count > limit { isStopped = true }
    if isStopped { return 0 }

    var alpha = alpha
    let slot = Int(truncatingIfNeeded: hash) & (memory.count - 1)
    let known = memory[slot]
    var first = Move()
    if known.hash == hash, known.depth >= 0 {
      first = known.move
      if Int(known.depth) >= depth {
        var score = Int(known.score)
        // Mates are stored as counted from the position itself.
        if score > Self.isMate { score -= ply } else if score < -Self.isMate { score += ply }
        switch known.bound {
        case .exact: return score
        case .atLeast: if score >= beta { return score }
        case .atMost: if score <= alpha { return score }
        }
      }
    }

    path.append(hash)
    defer { path.removeLast() }

    // If even passing is good enough, a move will be too.
    if canPass, !isCheck, depth >= 3, abs(beta) < Self.isMate, hasPieces(turn) {
      let before = (enPassant, hash)
      if enPassant >= 0 { hash ^= Self.keys[Self.passingKey + enPassant & 7] }
      enPassant = -1
      turn = -turn
      hash ^= Self.keys[Self.turnKey]
      let score = -search(depth - 3, -beta, -beta + 1, ply + 1, canPass: false)
      turn = -turn
      (enPassant, hash) = before
      if isStopped { return 0 }
      if score >= beta { return abs(score) > Self.isMate ? beta : score }
    }

    var (best, bestMove) = (-Self.mate, Move())
    var tried = 0
    var bound = Memory.Bound.atMost
    var moves = possibleMoves(onlyCaptures: false)
    var values = moves.map { value(of: $0, first: first, ply: ply) }
    for index in moves.indices {
      Self.bringBest(to: index, &moves, &values)
      let move = moves[index]
      let isQuiet = board[Int(move.to)] == 0 && move.promotion == 0
      let undo = make(move)
      if isAttacked(turn > 0 ? kings.black : kings.white, by: turn) {
        unmake(move, undo)
        continue
      }
      tried += 1
      var score: Int
      if tried == 1 {
        score = -search(depth - 1, -beta, -alpha, ply + 1)
      } else {
        // Later moves are rarely better, so look less far first.
        let less = isQuiet && !isCheck && depth >= 3 && tried > 4 ? 1 : 0
        score = -search(depth - 1 - less, -alpha - 1, -alpha, ply + 1)
        if less > 0, score > alpha { score = -search(depth - 1, -alpha - 1, -alpha, ply + 1) }
        if score > alpha, score < beta { score = -search(depth - 1, -beta, -alpha, ply + 1) }
      }
      unmake(move, undo)
      if isStopped { return 0 }
      if score > best { (best, bestMove) = (score, move) }
      if score > alpha {
        alpha = score
        bound = .exact
      }
      if alpha >= beta {
        bound = .atLeast
        if isQuiet {
          if killers[2 * ply] != move {
            killers[2 * ply + 1] = killers[2 * ply]
            killers[2 * ply] = move
          }
          history[historyIndex(move)] += depth * depth
        }
        break
      }
    }
    if tried == 0 { return isCheck ? ply - Self.mate : 0 }
    var stored = best
    if stored > Self.isMate { stored += ply } else if stored < -Self.isMate { stored -= ply }
    memory[slot] = Memory(
      hash: hash, move: bestMove, score: Int16(clamping: stored), depth: Int8(clamping: depth),
      bound: bound)
    return best
  }

  /// Plays captures to their end, so that a piece about to be taken is not counted.
  private func quiet(_ alpha: Int, _ beta: Int, _ ply: Int) -> Int {
    count += 1
    if count > limit { isStopped = true }
    if isStopped { return 0 }
    var best = evaluation
    var alpha = max(alpha, best)
    if alpha >= beta || ply >= 2 * Self.maximumPly { return best }
    var moves = possibleMoves(onlyCaptures: true)
    var values = moves.map { value(of: $0, first: Move(), ply: nil) }
    for index in moves.indices {
      Self.bringBest(to: index, &moves, &values)
      let move = moves[index]
      let undo = make(move)
      if isAttacked(turn > 0 ? kings.black : kings.white, by: turn) {
        unmake(move, undo)
        continue
      }
      let score = -quiet(-beta, -alpha, ply + 1)
      unmake(move, undo)
      if isStopped { return 0 }
      best = max(best, score)
      alpha = max(alpha, score)
      if alpha >= beta { break }
    }
    return best
  }

  /// Moves with high values are looked at first.
  private func value(of move: Move, first: Move, ply: Int?) -> Int {
    if move == first { return 1 << 40 }
    let taken = Int(abs(board[Int(move.to)]))
    let isPassing = Int(move.to) == enPassant && abs(board[Int(move.from)]) == Self.pawn
    if taken > 0 || move.promotion > 0 || isPassing {
      return 1 << 36 + (taken * 8 + Int(move.promotion) * 8) << 8
        - Int(abs(board[Int(move.from)]))
    }
    guard let ply else { return 0 }
    if move == killers[2 * ply] { return 1 << 35 }
    if move == killers[2 * ply + 1] { return 1 << 34 }
    return history[historyIndex(move)]
  }

  private func historyIndex(_ move: Move) -> Int {
    ((turn > 0 ? 0 : 1) << 7 | Int(move.from)) << 7 | Int(move.to)
  }

  private static func bringBest(to index: Int, _ moves: inout [Move], _ values: inout [Int]) {
    var best = index
    for other in index + 1..<max(moves.count, index + 1) where values[other] > values[best] {
      best = other
    }
    guard best != index else { return }
    moves.swapAt(index, best)
    values.swapAt(index, best)
  }

  // MARK: Moves

  private static let jumps = [33, 31, 18, 14, -33, -31, -18, -14]
  private static let diagonals = [17, 15, -17, -15]
  private static let straights = [16, 1, -16, -1]
  private static let around = straights + diagonals

  private func legalMoves() -> [Move] {
    possibleMoves(onlyCaptures: false).filter { move in
      let undo = make(move)
      defer { unmake(move, undo) }
      return !isAttacked(turn > 0 ? kings.black : kings.white, by: turn)
    }
  }

  /// May leave the king in check. Promotions count as captures.
  private func possibleMoves(onlyCaptures: Bool) -> [Move] {
    var moves: [Move] = []
    moves.reserveCapacity(onlyCaptures ? 12 : 48)
    func slide(_ from: Int, _ steps: [Int], isFar: Bool) {
      for step in steps {
        var to = from + step
        while to & 0x88 == 0 {
          let taken = Int(board[to]) * turn
          if taken > 0 { break }
          if taken < 0 || !onlyCaptures {
            moves.append(Move(from: UInt8(to: from), to: UInt8(to: to)))
          }
          if taken < 0 || !isFar { break }
          to += step
        }
      }
    }
    func addPawnMove(_ from: Int, _ to: Int) {
      guard to >> 4 == (turn > 0 ? 7 : 0) else {
        return moves.append(Move(from: UInt8(to: from), to: UInt8(to: to)))
      }
      for kind in [Self.queen, Self.knight, Self.rook, Self.bishop] {
        moves.append(Move(from: UInt8(to: from), to: UInt8(to: to), promotion: UInt8(to: kind)))
      }
    }
    for row in 0..<8 {
      for from in row * 16..<row * 16 + 8 {
        switch Int(board[from]) * turn {
        case Self.pawn:
          let ahead = from + 16 * turn
          if ahead & 0x88 == 0, board[ahead] == 0 {
            if !onlyCaptures || ahead >> 4 == (turn > 0 ? 7 : 0) { addPawnMove(from, ahead) }
            if !onlyCaptures, row == (turn > 0 ? 1 : 6), board[ahead + 16 * turn] == 0 {
              addPawnMove(from, ahead + 16 * turn)
            }
          }
          for to in [ahead - 1, ahead + 1] where to & 0x88 == 0 {
            if Int(board[to]) * turn < 0 || to == enPassant { addPawnMove(from, to) }
          }
        case Self.knight: slide(from, Self.jumps, isFar: false)
        case Self.bishop: slide(from, Self.diagonals, isFar: true)
        case Self.rook: slide(from, Self.straights, isFar: true)
        case Self.queen: slide(from, Self.around, isFar: true)
        case Self.king:
          slide(from, Self.around, isFar: false)
          if !onlyCaptures { addCastling(from, to: &moves) }
        default: break
        }
      }
    }
    return moves
  }

  private func addCastling(_ from: Int, to moves: inout [Move]) {
    let rights = turn > 0 ? castling & 3 : castling >> 2
    guard rights != 0, !isAttacked(from, by: -turn) else { return }
    if rights & 1 != 0, board[from + 1] == 0, board[from + 2] == 0,
      !isAttacked(from + 1, by: -turn)
    {
      moves.append(Move(from: UInt8(to: from), to: UInt8(to: from + 2)))
    }
    if rights & 2 != 0, board[from - 1] == 0, board[from - 2] == 0, board[from - 3] == 0,
      !isAttacked(from - 1, by: -turn)
    {
      moves.append(Move(from: UInt8(to: from), to: UInt8(to: from - 2)))
    }
  }

  private func isAttacked(_ square: Int, by side: Int) -> Bool {
    for step in [15, 17] {
      let from = square - step * side
      if from & 0x88 == 0, Int(board[from]) == Self.pawn * side { return true }
    }
    for step in Self.jumps where (square + step) & 0x88 == 0 {
      if Int(board[square + step]) == Self.knight * side { return true }
    }
    for (index, step) in Self.around.enumerated() {
      var from = square + step
      var isNext = true
      while from & 0x88 == 0 {
        let piece = Int(board[from]) * side
        if piece != 0 || board[from] != 0 {
          let slider = index < 4 ? Self.rook : Self.bishop
          if piece == slider || piece == Self.queen || isNext && piece == Self.king { return true }
          break
        }
        isNext = false
        from += step
      }
    }
    return false
  }

  private func isPawnReady(toTake target: Int, by side: Int) -> Bool {
    [target - 16 * side - 1, target - 16 * side + 1].contains {
      $0 & 0x88 == 0 && Int(board[$0]) == Self.pawn * side
    }
  }

  private func put(_ piece: Int8, on square: Int) {
    if board[square] != 0 { hash ^= Self.key(board[square], square) }
    board[square] = piece
    if piece != 0 { hash ^= Self.key(piece, square) }
  }

  private func make(_ move: Move) -> Undo {
    let (from, to) = (Int(move.from), Int(move.to))
    let piece = board[from]
    let kind = Int(abs(piece))
    let undo = Undo(taken: board[to], castling: castling, enPassant: enPassant, hash: hash)
    if enPassant >= 0 { hash ^= Self.keys[Self.passingKey + enPassant & 7] }
    if kind == Self.pawn, to == enPassant { put(0, on: to - 16 * turn) }
    enPassant = -1
    put(0, on: from)
    put(move.promotion == 0 ? piece : Int8(Int(move.promotion) * turn), on: to)
    if kind == Self.king {
      if turn > 0 { kings.white = to } else { kings.black = to }
      if abs(to - from) == 2 {
        let corner = to > from ? from + 3 : from - 4
        put(board[corner], on: (from + to) / 2)
        put(0, on: corner)
      }
    }
    if castling != 0 {
      hash ^= Self.keys[Self.castlingKey + Int(castling)]
      castling &= Self.rightsLeft(from) & Self.rightsLeft(to)
      hash ^= Self.keys[Self.castlingKey + Int(castling)]
    }
    if kind == Self.pawn, abs(to - from) == 32, isPawnReady(toTake: (from + to) / 2, by: -turn) {
      enPassant = (from + to) / 2
      hash ^= Self.keys[Self.passingKey + enPassant & 7]
    }
    turn = -turn
    hash ^= Self.keys[Self.turnKey]
    return undo
  }

  private func unmake(_ move: Move, _ undo: Undo) {
    turn = -turn
    let (from, to) = (Int(move.from), Int(move.to))
    let piece = move.promotion == 0 ? board[to] : Int8(Self.pawn * turn)
    board[from] = piece
    board[to] = undo.taken
    if abs(piece) == Self.pawn, to == undo.enPassant { board[to - 16 * turn] = Int8(-turn) }
    if abs(piece) == Self.king {
      if turn > 0 { kings.white = from } else { kings.black = from }
      if abs(to - from) == 2 {
        let corner = to > from ? from + 3 : from - 4
        board[corner] = board[(from + to) / 2]
        board[(from + to) / 2] = 0
      }
    }
    (castling, enPassant, hash) = (undo.castling, undo.enPassant, undo.hash)
  }

  /// The castling rights that remain after a piece moves from or to a square.
  private static func rightsLeft(_ square: Int) -> UInt8 {
    switch square {
    case 0x07: 0b1110
    case 0x00: 0b1101
    case 0x04: 0b1100
    case 0x77: 0b1011
    case 0x70: 0b0111
    case 0x74: 0b0011
    default: 0b1111
    }
  }

  // MARK: Hash

  private static let (turnKey, castlingKey, passingKey) = (12 * 128, 12 * 128 + 1, 12 * 128 + 17)
  private static let keys: [UInt64] = {
    var generator = SplitMix64(seed: 0xC4E5)
    return (0..<12 * 128 + 25).map { _ in generator.next() }
  }()

  private static func key(_ piece: Int8, _ square: Int) -> UInt64 {
    keys[(piece > 0 ? Int(piece) - 1 : 5 - Int(piece)) << 7 | square]
  }

  private func fullHash() -> UInt64 {
    var hash = Self.keys[Self.castlingKey + Int(castling)]
    for square in board.indices where board[square] != 0 {
      hash ^= Self.key(board[square], square)
    }
    if turn < 0 { hash ^= Self.keys[Self.turnKey] }
    if enPassant >= 0 { hash ^= Self.keys[Self.passingKey + enPassant & 7] }
    return hash
  }

  // MARK: Evaluation

  private static let worth = [0, 100, 320, 330, 500, 950, 0]

  private func hasPieces(_ side: Int) -> Bool {
    board.contains { Int($0) * side > Self.pawn && Int($0) * side < Self.king }
  }

  /// At most one knight or bishop beside the kings.
  private var hasTooFewPieces: Bool {
    var minor = 0
    for piece in board where piece != 0 {
      switch Int(abs(piece)) {
      case Self.king: continue
      case Self.knight, Self.bishop: minor += 1
      default: return false
      }
      if minor > 1 { return false }
    }
    return true
  }

  /// A quick judgement of a quiet position, for the player to move.
  private var evaluation: Int {
    // Pawns per file, with an empty one at each end.
    var pawns = (white: SIMD16<Int8>(), black: SIMD16<Int8>())
    var strength = 0  // of the pieces, to tell the middle of the game from its end
    for square in 0..<120 where square & 0x88 == 0 && board[square] != 0 {
      let piece = board[square]
      if piece == 1 { pawns.white[square & 7 + 1] += 1 }
      if piece == -1 { pawns.black[square & 7 + 1] += 1 }
      if abs(piece) != 1 { strength += Self.worth[Int(abs(piece))] }
    }
    let middle = min(strength, 6_000)

    var total = 0
    var bishops = (white: 0, black: 0)
    for square in 0..<120 where square & 0x88 == 0 && board[square] != 0 {
      let side = board[square] > 0 ? 1 : -1
      let kind = Int(abs(board[square]))
      let column = square & 7
      let row = side > 0 ? square >> 4 : 7 - square >> 4
      let edge = max(abs(2 * row - 7), abs(2 * column - 7)) / 2  // 0 in the centre, 3 at the edge
      let file = column + 1
      let (mine, theirs) = side > 0 ? (pawns.white, pawns.black) : (pawns.black, pawns.white)
      var value = Self.worth[kind]
      switch kind {
      case Self.pawn:
        value += [0, 0, 4, 10, 22, 40, 70, 0][row]
        if column == 3 || column == 4 { value += row == 3 || row == 4 ? 20 : row == 1 ? -12 : 4 }
        if mine[file] > 1 { value -= 10 }
        if mine[file - 1] == 0, mine[file + 1] == 0 { value -= 12 }
        if isPassed(square, side) { value += [0, 5, 10, 20, 40, 70, 110, 0][row] }
      case Self.knight: value += 24 - 16 * edge
      case Self.bishop:
        value += 14 - 8 * edge
        if side > 0 { bishops.white += 1 } else { bishops.black += 1 }
      case Self.rook:
        if mine[file] == 0 { value += theirs[file] == 0 ? 20 : 10 }
        if row == 6 { value += 15 }
      case Self.queen: value += 4 - 3 * edge
      default:
        // In the middle of the game a king hides behind pawns, and in the end it helps.
        var safety = -25 * row
        if row == 0, column >= 6 || column <= 2 { safety += 30 }
        for next in [15, 16, 17] {
          let ahead = square + next * side
          if ahead & 0x88 == 0, Int(board[ahead]) == side { safety += 10 }
        }
        value += (safety * middle + (30 - 20 * edge) * (6_000 - middle)) / 6_000
      }
      total += side * value
    }
    if bishops.white > 1 { total += 30 }
    if bishops.black > 1 { total -= 30 }
    return total * turn + 10
  }

  /// No pawn of the opponent can stop or take it on its way.
  private func isPassed(_ square: Int, _ side: Int) -> Bool {
    var ahead = square + 16 * side
    while ahead & 0x88 == 0 {
      for other in ahead - 1...ahead + 1 where other & 0x88 == 0 && Int(board[other]) == -side {
        return false
      }
      ahead += 16 * side
    }
    return true
  }
}

extension UInt8 {
  /// For numbers that are known to be small.
  fileprivate init(to value: Int) { self.init(truncatingIfNeeded: value) }
}
