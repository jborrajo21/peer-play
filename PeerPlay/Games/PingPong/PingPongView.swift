import GameCore
import PeerKit
import PingPongRules
import SpriteKit
import SwiftUI

struct PingPongView: View {
  let match: PingPongMatch
  let opponent: String
  @State private var scene: PingPongScene
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.page) private var page

  init(match: PingPongMatch, opponent: String) {
    (self.match, self.opponent) = (match, opponent)
    _scene = State(initialValue: PingPongScene(match: match))
  }

  var body: some View {
    SpriteView(scene: scene, preferredFramesPerSecond: 120)
      .aspectRatio(0.5 / PingPongTable.depth, contentMode: .fit)
      .accessibilityElement()
      .accessibilityLabel("Table. Your side is at the bottom")
      .accessibilityIdentifier("table")
      .accessibilityAddTraits(.allowsDirectInteraction)
      .overlay { score.allowsHitTesting(false) }
      .overlay {
        if match.outcome == nil { serveHint.allowsHitTesting(false) }
      }
      .playArea()
      .frame(maxHeight: .infinity)
      .onChange(of: colorScheme, initial: true) { scene.painter.paint(for: colorScheme) }
      .sensoryFeedback(.impact(weight: .light), trigger: match.hitsSent)
      .onChange(of: match.score) { old, new in
        guard match.outcome == nil, old != new else { return }
        AccessibilityNotification.Announcement(
          "You \(new.of(match.me)), \(opponent) \(new.of(match.me.other)). "
            + (new.server == match.me ? "Your serve" : "\(opponent) serves")
        ).post()
      }
  }

  /// Large beside the net, each on its player's side.
  private var score: some View {
    let (mine, theirs) = (match.score.of(match.me), match.score.of(match.me.other))
    return VStack(spacing: 12) {
      Text("\(theirs)")
      Text("\(mine)")
    }
    .font(.system(size: 44 * page.scale, weight: .heavy, design: .rounded).monospacedDigit())
    .foregroundStyle(.palette(.onTableTop))
    .accessibilityElement()
    .accessibilityLabel("You \(mine) – \(theirs) \(opponent)")
    .accessibilityAddTraits(.isStaticText)
    .accessibilityIdentifier("score")
    .frame(maxWidth: .infinity, alignment: .trailing)
    .padding(.trailing, 36 * page.scale)
  }

  @ViewBuilder private var serveHint: some View {
    if match.isServing || match.isOpponentServing {
      GeometryReader { proxy in
        Text(match.isServing ? "Swipe up to serve" : "\(opponent) serves")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(.palette(.onTableTop))
          .lineLimit(1)
          .minimumScaleFactor(0.4)
          .padding(.horizontal, 10)
          .padding(.vertical, 4)
          // Hides the centre line behind it.
          .background(.palette(.tableTop), in: .capsule)
          .frame(width: proxy.size.width * 0.8)
          // Between the net and the ball.
          .position(x: proxy.size.width / 2, y: proxy.size.height * (match.isServing ? 0.66 : 0.34))
          .accessibilityIdentifier("serve")
      }
    }
  }
}

/// Draws the table from above and moves the bat with the player's finger.
///
/// It shows both halves, with this player's at the bottom, and has the same size on every phone:
/// SpriteKit fits it into the view.
final class PingPongScene: SKScene {
  static let unit = 1_000.0

  private(set) var painter = Painter()
  private let match: PingPongMatch
  private let ball = SKShapeNode(circleOfRadius: PingPongTable.ballRadius * unit)
  private let shadow = SKShapeNode(circleOfRadius: PingPongTable.ballRadius * unit)
  private let bat = SKNode()
  private let opponentBat = SKNode()
  private var target: Vector
  private var lastUpdate: TimeInterval?

