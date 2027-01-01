import GameCore
import PeerKit
import SwiftUI

/// Everything shown while phones are playing together.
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
        AccessibilityNotification.Announcement(session.waitingText).post()
      case .connected: AccessibilityNotification.Announcement("Connected").post()
      case .ended: break
      }
    }
    .alert(endTitle, isPresented: .constant(hasEnded)) {
      Button("OK", action: app.closeSession)
    } message: {
      Text(endMessage)
    }
    .alert(
      "\(session.departed?.name ?? "Someone") left", isPresented: .constant(hasDeparture)
    ) {
      Button("OK", action: session.dismissDeparture)
    } message: {
      Text("The match is over. You can start another one.")
    }
  }

  private var hasDeparture: Bool { session.departed != nil && !hasEnded }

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
    return "\(session.opponentName) left. Connect again to keep playing."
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
      Text(session.waitingText)
        .font(.title2.bold())
        .accessibilityIdentifier("waiting")
      Text(advice)
        .multilineTextAlignment(.center)
      if session.role == .host {
        Text("If they need to join again, the code is \(session.code.text).")
          .multilineTextAlignment(.center)
      }
      if session.canGoOnWithoutAbsent {
        Button("Go on without \(session.absentText)", action: session.goOnWithoutAbsent)
          .buttonStyle(.game)
          .accessibilityIdentifier("go-on")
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
      return "Check this device’s internet connection. PeerPlay keeps trying."
    }
    if session.code.isOnline {
      return "Open PeerPlay on all devices, with an internet connection. "
        + "If they have left, tap Leave."
    }
    return "Open PeerPlay on all devices and keep them close, with Wi-Fi switched on. "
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
      if session.hasFreeSeats, !session.code.isOnline {
        Section {
          LabeledContent("Code", value: session.code.text)
            .monospacedDigit()
            .accessibilityIdentifier("table-code")
        } footer: {
          Text("Up to four can play. Others can still join with this code.")
        }
      }
      Section {
        if !session.isHost { Text("Tap a game to suggest it to the host.") }
        GameList(games: games, session: session)
      } header: {
        Text("Games")
      } footer: {
        if session.code.isOnline {
          Text("The other games need both devices in the same room.")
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
    .readableRows()
    .navigationTitle(session.othersText.map { "Playing with \($0)" } ?? "Connecting…")
    .navigationBarTitleDisplayMode(.inline)
  }

  private var games: [Game] {
    app.games.map(\.game).filter(session.canPlay)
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

extension Session {
  var absentText: String {
    absent.compactMap(name).formatted(.list(type: .and))
  }

  fileprivate var waitingText: String {
    members.count > 2 && !absent.isEmpty
      ? "Waiting for \(absentText)" : "Waiting for other player"
  }

  /// Like "Suggested by Robin and you", or nil.
  fileprivate func suggestionText(for game: Game) -> String? {
    let others = players.filter { $0 != role && suggestions[$0] == game }.compactMap(name)
    let names = others + (suggestions[role] == game ? ["you"] : [])
    return names.isEmpty ? nil : "Suggested by \(names.formatted(.list(type: .and)))"
  }
}

/// The games of a session. The host starts one, and guests suggest one.
struct GameList: View {
  let games: [Game]
  let session: Session

  var body: some View {
    ForEach(games, id: \.self) { game in
      Button {
        if session.isHost {
          session.startMatch(of: game)
        } else {
          session.suggest(session.suggestions[session.role] == game ? nil : game)
        }
      } label: {
        GameRow(
          game: game, value: session.tallyText(in: game), note: session.suggestionText(for: game))
      }
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("game-\(game.rawValue)")
    }
  }
}

/// A game's symbol and name, with an optional text at the end.
struct GameRow: View {
  let game: Game
  /// Nil if there is nothing to say. An empty one would also silence the title for VoiceOver.
  let value: String?
  var note: String?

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
      VStack(alignment: .leading, spacing: 2) {
        Text(game.title)
        if let note {
          Text(note)
            .font(.subheadline)
            .foregroundStyle(.palette(.accent))
        }
      }
    } icon: {
      Group {
        if game == .dominoes {
          DominoIcon()
        } else {
          Image(systemName: game.symbolName)
        }
      }
      .foregroundStyle(.tint)
      .accessibilityHidden(true)
    }
  }
}

extension Game {
  var symbolName: String {
    switch self {
    case .battleships: "ferry.fill"
    case .checkers: "circle.grid.2x2.fill"
    case .chess: "crown.fill"
    case .connectFour: "circle.grid.3x3.fill"
    case .dotsAndBoxes: "square.grid.3x3"
    case .liarsDice: "die.face.5.fill"
    case .dominoes: "rectangle.split.1x2.fill"
    case .pool: "8.circle"
    case .crazyEights: "8.circle.fill"
    case .poker: "suit.spade.fill"
    case .blackjack: "21.circle.fill"
    case .scopa: "7.circle.fill"
    case .airHockey: "circle.circle.fill"
    case .pingPong: "figure.table.tennis"
    case .tiltMaze: "gyroscope"
    case .reactor: "atom"
    case .wavelength: "gauge.with.needle"
    }
  }
}
