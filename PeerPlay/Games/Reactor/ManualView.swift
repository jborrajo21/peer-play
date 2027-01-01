import ReactorRules
import SwiftUI

/// All that the expert sees. It never shows how the round is going, because this phone does
/// not know.
struct ManualView: View {
  let manual: ReactorManual
  let opponent: String
  let onKey: () -> Void
  @State private var presses = 0

  var body: some View {
    List {
      Section {
        Text("Ask \(opponent) what they see, then tell them what to do.")
      }
      Section("Switchboard") {
        Text("Go through the rules in order. Use only the first one that fits.")
        ForEach(manual.switchRules.indices, id: \.self) { index in
          let rule = manual.switchRules[index]
          VStack(alignment: .leading, spacing: 6) {
            Text("\(index + 1). \(rule.condition.text)")
            HStack(spacing: 12) {
              ForEach(rule.positions.indices, id: \.self) { place in
                let isUp = rule.positions[place]
                Label(isUp ? "Up" : "Down", systemImage: isUp ? "arrow.up" : "arrow.down")
                  .labelStyle(StackedLabel())
              }
            }
            .accessibilityElement()
            .accessibilityLabel(
              rule.positions.map { $0 ? "up" : "down" }.joined(separator: ", "))
          }
        }
      }
      Section("Pulse") {
        Text("Find the pattern that \(opponent) describes, and say its number.")
        ForEach(manual.pulseCodes, id: \.number) { code in
          LabeledContent {
            Text("\(code.number)").bold()
          } label: {
            PulsePattern(pattern: code.pattern)
          }
        }
      }
      Section("Level") {
        Text(
          "Ask for the last digit of the serial number, and say the angle. A wrong one is a strike."
        )
        ForEach(manual.angles.indices, id: \.self) { digit in
          LabeledContent("Ends in \(digit)", value: manual.angles[digit].angleText)
        }
      }
      Section("Two keys") {
        Text("Say which key belongs to the lamp. Then count down and press at the same time.")
        ForEach(manual.lampKeys, id: \.lamp) { entry in
          LabeledContent(entry.lamp.title, value: "Key \(entry.key.title)")
        }
      }
    }
    .readableRows()
    .scrollContentBackground(.hidden)
    .safeAreaInset(edge: .bottom) {
      Button {
        presses += 1
        onKey()
      } label: {
        Label("My key", systemImage: "key.fill")
          .frame(maxWidth: .infinity)
          .padding(6)
      }
      .buttonStyle(.gameProminent)
      .padding()
      .background(.bar)
      .accessibilityIdentifier("expert-key")
    }
    .sensoryFeedback(.impact, trigger: presses)
  }
}

private struct StackedLabel: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    VStack(spacing: 2) {
      configuration.icon.font(.body.bold())
      configuration.title.font(.caption)
    }
    .frame(minWidth: 40)
  }
}

extension Int {
  /// Like "25° right".
  var angleText: String { self == 0 ? "0°" : "\(abs(self))° \(self > 0 ? "right" : "left")" }
}

extension SwitchCondition {
  var text: String {
    switch self {
    case .several(let colour): "Two or more switches are \(colour.rawValue)"
    case .none(let colour): "No switch is \(colour.rawValue)"
    case .position(let place, let colour): "Switch \(place) is \(colour.rawValue)"
    case .sameEnds: "The first and last switch have the same colour"
    case .evenSerial: "The last digit of the serial number is even"
    case .otherwise: "None of the above"
    }
  }
}
