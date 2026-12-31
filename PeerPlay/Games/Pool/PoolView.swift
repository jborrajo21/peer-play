import GameCore
import PeerKit
import PoolRules
import SwiftUI

struct PoolView: View {
  let match: Match<PoolRules>
  let opponent: String
  @State private var angle = -Double.pi / 2
  @State private var power = 0.0
  /// Where this player put the cue ball for the next shot.
  @State private var cueBall: Vector?
  /// Where to hit the cue ball: right and up from its middle.
  @State private var spin = Vector.zero
  @State private var isChoosingSpin = false
  @State private var film: Film?
  @State private var touch: Touch?

  /// The ball that VoiceOver aimed at last.
  @State private var target: Int?

  private struct Touch {
    let start: CGPoint
    let time: Date
    let isPlacing: Bool
    /// Where the finger was last, seen from the cue ball.
    var angle: Double
    var isTap = true
  }

  /// The last shot, worked out again to show it.
  private struct Film {
    let number: Int
    let start = Date.now
    var frames: [PoolTable.Balls] = []

    init(_ record: PoolRules.Record) {
      number = record.number
      var frames: [PoolTable.Balls] = []
      _ = PoolTable.run(record.shot, on: record.balls) { frames.append($0) }
      self.frames = frames
    }

    func balls(at date: Date) -> PoolTable.Balls? {
      let index = Int(max(0, date.timeIntervalSince(start)) * 60)
      return frames.indices.contains(index) ? frames[index] : frames.last
    }
  }

  var body: some View {
    if let view = match.view {
      VStack(spacing: 10) {
        HStack(alignment: .top) {
          player(match.me, view)
          Spacer(minLength: 8)
          player(match.me.other, view)
        }
        .padding(.horizontal, Spacing.text)
        Text(status(view))
          .font(.headline)
          .multilineTextAlignment(.center)
          // Otherwise the table moves when the text changes.
          .lineLimit(2, reservesSpace: true)
          .minimumScaleFactor(0.5)
          .padding(.horizontal, Spacing.text)
          .accessibilityIdentifier("status")
        HStack(spacing: 10) {
          table(view)
            .overlay {
              if isChoosingSpin, isMyTurn(view) {
                SpinPicker(spin: $spin) { isChoosingSpin = false }
                  .clipShape(.rect(cornerRadius: 20))
              }
            }
          VStack(spacing: 10) {
            spinButton(view)
            PowerControl(power: $power, isEnabled: isMyTurn(view)) { shoot(view, power: $0) }
          }
          .frame(width: 44)
        }
        .padding(.horizontal, Spacing.board)
        .playArea()
        .frame(maxHeight: .infinity)
      }
      .padding(.vertical, 8)
      .sensoryFeedback(.impact, trigger: view.last?.number)
      .onAppear {
        // Also when a match is opened again during a shot.
        if view.isRolling { film = view.last.map(Film.init) } else { aimAtNearest(view) }
      }
      .onChange(of: view.last?.number) {
        (cueBall, power, target) = (nil, 0, nil)
        (spin, isChoosingSpin) = (.zero, false)
        // Not when a match is opened again, long after the shot.
        if let last = view.last, view.isRolling { film = Film(last) }
      }
      .onChange(of: view.isRolling) { _, isRolling in
        guard !isRolling else { return }
        film = nil
        aimAtNearest(view)
        guard match.outcome == nil else { return }
        AccessibilityNotification.Announcement(
          [describeLast(view), status(view)].compactMap { $0 }.joined(separator: ". ")
        ).post()
      }
    } else {
      ProgressView()
    }
  }

  // MARK: Players

