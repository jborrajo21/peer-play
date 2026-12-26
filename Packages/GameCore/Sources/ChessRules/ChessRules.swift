import GameCore

public enum ChessRules: GameRules {
  public enum TimeControl: String, Codable, CaseIterable, Sendable {
    case untimed, fiveMinutes, tenMinutes

    public var time: Duration? {
      switch self {
      case .untimed: nil
      case .fiveMinutes: .seconds(300)
      case .tenMinutes: .seconds(600)
      }
    }
  }

  public enum Ending: Codable, Equatable, Sendable {
    case checkmate(winner: Player)
    case resignation(winner: Player)
    case timeout(winner: Player)
    case stalemate, repetition, fiftyMoves, insufficientMaterial, agreement
  }

  public struct State: Codable, Equatable, Sendable {
    var position = Position.start
    let white: Player
    /// Nil until the host has chosen.
    var timeControl: TimeControl?
    var clocks: [Player: Duration] = [:]
    var history: [ChessMove] = []
    /// The moves in standard notation.
    var notation: [String] = []
    var repetitions: [String: Int] = [Position.start.repetitionKey: 1]
    var drawOffer: Player?
    /// How many moves had been made when each player last offered a draw.
    var lastOffers: [Player: Int] = [:]
    var ending: Ending?

    func player(_ side: Side) -> Player { side == .white ? white : white.other }
    var playerToMove: Player { player(position.turn) }
  }

  public enum Move: Codable, Equatable, Sendable {
    case chooseTime(TimeControl)
    case move(ChessMove)
    case offerDraw, acceptDraw, resign
  }

  /// Nothing in chess is hidden.
  public struct PlayerView: Codable, Equatable, Sendable {
    public let board: [Piece?]
    public let white: Player
    public let turn: Player
    /// Nil until the host has chosen.
    public let timeControl: TimeControl?
    public let clocks: [Player: Duration]
    public let legalMoves: [ChessMove]
    public let lastMove: ChessMove?
    public let isCheck: Bool
    public let drawOffer: Player?
    public let canOfferDraw: Bool
    public let notation: [String]
    public let ending: Ending?

    public subscript(square: Square) -> Piece? { board[square.row * 8 + square.column] }
  }

  public static func initial(seed: UInt64, firstPlayer: Player) -> State {
    State(white: firstPlayer)
  }

  public static func apply(_ move: Move, by player: Player, to state: inout State) throws {
    guard state.ending == nil else { throw MoveError.gameOver }
    if case .chooseTime(let control) = move {
      guard player == .host, state.timeControl == nil else { throw MoveError.notAllowed }
      state.timeControl = control
      if let time = control.time { state.clocks = [.host: time, .guest: time] }
      return
    }
    guard state.timeControl != nil else { throw MoveError.notAllowed }
    switch move {
    case .chooseTime: break
    case .move(let move):
      guard state.playerToMove == player else { throw MoveError.notYourTurn }
      guard state.position.legalMoves().contains(move) else { throw MoveError.notAllowed }
      perform(move, by: player, on: &state)
    case .offerDraw:
      guard canOfferDraw(player, in: state) else { throw MoveError.notAllowed }
      state.drawOffer = player
      state.lastOffers[player] = state.history.count
    case .acceptDraw:
      guard state.drawOffer == player.other else { throw MoveError.notAllowed }
      state.ending = .agreement
    case .resign:
      state.ending = .resignation(winner: player.other)
    }
  }

  public static func view(of state: State, for player: Player) -> PlayerView {
    PlayerView(
      board: state.position.board, white: state.white, turn: state.playerToMove,
      timeControl: state.timeControl, clocks: state.clocks,
      legalMoves: state.ending == nil && state.timeControl != nil
        ? state.position.legalMoves() : [],
      lastMove: state.history.last, isCheck: state.position.isInCheck(state.position.turn),
      drawOffer: state.drawOffer, canOfferDraw: canOfferDraw(player, in: state),
      notation: state.notation, ending: state.ending)
  }

  public static func outcome(of state: State) -> Outcome? {
    switch state.ending {
    case nil: nil
    case .checkmate(let winner), .resignation(let winner), .timeout(let winner): .win(winner)
    case .stalemate, .repetition, .fiftyMoves, .insufficientMaterial, .agreement: .draw
    }
  }

  /// Runs the clock of the player to move. Tells the players once a second.
  public static func advance(
    _ state: inout State, by elapsed: Duration, freshSeed: () -> UInt64
  ) -> Bool {
    let player = state.playerToMove
    guard state.ending == nil, let before = state.clocks[player] else { return false }
    let after = max(.zero, before - elapsed)
    state.clocks[player] = after
    if after == .zero {
      state.ending = .timeout(winner: player.other)
      return true
    }
    return before.components.seconds != after.components.seconds
  }

  /// One offer per position, and none while the other player's is open.
  private static func canOfferDraw(_ player: Player, in state: State) -> Bool {
    state.ending == nil && state.timeControl != nil && state.drawOffer == nil
      && state.lastOffers[player] != state.history.count
  }

  private static func perform(_ move: ChessMove, by player: Player, on state: inout State) {
    let before = state.position
    state.position.perform(move)
    state.history.append(move)
    // Moving instead of answering declines the offer.
    if state.drawOffer == player.other { state.drawOffer = nil }

    let key = state.position.repetitionKey
    state.repetitions[key, default: 0] += 1
    let hasMoves = !state.position.legalMoves().isEmpty
    let isCheck = state.position.isInCheck(state.position.turn)
    state.notation.append(
      Notation.name(of: move, in: before, isCheck: isCheck, isMate: isCheck && !hasMoves))

    if !hasMoves {
      state.ending = isCheck ? .checkmate(winner: player) : .stalemate
    } else if state.position.hasInsufficientMaterial {
      state.ending = .insufficientMaterial
    } else if state.repetitions[key] == 3 {
      state.ending = .repetition
    } else if state.position.quietMoves >= 100 {
      state.ending = .fiftyMoves
    }
  }
}
