import GameCore
import PeerKit
import SwiftUI

/// Everything shown while two phones are playing together.
struct SessionView: View {
  let app: AppModel
  let session: Session
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    NavigationStack {
      Group {
        if let match = session.match {
          MatchView(app: app, session: session, match: match)
        } else if app.solo != nil {
          // Only for a moment, while the first game starts or the last one closes.
          Color(.background).ignoresSafeArea()
        } else {
          LobbyView(app: app, session: session)
        }
      }
      #if DEBUG
        .toolbar {
          if let loopback = app.loopback {
            ToolbarItem(placement: .topBarTrailing) {
              Button("Drop connection", systemImage: "wifi.slash", action: loopback.drop)
            }
          }
        }
      #endif
    }
    .overlay {
      if session.status == .waiting, app.solo == nil { WaitingView(app: app, session: session) }
    }
    .onChange(of: scenePhase) { _, phase in
      app.solo?.isPaused = phase != .active
      if phase == .active { session.retryNow() }
      if phase == .background { session.appEnteredBackground() }
    }
    .onChange(of: session.match == nil) { _, isOver in
      // There is no lobby when playing alone.
      if isOver, app.solo != nil { app.closeSession() }
    }
    .onChange(of: session.status) { _, status in
      guard app.solo == nil else { return }
      switch status {
      case .waiting:
        AccessibilityNotification.Announcement("Waiting for other player").post()
      case .connected: AccessibilityNotification.Announcement("Connected").post()
      case .ended: break
      }
    }
    .alert(endTitle, isPresented: .constant(hasEnded)) {
      Button("OK", action: app.closeSession)
    } message: {
      Text(endMessage)
    }
  }

  private var hasEnded: Bool {
    if case .ended = session.status { true } else { false }
  }

  private var endTitle: String {
    if case .ended(let error?) = session.status { return error.title }
    return "The session ended"
  }

  private var endMessage: String {
    if case .ended(let error?) = session.status {
      return error.advice(isOnline: session.code.isOnline)
    }
    return "The other player left. Connect again to keep playing."
  }
}

/// Covers the game while the other phone is away, so nobody can study it for free.
private struct WaitingView: View {
  let app: AppModel
  let session: Session
  @State private var isLeaving = false

  var body: some View {
    VStack(spacing: 16) {
      ProgressView()
        .controlSize(.large)
      Text("Waiting for other player")
        .font(.title2.bold())
        .accessibilityIdentifier("waiting")
      Text(advice)
        .multilineTextAlignment(.center)
      if session.role == .host {
        Text("If they need to join again, the code is \(session.code.text).")
          .multilineTextAlignment(.center)
      }
      Button("Leave", role: .destructive) { isLeaving = true }
        .buttonStyle(.game)
    }
    .padding(32)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(.palette(.background))
    .accessibilityAddTraits(.isModal)
    .confirmationDialog("Leave this session?", isPresented: $isLeaving, titleVisibility: .visible) {
      Button("Leave", role: .destructive, action: app.closeSession)
    } message: {
      Text("A match in progress will be lost.")
    }
  }

  private var advice: String {
    if let problem = session.lastProblem, problem == .permissionDenied { return problem.advice }
    if session.code.isOnline, session.lastProblem == .offline {
      return "Check this phone’s internet connection. PeerPlay keeps trying."
    }
    if session.code.isOnline {
      return "Open PeerPlay on both phones, with an internet connection. "
        + "If they have left, tap Leave."
    }
    return "Open PeerPlay on both phones and keep them close, with Wi-Fi switched on. "
      + "If they have left, tap Leave."
  }
}

private struct LobbyView: View {
  let app: AppModel
  let session: Session
  @State private var report: PingReport?
  @State private var isMeasuring = false

  var body: some View {
    List {
      Section {
        if session.role == .guest { Text("The host chooses the game.") }
        GameList(games: games, session: session)
      } header: {
        Text("Games")
      } footer: {
        if session.code.isOnline {
          Text("The other games need both phones in the same room.")
        }
      }
      Section("Connection") {
        Button(isMeasuring ? "Testing…" : "Test the connection") {
          Task { await measure() }
        }
        .disabled(isMeasuring)
        if let report {
          LabeledContent("Median", value: milliseconds(report.median))
          LabeledContent("Worst", value: milliseconds(report.worst))
          LabeledContent("In order", value: report.arrivedInOrder ? "Yes" : "No")
        }
        Button("Disconnect", role: .destructive, action: app.closeSession)
      }
    }
    .navigationTitle(session.opponent.map { "Playing with \($0.name)" } ?? "Connecting…")
    .navigationBarTitleDisplayMode(.inline)
  }

  private var games: [Game] {
    app.games.map(\.game).filter { !session.code.isOnline || Game.online.contains($0) }
  }

  private func measure() async {
    isMeasuring = true
    report = try? await session.link?.measurePings()
    isMeasuring = false
  }

  private func milliseconds(_ duration: Duration) -> String {
    duration.formatted(.units(allowed: [.milliseconds], fractionalPart: .show(length: 1)))
  }
}

/// All games. Only the host can start one, and only when connected.
struct GameList: View {
  let games: [Game]
  var session: Session?

  var body: some View {
    ForEach(session == nil ? Game.allCases : games, id: \.self) { game in
      Group {
        if let session, games.contains(game) {
          Button {
            session.startMatch(of: game)
          } label: {
            row(game, session.tallyText(in: game))
          }
          .disabled(session.role == .guest)
        } else {
          row(game, games.contains(game) ? hint(game) : "Unavailable")
        }
      }
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("game-\(game.rawValue)")
    }
  }

  /// Nothing for games that can also be played alone.
  private func hint(_ game: Game) -> String? {
    SoloGame.games.contains(game) ? nil : "Connect to play"
  }

  private func row(_ game: Game, _ value: String?) -> some View {
    GameRow(game: game, value: value)
  }
}

/// A game's symbol and name, with an optional text at the end.
struct GameRow: View {
  let game: Game
  /// Nil if there is nothing to say. An empty one would also silence the title for VoiceOver.
  let value: String?

  var body: some View {
    if let value {
      LabeledContent {
        Text(value)
      } label: {
        title
      }
    } else {
      title
    }
  }

  private var title: some View {
    Label {
      Text(game.title)
    } icon: {
      Image(systemName: game.symbolName).accessibilityHidden(true)
    }
  }
}

extension Game {
  var symbolName: String {
    switch self {
    case .battleships: "ferry.fill"
    case .checkers: "circle.grid.2x2.fill"
    case .chess: "crown.fill"
    case .liarsDice: "die.face.5.fill"
    case .crazyEights: "8.circle.fill"
    case .poker: "suit.spade.fill"
    case .airHockey: "circle.circle.fill"
    case .pingPong: "figure.table.tennis"
    case .tiltMaze: "gyroscope"
    case .reactor: "atom"
    }
  }
}