  private func player(_ player: Player, _ view: PoolRules.PlayerView) -> some View {
    let isMe = player == match.me
    // While balls roll, nobody should know the result yet.
    let left = view.isRolling ? nil : view.left(of: player)
    return VStack(alignment: isMe ? .leading : .trailing, spacing: 3) {
      Text(isMe ? "You" : opponent).lineLimit(1)
      HStack(spacing: 2) {
        ForEach(left.map { $0.isEmpty ? [8] : $0 } ?? [], id: \.self) { number in
          Canvas { context, size in
            PoolDrawing.drawBall(
              number, at: CGPoint(x: size.width / 2, y: size.height / 2), radius: size.width / 2,
              outline: Color(.secondaryText), in: context)
          }
          .frame(width: 18, height: 18)
        }
      }
      // The table stays where it is.
      .frame(minHeight: 18)
    }
    .accessibilityElement()
    .accessibilityLabel(isMe ? "You" : opponent)
    .accessibilityValue(describeGroup(of: player, view))
    .accessibilityIdentifier(isMe ? "my-balls" : "opponent-balls")
  }

  private func describeGroup(of player: Player, _ view: PoolRules.PlayerView) -> String {
    guard !view.isRolling, let group = view.group(of: player), let left = view.left(of: player)
    else { return "no group yet" }
    let name = group == .solids ? "solids" : "stripes"
    return left.isEmpty ? "\(name), only the 8 left" : "\(name), \(left.count) left"
  }

  // MARK: Table

