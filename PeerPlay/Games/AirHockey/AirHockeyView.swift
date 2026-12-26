import AirHockeyRules
import GameCore
import PeerKit
import SpriteKit
import SwiftUI

struct AirHockeyView: View {
  let match: AirHockeyMatch
  let opponent: String
  @State private var scene: AirHockeyScene
  @Environment(\.colorScheme) private var colorScheme

  init(match: AirHockeyMatch, opponent: String) {
    (self.match, self.opponent) = (match, opponent)
    _scene = State(initialValue: AirHockeyScene(match: match))
  }

  var body: some View {
    // The table touches the top, where the other phone lies.
    SpriteView(scene: scene, preferredFramesPerSecond: 120)
      .aspectRatio(1 / HockeyTable.depth, contentMode: .fit)
      .accessibilityElement()
      .accessibilityLabel("Your half of the table")
      .accessibilityIdentifier("table")
      .accessibilityAddTraits(.allowsDirectInteraction)
      .overlay { score.allowsHitTesting(false) }
      .playArea()
      .frame(maxHeight: .infinity, alignment: .top)
      .onChange(of: colorScheme, initial: true) { scene.painter.paint(for: colorScheme) }
      .sensoryFeedback(.impact(weight: .light), trigger: match.hits)
      .onChange(of: match.score) { old, new in
        guard match.outcome == nil, old != new else { return }
        let mine = new[match.me] ?? 0
        AccessibilityNotification.Announcement(
          "You \(mine), \(opponent) \(new[match.me.other] ?? 0)"
        ).post()
      }
  }

  /// Large and faint in the middle of the table, where it takes no room.
  private var score: some View {
    VStack(spacing: 4) {
      Text("You \(match.score[match.me] ?? 0) – \(match.score[match.me.other] ?? 0) \(opponent)")
        .font(.title.bold().monospacedDigit())
        .foregroundStyle(.palette(.secondaryText))
        .multilineTextAlignment(.center)
        .accessibilityIdentifier("score")
      #if DEBUG
        Text("Crossings: \(match.crossings)")
          .font(.caption.monospacedDigit())
          .accessibilityIdentifier("crossings")
      #endif
    }
  }
}

/// Draws the table and moves the paddle with the player's finger.
///
/// The scene has the same size on every phone, and SpriteKit fits it into the view.
final class AirHockeyScene: SKScene {
  static let unit = 1_000.0

  private(set) var painter = Painter()
  private let match: AirHockeyMatch
  private let puck = SKShapeNode(circleOfRadius: HockeyTable.puckRadius * unit)
  private let paddle = SKShapeNode(circleOfRadius: HockeyTable.paddleRadius * unit)
  private var target: Vector
  private var lastUpdate: TimeInterval?

  init(match: AirHockeyMatch) {
    self.match = match
    target = match.table.paddle
    super.init(size: CGSize(width: Self.unit, height: HockeyTable.depth * Self.unit))
    scaleMode = .aspectFit
    painter.add(.table) { [weak self] in self?.backgroundColor = $0 }
    drawTable()
    painter.add(.puck) { [puck] in puck.fillColor = $0 }
    painter.add(.accent) { [paddle] in paddle.fillColor = $0 }
    for node in [puck, paddle] {
      node.strokeColor = .clear
      node.zPosition = 1
      addChild(node)
    }
  }

  required init?(coder: NSCoder) { nil }

  /// Table positions grow downwards, and scene positions upwards.
  static func scenePoint(_ position: Vector) -> CGPoint {
    CGPoint(x: position.x * unit, y: (HockeyTable.depth - position.y) * unit)
  }

  static func tablePosition(_ point: CGPoint) -> Vector {
    Vector(point.x / unit, HockeyTable.depth - point.y / unit)
  }

  override func didMove(to view: SKView) {
    // Time in the background must not count as play.
    lastUpdate = nil
  }

  override func update(_ currentTime: TimeInterval) {
    let sinceLast = lastUpdate.map { currentTime - $0 } ?? 0
    // After a break, such as a visit to another app, play goes on where it stopped.
    let elapsed = sinceLast > 0.1 ? 0 : sinceLast
    lastUpdate = currentTime
    match.advance(by: elapsed, paddleTo: target)
    paddle.position = Self.scenePoint(match.table.paddle)
    puck.isHidden = match.table.puck == nil
    if let position = match.table.puck?.position { puck.position = Self.scenePoint(position) }
  }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { follow(touches) }
  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { follow(touches) }

  private func follow(_ touches: Set<UITouch>) {
    guard let touch = touches.first else { return }
    target = Self.tablePosition(touch.location(in: self))
  }

  private func drawTable() {
    let middle = Self.unit / 2
    let line = SKShapeNode(
      rect: CGRect(x: 0, y: size.height - 6, width: size.width, height: 6))
    let circle = SKShapeNode(circleOfRadius: 180)
    circle.position = CGPoint(x: middle, y: size.height)
    let goalWidth = HockeyTable.goalWidth * Self.unit
    let goal = SKShapeNode(
      rect: CGRect(x: middle - goalWidth / 2, y: 0, width: goalWidth, height: 16))
    painter.add(.hit) { colour in
      line.fillColor = colour
      goal.fillColor = colour
      circle.strokeColor = colour
    }
    circle.lineWidth = 6
    for node in [line, goal] { node.strokeColor = .clear }
    for node in [line, circle, goal] { addChild(node) }
  }
}
