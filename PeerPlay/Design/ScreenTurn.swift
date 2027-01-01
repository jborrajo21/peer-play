import UIKit

/// Motion sensors count from the device's own top, wherever the top of the picture is.
/// An iPad can be held any way round.
enum ScreenTurn {
  /// A direction on the device, to the right and up, as seen on its turned screen.
  static func onScreen(
    right: Double, up: Double, _ orientation: UIInterfaceOrientation
  ) -> (right: Double, up: Double) {
    switch orientation {
    // The device's top is on the left.
    case .landscapeRight: (-up, right)
    case .landscapeLeft: (up, -right)
    case .portraitUpsideDown: (-right, -up)
    default: (right, up)
    }
  }

  @MainActor static var now: UIInterfaceOrientation {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    return scenes.first?.effectiveGeometry.interfaceOrientation ?? .portrait
  }
}