  private func table(_ view: PoolRules.PlayerView) -> some View {
    GeometryReader { proxy in
      let drawing = PoolDrawing(width: proxy.size.width)
      TimelineView(.animation(paused: film == nil)) { timeline in
        Canvas { context, size in
          drawing.drawTable(in: context, size: size)
          let balls = shownBalls(view, at: timeline.date)
          if isMyTurn(view), let cueBall = balls[0] {
            drawing.drawAim(
              from: cueBall, angle: angle, power: power, spin: spin, on: balls,
              targets: view.targets,
              in: context)
            if view.placing != .none { drawing.drawPlacing(at: cueBall, in: context) }
          }
          drawing.draw(balls, in: context)
        }
      }
      .contentShape(.rect)
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { value in moveTouch(value, drawing, view) }
          .onEnded { value in endTouch(value, drawing, view) })
    }
    .aspectRatio(PoolDrawing.ratio, contentMode: .fit)
    .accessibilityElement()
    .accessibilityLabel("Table")
    .accessibilityValue(describeTable(view))
    .accessibilityIdentifier("table")
    .accessibilityAdjustableAction { direction in
      guard isMyTurn(view) else { return }
      angle += (direction == .increment ? 1 : -1) * .pi / 360
    }
    .accessibilityActions {
      if isMyTurn(view) {
        Button("Aim at the next ball") { aimAtNext(view) }
        Button("Shoot softly") { shoot(view, power: 0.3) }
        Button("Shoot hard") { shoot(view, power: 0.75) }
        if view.placing != .none {
          Button("Move the cue ball left") { moveCueBall(Vector(-1, 0), view) }
          Button("Move the cue ball right") { moveCueBall(Vector(1, 0), view) }
          Button("Move the cue ball up") { moveCueBall(Vector(0, -1), view) }
          Button("Move the cue ball down") { moveCueBall(Vector(0, 1), view) }
        }
      }
    }
  }

  private func spinButton(_ view: PoolRules.PlayerView) -> some View {
    Button {
      isChoosingSpin.toggle()
    } label: {
      SpinBall(spin: spin).frame(width: 44, height: 44)
    }
    .buttonStyle(.plain)
    .disabled(!isMyTurn(view))
    .opacity(isMyTurn(view) ? 1 : 0.4)
    .accessibilityLabel("Spin")
    .accessibilityValue("hits \(SpinPicker.describe(spin))")
    .accessibilityIdentifier("spin")
    .accessibilityActions {
      if isMyTurn(view) {
        Button("Hit higher") { spin = SpinPicker.limited(spin + Vector(0, 0.5)) }
        Button("Hit lower") { spin = SpinPicker.limited(spin - Vector(0, 0.5)) }
        Button("Hit further left") { spin = SpinPicker.limited(spin - Vector(0.5, 0)) }
        Button("Hit further right") { spin = SpinPicker.limited(spin + Vector(0.5, 0)) }
        Button("Hit the middle") { spin = .zero }
      }
    }
  }

  private func shownBalls(_ view: PoolRules.PlayerView, at date: Date) -> PoolTable.Balls {
    if let film, film.number == view.last?.number { return film.balls(at: date) ?? view.balls }
    // Until a shot is shown, the balls still lie as they did.
    if view.isRolling, let last = view.last { return last.balls }
    var balls = view.balls
    if let cueBall, view.placing != .none { balls.moveCueBall(to: cueBall) }
    return balls
  }

  // MARK: Aiming

  /// Aims with a finger anywhere on the table, or moves the cue ball when that is allowed.
  ///
  /// Dragging turns the aim with the finger around the cue ball. So far from the ball it turns
  /// slowly, and can be set exactly.
  private func moveTouch(
    _ value: DragGesture.Value, _ drawing: PoolDrawing, _ view: PoolRules.PlayerView
  ) {
    guard isMyTurn(view), let centre = shownBalls(view, at: .now)[0] else {
      touch = nil
      return
    }
    func way(_ point: CGPoint) -> Vector { drawing.place(point) - centre }
    let now = way(value.location)
    let turn = atan2(now.y, now.x)
    // The system can end a touch without telling, so an old one may still be here.
    guard var touch, touch.start == value.startLocation else {
      let start = way(value.startLocation)
      let isOnBall = (start * start).sum() < 0.01
      touch = Touch(
        start: value.startLocation, time: value.time,
        isPlacing: view.placing != .none && isOnBall, angle: turn)
      return
    }
    if hypot(value.translation.width, value.translation.height) >= 4
      || value.time.timeIntervalSince(touch.time) > 0.3
    {
      touch.isTap = false
    }
    if touch.isPlacing {
      let place = drawing.place(value.location)
      if view.canPlace(at: place) { cueBall = place }
    } else {
      angle += (turn - touch.angle).remainder(dividingBy: 2 * .pi)
      angle = angle.remainder(dividingBy: 2 * .pi)
      touch.angle = turn
    }
    self.touch = touch
  }

  /// A tap aims right there.
  private func endTouch(
    _ value: DragGesture.Value, _ drawing: PoolDrawing, _ view: PoolRules.PlayerView
  ) {
    let isTap =
      touch.map { $0.isTap && value.time.timeIntervalSince($0.time) <= 0.3 } ?? false
    touch = nil
    guard isMyTurn(view), isTap, let centre = shownBalls(view, at: .now)[0]
    else { return }
    let way = drawing.place(value.location) - centre
    guard (way * way).sum() > PoolTable.radius * PoolTable.radius else { return }
    angle = atan2(way.y, way.x)
  }

  // MARK: Playing

  private func isMyTurn(_ view: PoolRules.PlayerView) -> Bool {
    view.turn == match.me && !view.isRolling && match.outcome == nil && !match.isMovePending
  }

  private func shoot(_ view: PoolRules.PlayerView, power: Double) {
    guard isMyTurn(view) else { return }
    let place = view.placing == .none ? nil : shownBalls(view, at: .now)[0]
    match.play(.shoot(.init(angle: angle, power: power, spin: spin), cueBall: place))
  }

  /// A first aim, so that the line is where the player looks.
  private func aimAtNearest(_ view: PoolRules.PlayerView) {
    guard let start = view.balls[0] else { return }
    let ways = view.targets.compactMap { view.balls[$0] }.map { $0 - start }
    guard let way = ways.min(by: { ($0 * $0).sum() < ($1 * $1).sum() }) else { return }
    angle = atan2(way.y, way.x)
  }

  private func aimAtNext(_ view: PoolRules.PlayerView) {
    let balls = shownBalls(view, at: .now)
    guard let start = balls[0], !view.targets.isEmpty else { return }
    let index = target.flatMap(view.targets.firstIndex).map { $0 + 1 } ?? 0
    let next = view.targets[index % view.targets.count]
    guard let ball = balls[next] else { return }
    target = next
    angle = atan2(ball.y - start.y, ball.x - start.x)
    AccessibilityNotification.Announcement(describeTable(view)).post()
  }

  /// For VoiceOver. A tenth of the table's width at a time.
  private func moveCueBall(_ way: Vector, _ view: PoolRules.PlayerView) {
    guard let start = shownBalls(view, at: .now)[0], view.canPlace(at: start + way * 0.1) else {
      return
    }
    cueBall = start + way * 0.1
  }

  // MARK: Texts

  private func status(_ view: PoolRules.PlayerView) -> String {
    if match.outcome != nil { return "Game over" }
    if view.isRolling { return " " }
    let turn = view.turn == match.me ? "Your turn" : "\(opponent)’s turn"
    guard let foul = view.last?.foul else { return turn }
    let reason =
      switch foul {
      case .cueBallPocketed: "The cue ball went in"
      case .nothingHit: "No ball was hit"
      case .wrongBallFirst: "The wrong ball was hit first"
      case .noCushion: "No ball reached a cushion"
      }
    return "\(reason). \(turn)"
  }

  private func describeLast(_ view: PoolRules.PlayerView) -> String? {
    guard let last = view.last else { return nil }
    let name = last.player == match.me ? "You" : opponent
    let balls = last.pocketed.filter { $0 != 0 }.map(String.init)
    return balls.isEmpty
      ? "\(name) pocketed nothing" : "\(name) pocketed the \(balls.joined(separator: " and the "))"
  }

  private func describeTable(_ view: PoolRules.PlayerView) -> String {
    let shots = "\(view.last?.number ?? 0) shots"
    if view.isRolling { return "the balls roll, \(shots)" }
    let count = "\(view.balls.numbers.count) balls, \(shots)"
    guard isMyTurn(view) else { return count }
    let balls = shownBalls(view, at: .now)
    guard let start = balls[0] else { return count }
    let ball = PoolTable.firstContact(from: start, angle: angle, on: balls).ball
    return "aiming at \(ball.map { "the \($0)" } ?? "no ball"), \(count)"
  }
}

