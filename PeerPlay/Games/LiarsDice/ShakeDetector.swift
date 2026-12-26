import SwiftUI
import UIKit

extension View {
  /// Runs an action when the player shakes the phone.
  func onShake(_ action: @escaping () -> Void) -> some View {
    background(ShakeDetector(action: action).accessibilityHidden(true))
  }
}

private struct ShakeDetector: UIViewControllerRepresentable {
  let action: () -> Void

  func makeUIViewController(context: Context) -> Controller { Controller() }
  func updateUIViewController(_ controller: Controller, context: Context) {
    controller.action = action
  }

  final class Controller: UIViewController {
    var action: () -> Void = {}

    override var canBecomeFirstResponder: Bool { true }

    override func viewDidAppear(_ animated: Bool) {
      super.viewDidAppear(animated)
      becomeFirstResponder()
    }

    override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
      if motion == .motionShake { action() }
    }
  }
}
