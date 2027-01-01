import SwiftUI
import UIKit

/// A field for the six digits of a code.
///
/// It refuses everything else before it is typed. Taking it out again afterwards, as is usual in
/// SwiftUI, can lose the digits that are typed meanwhile.
struct CodeField: UIViewRepresentable {
  @Binding var code: String
  let label: String
  let onSubmit: () -> Void

  static let length = 6

  func makeUIView(context: Context) -> UITextField {
    let field = FocusingField()
    field.font = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(
      for: .monospacedDigitSystemFont(ofSize: 34, weight: .bold), maximumPointSize: 60)
    field.adjustsFontForContentSizeCategory = true
    field.adjustsFontSizeToFitWidth = true
    field.minimumFontSize = 17
    field.placeholder = "6 digits"
    field.textAlignment = .center
    field.keyboardType = .numberPad
    field.returnKeyType = .join
    field.autocorrectionType = .no
    field.accessibilityIdentifier = "code-field"
    field.delegate = context.coordinator
    field.setContentHuggingPriority(.required, for: .vertical)
    field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return field
  }

  func updateUIView(_ field: UITextField, context: Context) {
    context.coordinator.parent = self
    field.accessibilityLabel = label
  }

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  final class Coordinator: NSObject, UITextFieldDelegate {
    var parent: CodeField

    init(_ parent: CodeField) { self.parent = parent }

    func textField(
      _ field: UITextField, shouldChangeCharactersIn range: NSRange, replacementString text: String
    ) -> Bool {
      let old = field.text ?? ""
      guard let range = Range(range, in: old) else { return false }
      let digits = text.filter { $0.isASCII && $0.isNumber }
      let free = CodeField.length - (old.count - old[range].count)
      let fitting = String(digits.prefix(max(0, free)))
      parent.code = old.replacingCharacters(in: range, with: fitting)
      if fitting == text { return true }
      // Pasted with something else around it, such as "123 456".
      if !fitting.isEmpty { field.text = parent.code }
      return false
    }

    func textFieldShouldReturn(_ field: UITextField) -> Bool {
      parent.onSubmit()
      return false
    }
  }
}

/// Shows the keyboard as soon as it is on the screen.
private final class FocusingField: UITextField {
  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window != nil { becomeFirstResponder() }
  }
}