/// Pull down and let go to shoot, like pulling back a cue. Going back up to the top cancels.
private struct PowerControl: View {
  @Binding var power: Double
  let isEnabled: Bool
  let onShoot: (Double) -> Void
  @State private var hasBegun = false
  /// Not if the pull began before the player's turn.
  @State private var mayShoot = false
  @GestureState private var isPulling = false

  var body: some View {
    GeometryReader { proxy in
      let height = proxy.size.height
      ZStack(alignment: .top) {
        RoundedRectangle(cornerRadius: 14).fill(.palette(.surface))
        RoundedRectangle(cornerRadius: 14)
          .fill(
            LinearGradient(
              colors: [Color(.ball), Color(.hit)], startPoint: .top, endPoint: .bottom)
          )
          .mask(alignment: .top) { Rectangle().frame(height: height * power) }
        VStack(spacing: 6) {
          Image(systemName: "chevron.compact.down")
          Image(systemName: "chevron.compact.down")
        }
        .font(.title2)
        .foregroundStyle(.palette(isEnabled ? .accent : .line))
        .padding(.top, 16)
        .offset(y: power * (height - 70))
        RoundedRectangle(cornerRadius: 14).strokeBorder(.palette(.line))
      }
      .contentShape(.rect)
      .gesture(
        DragGesture(minimumDistance: 2)
          .updating($isPulling) { _, isPulling, _ in isPulling = true }
          .onChanged { value in
            if !hasBegun { (mayShoot, hasBegun) = (isEnabled, true) }
            guard isEnabled, mayShoot else { return }
            power = min(1, max(0, value.translation.height / (height * 0.7)))
          }
          .onEnded { _ in
            if isEnabled, mayShoot, power > 0.03 { onShoot(power) }
          }
      )
      // Also when the system ends a pull without telling.
      .onChange(of: isPulling) { _, isPulling in
        if !isPulling { (power, mayShoot, hasBegun) = (0, false, false) }
      }
    }
    .frame(width: 44)
    .accessibilityElement()
    .accessibilityLabel("Power")
    .accessibilityHint("Pull down and let go to shoot")
    .accessibilityIdentifier("power")
  }
}
