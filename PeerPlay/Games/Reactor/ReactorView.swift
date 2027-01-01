import GameCore
import PeerKit
import ReactorRules
import SwiftUI

struct ReactorView: View {
  let match: ReactorMatch
  let opponent: String

  var body: some View {
    if match.isRefused {
      ContentUnavailableView(
        "Different versions", systemImage: "arrow.triangle.2.circlepath",
        description: Text("Install the same version of PeerPlay on both devices, then start again.")
      )
    } else if let manual = match.manual {
      ManualView(manual: manual, opponent: opponent, onKey: match.pressExpertKey)
    } else if let view = match.operatorView {
      OperatorScreen(match: match, view: view, opponent: opponent)
    } else if match.outcome != nil {
      Text(match.outcome == .teamWin ? "The reactor is stable" : "The reactor shut down")
        .font(.headline)
    } else if match.isOperator {
      LevelChoice(opponent: opponent, onChoose: match.start)
    } else {
      ProgressView("\(opponent) is choosing a level…")
    }
  }
}

private struct LevelChoice: View {
  let opponent: String
  let onChoose: (ReactorLevel) -> Void

  var body: some View {
    List {
      Section {
        Text("You are at the controls of a submarine’s reactor. \(opponent) has the manual.")
        Text("Describe what you see. \(opponent) tells you what to do. Don’t show your screens.")
      }
      Section("Choose a level") {
        ForEach(ReactorLevel.allCases, id: \.self) { level in
          Button {
            onChoose(level)
          } label: {
            VStack(alignment: .leading) {
              Text(level.title)
              Text(level.summary)
                .font(.footnote)
                .foregroundStyle(.palette(.secondaryText))
            }
          }
          .accessibilityIdentifier("level-\(level.rawValue)")
        }
      }
    }
    .readableRows()
    .scrollContentBackground(.hidden)
  }
}

extension ReactorLevel {
  var title: String {
    switch self {
    case .tutorial: "Tutorial"
    case .one: "Level 1"
    case .two: "Level 2"
    case .three: "Level 3"
    }
  }

  fileprivate var summary: String {
    guard let seconds else { return "Every module once, with help and no time limit" }
    let time = Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
    return "\(moduleCount) modules, \(time), \(Reactor.maximumStrikes) strikes"
  }
}

// Names and symbols, so that nothing depends on seeing colours.

extension SwitchColour {
  var title: String { rawValue.capitalized }

  var symbolName: String {
    switch self {
    case .red: "triangle.fill"
    case .yellow: "star.fill"
    case .green: "leaf.fill"
    case .blue: "drop.fill"
    case .white: "circle"
    }
  }

  var colour: Color {
    switch self {
    case .red: .red
    case .yellow: .yellow
    case .green: .green
    case .blue: .blue
    case .white: .white
    }
  }
}

extension Lamp {
  var title: String { rawValue.capitalized }

  var colour: Color {
    switch self {
    case .amber: .orange
    case .violet: .purple
    case .teal: .teal
    case .rose: .pink
    case .lime: .green
    case .silver: .gray
    case .copper: .brown
    case .indigo: .indigo
    }
  }
}

extension ReactorKey {
  var title: String { rawValue.uppercased() }
}

extension [Pulse] {
  /// Like "Short, long, short".
  var spoken: String { map(\.rawValue).joined(separator: ", ").capitalizedFirst }
}

extension String {
  fileprivate var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

/// A row of dots and bars, as wide as each pulse is long.
struct PulsePattern: View {
  let pattern: [Pulse]
  /// The pulse being felt now.
  var active: Int?

  var body: some View {
    HStack(spacing: 8) {
      ForEach(pattern.indices, id: \.self) { index in
        Capsule()
          .fill(index == active ? Color.accentColor : .primary)
          .frame(width: pattern[index] == .long ? 40 : 14, height: 14)
      }
    }
    .accessibilityElement()
    .accessibilityLabel(pattern.spoken)
  }
}
