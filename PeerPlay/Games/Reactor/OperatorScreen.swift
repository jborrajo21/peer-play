import CoreMotion
import GameCore
import PeerKit
import ReactorRules
import SwiftUI

struct OperatorScreen: View {
  let match: ReactorMatch
  let view: OperatorView
  let opponent: String
  @Environment(\.page) private var page

  var body: some View {
    ScrollView {
      VStack(spacing: 16) {
        header
        VStack(spacing: 12) {
          ForEach(view.items.indices, id: \.self) { index in
            ModuleCard(
              item: view.items[index], isTutorial: view.level == .tutorial, opponent: opponent
            ) {
              controls(index)
            }
          }
        }
        .playArea()
      }
      .padding()
      .frame(maxWidth: page.width)
      .frame(maxWidth: .infinity)
    }
    .sensoryFeedback(.error, trigger: view.strikes) { $0 < $1 }
    .sensoryFeedback(.success, trigger: view.items.count(where: \.isSolved)) { $0 < $1 }
    .onChange(of: view.strikes) { old, new in
      if new > old { AccessibilityNotification.Announcement("Wrong. Strike \(new)").post() }
    }
    .onChange(of: view.items.count(where: \.isSolved)) {
      AccessibilityNotification.Announcement("Solved").post()
    }
  }

  private var header: some View {
    HStack {
      if let seconds = view.secondsLeft {
        let time = Duration.seconds(seconds.rounded(.up))
        Text(time.formatted(.time(pattern: .minuteSecond)))
          .font(.title.bold().monospacedDigit())
          .foregroundStyle(seconds < 30 ? Color(.warning) : Color(.text))
          .accessibilityLabel("Time left")
          .accessibilityValue(time.formatted(.units(width: .wide)))
      }
      Spacer()
      VStack(alignment: .trailing) {
        Text("Serial \(view.serial.text)")
          .font(.headline.monospaced())
          .accessibilityIdentifier("serial")
        Text(
          view.level == .tutorial
            ? "Mistakes: \(view.strikes)"
            : "Strikes: \(view.strikes) of \(Reactor.maximumStrikes)"
        )
        .accessibilityIdentifier("strikes")
      }
    }
  }

  @ViewBuilder private func controls(_ index: Int) -> some View {
    switch view.items[index].module {
    case .switchboard(let colours):
      SwitchboardControls(colours: colours) { match.submit(.switches($0), to: index) }
    case .pulse(let pattern):
      PulseControls(pattern: pattern) { match.submit(.number($0), to: index) }
    case .level:
      LevelControls(
        progress: view.holdProgress, strikes: view.strikes,
        onHold: { match.hold($0, at: index, for: $1) }, onRelease: { match.release(index) })
    case .twoKey(let lamp):
      TwoKeyControls(lamp: lamp) { match.pressKey($0, at: index) }
    }
  }
}

private struct ModuleCard<Controls: View>: View {
  let item: OperatorView.Item
  let isTutorial: Bool
  let opponent: String
  @ViewBuilder let controls: Controls

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(item.module.title).font(.headline)
        Spacer()
        if item.isSolved {
          Label("Solved", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        }
      }
      if !item.isSolved {
        if isTutorial {
          Text(item.module.help(opponent: opponent))
            .font(.subheadline)
        }
        controls
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .panel()
  }
}

extension ReactorModule {
  var title: String {
    switch self {
    case .switchboard: "Switchboard"
    case .pulse: "Pulse"
    case .level: "Level"
    case .twoKey: "Two keys"
    }
  }

  @MainActor fileprivate func help(opponent: String) -> String {
    switch self {
    case .switchboard:
      "Read the colours to \(opponent) from left to right. Set each switch up or down as they "
        + "say, then tap Confirm."
    case .pulse:
      "Tap \(PulseControls.title) and describe it, like “short, long, short”. \(opponent) finds its "
        + "number. Choose it and tap Confirm."
    case .level:
      "Tell \(opponent) the last digit of the serial number at the top. Turn the device to the "
        + "angle they say, tap Hold this angle and keep still for two seconds."
    case .twoKey:
      "Tell \(opponent) the lamp’s name. They say which key is yours. Count down together and "
        + "press at the same moment. \(opponent) presses “My key”."
    }
  }
}

private struct SwitchboardControls: View {
  let colours: [SwitchColour]
  let onConfirm: ([Bool]) -> Void
  @State private var positions = Array(repeating: false, count: 5)

