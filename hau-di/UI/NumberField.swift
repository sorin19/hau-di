import AppKit
import SwiftUI

/// A whole-number field: only digits can be typed, ↑ / ↓ change the value by 1 (by 10 with Shift), always within
/// `range` (NumberInput). AppKit underneath: on macOS a text field doesn't step with the arrow keys, and only its
/// delegate sees them before the cursor moves.
struct NumberField: NSViewRepresentable {
    @Binding var value: Int
    let range: ClosedRange<Int>
    var toolTip: String?

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: String(value))
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.alignment = .right
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        // The row's size (callout), digits of equal width: as the hidden "0000" that sets the field's width.
        let size = NSFont.preferredFont(forTextStyle: .callout).pointSize
        field.font = .monospacedDigitSystemFont(ofSize: size, weight: .regular)
        // As wide as SwiftUI makes it, not as its text.
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        field.toolTip = toolTip
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        field.toolTip = toolTip
        // Not while typing: the text is written back when editing ends.
        if field.currentEditor() == nil, field.stringValue != String(value) {
            field.stringValue = String(value)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: NumberField

        init(_ parent: NumberField) {
            self.parent = parent
        }

        /// Letters and the like are dropped as they are typed; a valid number already updates the value.
        func controlTextDidChange(_ notification: Notification) {
            guard let editor = notification.userInfo?["NSFieldEditor"] as? NSTextView else { return }
            let digits = NumberInput.digits(editor.string, range: parent.range)
            // The field editor, not the field: setting the field's value would end the editing.
            if digits != editor.string { editor.string = digits }
            if let value = NumberInput.live(digits, range: parent.range), value != parent.value {
                parent.value = value
            }
        }

        /// Enter, Tab or a click elsewhere: the value within the range; an empty field gets the old value back.
        func controlTextDidEndEditing(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            let value = NumberInput.committed(field.stringValue, current: parent.value, range: parent.range)
            if value != parent.value { parent.value = value }
            field.stringValue = String(value)
        }

        /// ↑ / ↓ (with Shift: by 10) step the value instead of moving the cursor.
        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            let step: Int
            switch selector {
            case #selector(NSResponder.moveUp(_:)): step = 1
            case #selector(NSResponder.moveDown(_:)): step = -1
            case #selector(NSResponder.moveUpAndModifySelection(_:)): step = 10
            case #selector(NSResponder.moveDownAndModifySelection(_:)): step = -10
            default: return false
            }
            let value = NumberInput.stepped(textView.string, by: step, current: parent.value, range: parent.range)
            textView.string = String(value)
            if value != parent.value { parent.value = value }
            return true
        }
    }
}
