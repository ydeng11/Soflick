import SwiftUI
import UIKit

struct NativeComposer: UIViewRepresentable {
    let onChange: (String, Bool) -> Void
    var text: String? = nil
    var autofocus = false
    var onSubmit: (() -> Void)? = nil
    func makeCoordinator() -> Coordinator { Coordinator(onChange: onChange, onSubmit: onSubmit) }
    func makeUIView(context: Context) -> UITextField {
        let view = ComposerTextField()
        view.autofocus = autofocus
        view.delegate = context.coordinator
        view.addTarget(context.coordinator, action: #selector(Coordinator.editingChanged(_:)), for: .editingChanged)
        view.font = .preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.borderStyle = .roundedRect
        view.backgroundColor = .tertiarySystemFill
        view.tintColor = .systemTeal
        view.clearButtonMode = .whileEditing
        view.placeholder = "Type to replace TV text"
        view.accessibilityLabel = "Text composer"
        view.accessibilityHint = "Your typing replaces the text in the TV field. Use Go to finish."
        view.autocorrectionType = .default
        view.returnKeyType = onSubmit == nil ? .default : .go
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }
    func updateUIView(_ view: UITextField, context: Context) {
        context.coordinator.onChange = onChange
        context.coordinator.onSubmit = onSubmit
        view.isEnabled = context.environment.isEnabled
        if let text, view.markedTextRange == nil, view.text != text { view.text = text }
    }
    final class Coordinator: NSObject, UITextFieldDelegate {
        var onChange: (String, Bool) -> Void
        var onSubmit: (() -> Void)?
        init(onChange: @escaping (String, Bool) -> Void, onSubmit: (() -> Void)? = nil) {
            self.onChange = onChange; self.onSubmit = onSubmit
        }
        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            guard let onSubmit else { return true }
            guard field.markedTextRange == nil else { return false }
            onChange(field.text ?? "", false)
            onSubmit()
            return false
        }
        func textFieldDidChangeSelection(_ field: UITextField) { editingChanged(field) }
        @objc func editingChanged(_ field: UITextField) {
            let composing = field.markedTextRange != nil
            onChange(composing ? "" : (field.text ?? ""), composing)
        }
    }
}

final class ComposerTextField: UITextField {
    var autofocus = false
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if autofocus, isEnabled, window != nil { becomeFirstResponder() }
    }
}
