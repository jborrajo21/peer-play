import PeerKit
import SwiftUI
import WavelengthRules

struct WavelengthView: View {
  let match: Match<WavelengthRules>
  let seats: Seats
  /// Where this player has the needle, until the guess is made.
  @State private var needle = Place(50)
  /// The part of the match whose buttons have been there for a moment.
  @State private var settledPhase: String?

  var body: some View {
    if let view = match.view {
      GamePage {
        HStack {
          Text(
            "Round \(max(1, view.round)) of \(WavelengthRules.roundCount(for: seats.players.count))"
          )
          Spacer(minLength: 8)
          Text("\(view.points) of \(WavelengthRules.pointsToWin(for: seats.players.count)) points")
            .accessibilityIdentifier("points")
        }
        .foregroundStyle(.palette(.secondaryText))
        .padding(.horizontal, Spacing.text)
        Text(status(view))
          .font(.headline)
          .multilineTextAlignment(.center)
          // Otherwise the dial moves when the text changes.
          .lineLimit(2, reservesSpace: true)
          .minimumScaleFactor(0.5)
          .padding(.horizontal, Spacing.text)
          .accessibilityIdentifier("status")
        VStack(spacing: 16) {
          dial(view)
          ends(view.scale)
          controls(view)
            // One button takes the place of another, and a second tap must not reach it.
            .allowsHitTesting(settledPhase == phase(view))
            .task(id: phase(view)) {
              try? await Task.sleep(for: .milliseconds(400))
              if !Task.isCancelled { settledPhase = phase(view) }
            }
        }
        .padding(.horizontal, Spacing.text)
        .playArea()
      }
      .sensoryFeedback(.selection, trigger: needle)
      .onChange(of: view.round) { needle = Place(50) }
      .onChange(of: announcement(view)) { _, text in
        AccessibilityNotification.Announcement(text).post()
      }
    } else {
      ProgressView()
    }
  }

  // MARK: Dial

  private func dial(_ view: WavelengthRules.PlayerView) -> some View {
    let isGuessing = isGuessing(view)
    // The guess is on its way to the other phone, and stays where it is.
    let isSending = view.guesser == match.me && view.scale != nil && view.guess == nil
    let shown = view.guess ?? (isGuessing || isSending ? needle : nil)
    return WavelengthDial(
      target: view.target, needle: shown, onMove: isGuessing ? { needle = $0 } : nil
    )
    .accessibilityElement()
    .accessibilityLabel("Dial")
    .accessibilityValue(describe(view, needle: shown))
    .accessibilityIdentifier("dial")
    .accessibilityAdjustableAction { direction in
      guard isGuessing else { return }
      needle = Place(needle.value + (direction == .increment ? 2 : -2))
    }
  }

  private func ends(_ scale: Scale?) -> some View {
    HStack(alignment: .top, spacing: 16) {
      Text(scale?.left ?? " ").frame(maxWidth: .infinity, alignment: .leading)
      Text(scale?.right ?? " ")
        .multilineTextAlignment(.trailing)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
    .font(.title3.bold())
    .lineLimit(2, reservesSpace: true)
    .minimumScaleFactor(0.5)
    .accessibilityElement()
    .accessibilityLabel(scale.map(describe) ?? "No scale yet")
    .accessibilityIdentifier("scale")
  }

  // MARK: Controls

  private func controls(_ view: WavelengthRules.PlayerView) -> some View {
    ZStack(alignment: .top) {
      // Keeps the space of the two largest buttons, so that the dial stays where it is.
      VStack(spacing: 10) {
        ForEach(0..<2, id: \.self) { _ in Button(name(.longest)) {} }
      }
      .buttonStyle(.game)
      .hidden()
      if !view.choices.isEmpty {
        VStack(spacing: 10) {
          ForEach(Array(view.choices.enumerated()), id: \.element) { index, scale in
            Button(name(scale)) { match.play(.choose(scale)) }
              .buttonStyle(.game)
              .accessibilityLabel(describe(scale))
              .accessibilityIdentifier("choice-\(index)")
          }
        }
        .disabled(match.isMovePending)
      } else if view.guess != nil {
        if match.outcome == nil {
          Button(view.isReady ? "Waiting for \(seats.waitingName)" : "Next round") {
            match.play(.nextRound)
          }
          .buttonStyle(.gameProminent)
          .disabled(view.isReady || match.isMovePending)
          .accessibilityIdentifier("next")
        }
      } else if view.scale != nil, view.guesser == match.me {
        Button("Lock in") { match.play(.guess(needle)) }
          .buttonStyle(.gameProminent)
          .disabled(!isGuessing(view))
          .accessibilityIdentifier("lock")
      }
    }
    .frame(maxWidth: .infinity)
  }

  private func isGuessing(_ view: WavelengthRules.PlayerView) -> Bool {
    view.guesser == match.me && view.scale != nil && view.guess == nil && !match.isMovePending
  }

  // MARK: Texts

  private func status(_ view: WavelengthRules.PlayerView) -> String {
    if let points = view.roundPoints { return points == 0 ? "No points" : "\(points) points" }
    let isGuide = view.guide == match.me
    guard view.round > 0 else { return " " }
    let guide = seats.name(view.guide)
    guard view.scale != nil else { return isGuide ? "Choose a scale" : "\(guide) chooses" }
    if isGuide { return "Say a clue" }
    let question = "Where is \(guide)’s clue?"
    return view.guesser == match.me
      ? question : "\(question) \(seats.name(view.guesser)) sets the needle"
  }

  private func phase(_ view: WavelengthRules.PlayerView) -> String {
    "\(view.round), \(view.scale != nil), \(view.guess != nil)"
  }

  private func name(_ scale: Scale) -> String { "\(scale.left) – \(scale.right)" }

  private func describe(_ scale: Scale) -> String { "\(scale.left) to \(scale.right)" }

  private func describe(_ view: WavelengthRules.PlayerView, needle: Place?) -> String {
    let parts = [
      needle.map { "needle at \($0.value)" }, view.target.map { "target at \($0.value)" },
    ].compactMap { $0 }
    return parts.isEmpty ? "empty" : parts.joined(separator: ", ") + ", of 100"
  }

  private func announcement(_ view: WavelengthRules.PlayerView) -> String {
    guard let scale = view.scale else { return status(view) }
    guard view.guess == nil else { return "\(status(view)). \(describe(view, needle: view.guess))" }
    return "\(describe(scale)). \(status(view))"
  }
}
