import SwiftUI

/// Shared keyboard behaviour for every NutriFlow form.
///
/// - Tap outside a field closes the keyboard.
/// - Scrolling dismisses it interactively (added per screen).
/// - Return moves focus through the fields or closes the keyboard on the last one.
extension View {

    /// Closes the keyboard when the user taps outside a focused field.
    func dismissKeyboardOnTap<Field: Hashable>(
        focus: FocusState<Field?>.Binding
    ) -> some View {
        contentShape(Rectangle())
            .onTapGesture { focus.wrappedValue = nil }
    }

    /// Same behaviour for screens with a single boolean focus state.
    func dismissKeyboardOnTap(
        focus: FocusState<Bool>.Binding
    ) -> some View {
        contentShape(Rectangle())
            .onTapGesture { focus.wrappedValue = false }
    }

    /// Non-intrusive variant for containers such as `List`, where a regular
    /// tap gesture can compete with row buttons.
    func dismissKeyboardOnTapSimultaneously(
        focus: FocusState<Bool>.Binding
    ) -> some View {
        simultaneousGesture(
            TapGesture().onEnded { focus.wrappedValue = false }
        )
    }

    func keyboardMoveFocus<Field: Hashable>(
        in fields: [Field],
        focus: FocusState<Field?>.Binding,
        by offset: Int
    ) {
        guard
            let current = focus.wrappedValue,
            let index = fields.firstIndex(of: current),
            fields.indices.contains(index + offset)
        else {
            return
        }
        focus.wrappedValue = fields[index + offset]
    }

    /// Moves focus to the next field in `fields`, or dismisses the keyboard
    /// when the current field is the last one.
    func keyboardSubmitFocus<Field: Hashable>(
        in fields: [Field],
        focus: FocusState<Field?>.Binding
    ) {
        guard
            let current = focus.wrappedValue,
            let index = fields.firstIndex(of: current)
        else {
            return
        }

        let nextIndex = fields.index(after: index)
        focus.wrappedValue = fields.indices.contains(nextIndex)
            ? fields[nextIndex]
            : nil
    }
}
