import AirHockeyRules
import SpriteKit
import Testing

@testable import PeerKit
@testable import PeerPlay

@MainActor @Suite struct AirHockeyViewTests {
  @Test("S9-07: the play area is the same on the smallest and largest iPhone")
  func playArea() {
    // iPhone SE and iPhone 17 Pro Max, whole screens and what is left beside the bars.
    let sizes = [(375.0, 667.0), (440, 956), (375, 540), (440, 800)]
    let depth = HockeyTable.depth
    for (width, height) in sizes {
      let match = AirHockeyMatch(
        id: UUID(), firstPlayer: .host, me: .host,
        channel: MatchChannel(send: { _, _ in }, save: {}, outcomeChanged: {}))
      let scene = AirHockeyScene(match: match)
      let view = SKView(frame: CGRect(x: 0, y: 0, width: width, height: height))
      view.presentScene(scene)
      #expect(scene.size == CGSize(width: 1_000, height: 2_000 * HockeyTable.depth))

      // All four corners of the table are on the screen, in the same proportions.
      let corners = [-depth, depth].flatMap { [Vector(0, $0), Vector(1, $0)] }
      let points = corners.map { view.convert(AirHockeyScene.scenePoint($0), from: scene) }
      #expect(points.allSatisfy { view.bounds.insetBy(dx: -0.5, dy: -0.5).contains($0) })
      let scale = points[1].x - points[0].x
      #expect(abs((points[2].y - points[0].y) / scale - 2 * depth) < 0.001)
      #expect(abs(scale - min(width, height / (2 * depth))) < 0.5)

      // A touch lands on the table position under it.
      for (corner, point) in zip(corners, points) {
        let position = AirHockeyScene.tablePosition(view.convert(point, to: scene))
        #expect(abs(position.x - corner.x) < 0.001 && abs(position.y - corner.y) < 0.001)
      }
    }
  }
}