  var body: some View {
    HStack(spacing: 6) {
      ForEach(colours.indices, id: \.self) { index in
        let colour = colours[index]
        Button {
          positions[index].toggle()
        } label: {
          VStack(spacing: 6) {
            Image(systemName: colour.symbolName)
              .foregroundStyle(colour.colour)
              .shadow(color: .black.opacity(0.6), radius: 1)
            Image(systemName: positions[index] ? "arrow.up" : "arrow.down")
              .font(.title2.bold())
            Text(colour.title)
              .font(.caption)
              .lineLimit(1)
              .minimumScaleFactor(0.5)
          }
          .frame(maxWidth: .infinity, minHeight: 84)
          .background(Color(.background), in: .rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Switch \(index + 1), \(colour.title)")
        .accessibilityValue(positions[index] ? "Up" : "Down")
        .accessibilityIdentifier("switch-\(index + 1)")
      }
    }
    Button("Confirm") { onConfirm(positions) }
      .buttonStyle(.gameProminent)
      .accessibilityIdentifier("confirm-switches")
  }
}

private struct PulseControls: View {
  let pattern: [Pulse]
  let onConfirm: (Int) -> Void
  @State private var number = 1
  @State private var isPlaying = false
  @State private var active: Int?
  @State private var showsPattern = false
  private let light = UIImpactFeedbackGenerator(style: .heavy)

  /// An iPad cannot vibrate, so a lamp shows the pulse there.
  private static let vibrates = UIDevice.current.userInterfaceIdiom == .phone
  static let title = vibrates ? "Feel the pulse" : "See the pulse"

  var body: some View {
    ViewThatFits {
      HStack { buttons }
      VStack(alignment: .leading) { buttons }
    }
    if showsPattern { PulsePattern(pattern: pattern, active: active) }
    Stepper("Number: \(number)", value: $number, in: ReactorManual.numbers)
      .accessibilityIdentifier("number")
    Button("Confirm") { onConfirm(number) }
      .buttonStyle(.gameProminent)
      .accessibilityIdentifier("confirm-number")
  }

  @ViewBuilder private var buttons: some View {
    Button(Self.title, systemImage: "waveform.path") { isPlaying = true }
      .disabled(isPlaying)
      .task(id: isPlaying) { if isPlaying { await play() } }
    Button(showsPattern ? "Hide pattern" : "Show pattern", systemImage: "eye") {
      showsPattern.toggle()
    }
    .accessibilityIdentifier("show-pattern")
    if !Self.vibrates {
      Circle()
        .fill(.palette(active == nil ? .line : .gate))
        .frame(width: 32, height: 32)
        .accessibilityHidden(true)
    }
  }

  /// A long pulse is a buzz made of many taps, which works on every iPhone.
  private func play() async {
    defer { (isPlaying, active) = (false, nil) }
    for index in pattern.indices {
      active = index
      // A flash needs more time to be seen than a tap to be felt.
      for _ in 0..<(pattern[index] == .long ? 12 : Self.vibrates ? 1 : 3) {
        light.impactOccurred()
        try? await Task.sleep(for: .milliseconds(50))
      }
      active = nil
      try? await Task.sleep(for: .milliseconds(400))
      if Task.isCancelled { return }
    }
  }
}

private struct LevelControls: View {
  let progress: Double
  let strikes: Int
  let onHold: (Double, Double) -> Void
  let onRelease: () -> Void
  @State private var sensor: RollSensor?
  @State private var isHolding = false
  @State private var manualAngle = 0

  var body: some View {
    TimelineView(.periodic(from: .now, by: 0.05)) { context in
      let angle = sensor?.degrees ?? Double(manualAngle)
      VStack(alignment: .leading, spacing: 8) {
        HStack {
          Image(systemName: "level")
            .rotationEffect(.degrees(angle))
          Text(Int(angle.rounded()).angleText)
            .font(.title2.bold().monospacedDigit())
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Angle")
        .accessibilityValue(Int(angle.rounded()).angleText)
        ProgressView(value: min(max(progress, 0), 1)) {
          Text(isHolding ? "Keep still for two seconds…" : "A wrong angle is a strike")
            .font(.footnote)
        }
      }
      // Leaning an iPad can turn the picture, and then the angle is another one.
      .onChange(of: ScreenTurn.now) {
        guard isHolding else { return }
        isHolding = false
        onRelease()
      }
      .onChange(of: context.date) { old, new in
        if isHolding { onHold(angle, min(new.timeIntervalSince(old), 0.25)) }
      }
    }
    // Kept here, because the timeline above is drawn many times a second.
    .onAppear { if sensor == nil, RollSensor.isAvailable { sensor = RollSensor() } }
    .onChange(of: strikes) { isHolding = false }
    .onDisappear(perform: onRelease)
    Button(isHolding ? "Stop" : "Hold this angle") {
      isHolding.toggle()
      if !isHolding { onRelease() }
    }
    .buttonStyle(.gameProminent)
    .accessibilityIdentifier("hold-angle")
    if sensor == nil {
      Stepper("Angle", value: $manualAngle, in: -45...45, step: 5)
        .accessibilityIdentifier("angle")
    }
  }
}

/// How far the phone leans to the right, in degrees.
@MainActor
private final class RollSensor {
  private let motion = CMMotionManager()
  static let isAvailable = CMMotionManager().isDeviceMotionAvailable

  init() {
    motion.deviceMotionUpdateInterval = 1 / 50
    motion.startDeviceMotionUpdates()
  }

  var degrees: Double {
    guard let gravity = motion.deviceMotion?.gravity else { return 0 }
    let right = ScreenTurn.onScreen(right: gravity.x, up: gravity.y, ScreenTurn.now).right
    return asin(min(max(right, -1), 1)) * 180 / .pi
  }

  isolated deinit { motion.stopDeviceMotionUpdates() }
}

private struct TwoKeyControls: View {
  let lamp: Lamp
  let onPress: (ReactorKey) -> Void

  var body: some View {
    Label {
      Text("\(lamp.title) lamp")
    } icon: {
      Image(systemName: "lightbulb.fill").foregroundStyle(lamp.colour)
    }
    .font(.title3)
    HStack {
      ForEach(ReactorKey.allCases, id: \.self) { key in
        Button {
          onPress(key)
        } label: {
          Label("Key \(key.title)", systemImage: "key.fill")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.game)
      }
    }
    Text("Press at the same moment as the other player.")
      .font(.footnote)
  }
}
