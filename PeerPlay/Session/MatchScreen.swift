import BattleshipsRules
import BlackjackRules
import CheckersRules
import ChessRules
import ConnectFourRules
import CrazyEightsRules
import DominoesRules
import DotsAndBoxesRules
import GameCore
import LiarsDiceRules
import PeerKit
import PokerRules
import PoolRules
import ScopaRules
import SwiftUI
import WavelengthRules

/// What every game shares: the title, quitting, the result and the rematch.
struct MatchScreen<Content: View>: View {
  let session: Session
  let match: any AnyMatch
  /// Against the computer.
  var isSolo = false
  /// Opens a review of the finished game, in games that have one.
  var review: (() -> Void)?
  @ViewBuilder let content: Content
  @State private var isQuitting = false

  var body: some View {
    content
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Color(.background).ignoresSafeArea())
      .safeAreaInset(edge: .bottom) {
        if let outcome = match.outcome { result(outcome) }
      }
      .measuresPage()
      .navigationTitle(match.game.title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        if match.outcome == nil {
          ToolbarItem(placement: .cancellationAction) {
            Button("Quit") { isQuitting = true }
          }
        }
      }
      .confirmationDialog("Quit this match?", isPresented: $isQuitting, titleVisibility: .visible) {
        Button("Quit match", role: .destructive, action: session.quitMatch)
      } message: {
        Text(isSolo ? "It won’t count." : "It won’t count for either player.")
      }
      .sensoryFeedback(trigger: match.outcome) { _, outcome in
        switch outcome {
        case .win(session.role), .teamWin: .success
        case .win, .teamLoss: .error
        case .draw: .warning
        case nil: nil
        }
      }
      .onChange(of: match.outcome) { _, outcome in
        isQuitting = false
        if let outcome { AccessibilityNotification.Announcement(title(for: outcome)).post() }
      }
  }

  private func result(_ outcome: Outcome) -> some View {
    VStack(spacing: 12) {
      Text(title(for: outcome))
        .font(.title2.bold())
        .accessibilityIdentifier("result")
      if let tally = session.tallyText(in: match.game) {
        Text(tally)
          .accessibilityIdentifier("tally")
      }
      ViewThatFits(in: .horizontal) {
        HStack {
          reviewButton
          buttons
        }
        // On a small screen, the board needs the space more than an icon does.
        HStack {
          reviewButton.labelStyle(.titleOnly)
          buttons
        }
        VStack {
          reviewButton
          HStack { buttons }
        }
        VStack {
          reviewButton
          buttons
        }
      }
    }
    .padding()
    .frame(maxWidth: .infinity)
    .background(.regularMaterial)
  }

  @ViewBuilder private var reviewButton: some View {
    if let review {
      Button("Review", systemImage: "chart.xyaxis.line", action: review)
        .buttonStyle(.game)
        .accessibilityLabel("Game review")
        .fixedSize(horizontal: true, vertical: false)
    }
  }

  @ViewBuilder private var buttons: some View {
    Button("Menu", action: session.quitMatch)
      .buttonStyle(.game)
      .fixedSize(horizontal: true, vertical: false)
    Button("Play again", action: session.rematch)
      .buttonStyle(.gameProminent)
      .fixedSize(horizontal: true, vertical: false)
  }

  private func title(for outcome: Outcome) -> String {
    switch outcome {
    case .win(session.role): "You won"
    case .win: "\(session.opponentName) won"
    case .draw: "It’s a draw"
    case .teamWin: "You did it together"
    case .teamLoss: "You lost this one together"
    }
  }
}

extension Session {
  var opponentName: String { opponent?.name ?? "The other player" }

  /// Results against this opponent, or nil if there are none.
  func tallyText(in game: Game) -> String? {
    tally(in: game).text
  }
}

extension Tally {
  /// Nil if nothing was played.
  var text: String? {
    guard self != Tally() else { return nil }
    let drawn = draws == 0 ? "" : ", \(draws) drawn"
    return "\(wins) won, \(losses) lost\(drawn)"
  }
}

/// Chooses the screen for the game being played.
struct MatchView: View {
  let app: AppModel
  let session: Session
  let match: any AnyMatch

  var body: some View {
    MatchScreen(session: session, match: match, isSolo: app.solo != nil, review: review) {
      switch match {
      case let match as Match<BattleshipsRules>:
        BattleshipsView(match: match, opponent: session.opponentName)
      case let match as Match<CheckersRules>:
        CheckersView(match: match, opponent: session.opponentName)
      case let match as Match<ChessRules>:
        ChessView(match: match, myName: session.me.name, opponent: session.opponentName)
      case let match as Match<ConnectFourRules>:
        ConnectFourView(match: match, opponent: session.opponentName)
      case let match as Match<DotsAndBoxesRules>:
        DotsAndBoxesView(
          match: match, myName: session.me.name, opponent: session.opponentName)
      case let match as Match<LiarsDiceRules>:
        LiarsDiceView(match: match, opponent: session.opponentName)
      case let match as Match<DominoesRules>:
        DominoesView(match: match, opponent: session.opponentName)
      case let match as Match<PoolRules>:
        PoolView(match: match, opponent: session.opponentName)
      case let match as Match<CrazyEightsRules>:
        CrazyEightsView(match: match, opponent: session.opponentName)
      case let match as Match<PokerRules>:
        PokerView(match: match, opponent: session.opponentName)
      case let match as Match<BlackjackRules>:
        BlackjackView(match: match, opponent: session.opponentName)
      case let match as Match<ScopaRules>:
        ScopaView(match: match, opponent: session.opponentName)
      case let match as Match<WavelengthRules>:
        WavelengthView(match: match, opponent: session.opponentName)
      case let match as AirHockeyMatch:
        AirHockeyView(match: match, opponent: session.opponentName)
      case let match as PingPongMatch:
        PingPongView(match: match, opponent: session.opponentName)
      case let match as TiltMazeMatch:
        TiltMazeView(match: match, opponent: session.opponentName)
      case let match as ReactorMatch:
        ReactorView(match: match, opponent: session.opponentName)
      default:
        ProgressView()
      }
    }
    .id(match.id)
  }

  /// Only chess, and only if something was played.
  private var review: (() -> Void)? {
    guard let match = match as? Match<ChessRules>, let view = match.view, !view.history.isEmpty
    else { return nil }
    return {
      app.review(
        .init(
          id: match.id, view: view, side: view.side(of: match.me),
          names: [
            view.side(of: match.me): session.me.name,
            view.side(of: match.me.other): session.opponentName,
          ]))
    }
  }
}
