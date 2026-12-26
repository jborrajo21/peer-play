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
          MatchView(session: session, match: match)
        } else {
          LobbyView(app: app, session: session)
        }
      }
    }
    #if DEBUG
      .safeAreaInset(edge: .bottom) {
        if let loopback = app.loopback {
          Button("Drop connection", action: loopback.drop).font(.caption)
        }
      }
    #endif
    .overlay {
      if session.status == .waiting { WaitingView(app: app, session: session) }
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { session.retryNow() }
      if phase == .background { session.appEnteredBackground() }
    }
    .onChange(of: session.status) { _, status in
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
    if case .ended(let error?) = session.status { return error.advice }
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
        Text("If they need to join again, the code is \(session.code.digits).")
          .multilineTextAlignment(.center)
      }
      Button("Leave", role: .destructive) { isLeaving = true }
        .buttonStyle(.bordered)
    }
    .padding(32)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(.background)
    .accessibilityAddTraits(.isModal)
    .confirmationDialog("Leave this session?", isPresented: $isLeaving, titleVisibility: .visible) {
      Button("Leave", role: .destructive, action: app.closeSession)
    } message: {
      Text("A match in progress will be lost.")
    }
  }

  private var advice: String {
    if let problem = session.lastProblem, problem == .permissionDenied { return problem.advice }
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
        GameList(games: app.games.map(\.game), session: session)
      } header: {
        Text("Games")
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

  private func measure() async {
    isMeasuring = true
    report = try? await session.link?.measurePings()
    isMeasuring = false
  }

  private func milliseconds(_ duration: Duration) -> String {
    duration.formatted(.units(allowed: [.milliseconds], fractionalPart: .show(length: 1)))
  }
}

/// All nine games. Only the host can start one, and only when connected.
struct GameList: View {
  let games: [Game]
  var session: Session?

  var body: some View {
    ForEach(Game.allCases, id: \.self) { game in
      Group {
        if let session, games.contains(game) {
          Button {
            session.startMatch(of: game)
          } label: {
            LabeledContent(game.title, value: score(in: game, session))
          }
          .disabled(session.role == .guest)
        } else {
          LabeledContent(game.title, value: games.contains(game) ? "" : "Unavailable")
        }
      }
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("game-\(game.rawValue)")
    }
  }

  private func score(in game: Game, _ session: Session) -> String {
    let tally = session.tally(in: game)
    guard tally != Tally() else { return "" }
    let draws = tally.draws == 0 ? "" : ", \(tally.draws) drawn"
    return "\(tally.wins) won, \(tally.losses) lost\(draws)"
  }
}

/// Chooses the screen for the game being played.
struct MatchView: View {
  let session: Session
  let match: any AnyMatch

  var body: some View {
    ContentUnavailableView(match.game.title, systemImage: "gamecontroller")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Quit", action: session.quitMatch) }
      }
  }
}