  init(match: PingPongMatch) {
    self.match = match
    target = match.table.bat
    super.init(size: CGSize(width: Self.unit, height: 2 * PingPongTable.depth * Self.unit))
    scaleMode = .aspectFit
    painter.add(.table) { [weak self] in self?.backgroundColor = $0 }
    drawTable()
    build(bat, colour: .accent, isMine: true)
    build(opponentBat, colour: .opponent, isMine: false)
    opponentBat.position = Self.scenePoint(match.opponentBat)
    shadow.fillColor = .black.withAlphaComponent(0.3)
    shadow.strokeColor = .clear
    shadow.zPosition = 1
    painter.add(.ball) { [ball] in ball.fillColor = $0 }
    ball.strokeColor = .black.withAlphaComponent(0.55)
    ball.lineWidth = 3
    ball.zPosition = 3
    for node in [shadow, ball, bat, opponentBat] { addChild(node) }
  }

  required init?(coder: NSCoder) { nil }

  /// Table positions grow downwards, and scene positions upwards. The other half has negative `y`.
  static func scenePoint(_ position: Vector) -> CGPoint {
    CGPoint(x: position.x * unit, y: (PingPongTable.depth - position.y) * unit)
  }

  static func tablePosition(_ point: CGPoint) -> Vector {
    Vector(point.x / unit, PingPongTable.depth - point.y / unit)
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
    match.advance(by: elapsed, batTo: target)
    bat.position = Self.scenePoint(match.table.bat)
    // News of the other bat comes in steps, which this evens out.
    let shown = opponentBat.position
    let goal = Self.scenePoint(match.opponentBat)
    opponentBat.position = CGPoint(
      x: shown.x + (goal.x - shown.x) * 0.5, y: shown.y + (goal.y - shown.y) * 0.5)
    let visible = match.visibleBall
    (ball.isHidden, shadow.isHidden) = (visible == nil, visible == nil)
    if let (position, height) = visible {
      // Seen from above, a high ball is nearer. The shadow shows where it is over the table.
      let point = Self.scenePoint(position)
      ball.position = point
      ball.setScale(1 + 0.6 * height)
      shadow.position = CGPoint(x: point.x + 10 + 40 * height, y: point.y - 10 - 40 * height)
    }
  }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { follow(touches) }
  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { follow(touches) }

  private func follow(_ touches: Set<UITouch>) {
    guard let touch = touches.first else { return }
    target = Self.tablePosition(touch.location(in: self))
  }

  private func build(_ node: SKNode, colour: Palette, isMine: Bool) {
    let radius = PingPongTable.batRadius * Self.unit
    let handle = SKShapeNode(
      rect: CGRect(x: -16, y: isMine ? -radius - 62 : radius - 8, width: 32, height: 70),
      cornerRadius: 12)
    let face = SKShapeNode(circleOfRadius: radius)
    painter.add(.batHandle) { handle.fillColor = $0 }
    painter.add(colour) { face.fillColor = $0 }
    painter.add(.onTableTop) { face.strokeColor = $0 }
    handle.strokeColor = .clear
    face.lineWidth = 8
    node.zPosition = 2
    node.addChild(handle)
    node.addChild(face)
  }

  private func drawTable() {
    let length = 2 * PingPongTable.tableDepth * Self.unit
    let side = PingPongTable.margin * Self.unit
    let centre = size.height / 2
    let top = SKShapeNode(
      rect: CGRect(x: side, y: centre - length / 2, width: Self.unit - 2 * side, height: length))
    top.lineWidth = 10
    let middle = SKShapeNode(
      rect: CGRect(x: Self.unit / 2 - 2, y: centre - length / 2, width: 4, height: length))
    let net = SKShapeNode(
      rect: CGRect(x: side / 2, y: centre - 5, width: Self.unit - side, height: 10))
    painter.add(.tableTop) { top.fillColor = $0 }
    painter.add(.onTableTop) { colour in
      top.strokeColor = colour
      middle.fillColor = colour.withAlphaComponent(0.6)
      net.fillColor = colour
    }
    for node in [middle, net] { node.strokeColor = .clear }
    for node in [top, middle, net] { addChild(node) }
  }
}
