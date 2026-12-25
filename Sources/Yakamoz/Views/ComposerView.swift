import SwiftUI

/// Multiline message composer: Return sends, Shift-Return inserts a newline. The
/// trailing button doubles as send/stop, bound to `isSending`. While a Turn runs, the user can
/// type the next message but not send it.
struct ComposerView: View {
    @Binding var text: String
    let isSending: Bool
    /// The stop request was sent. A second one has no use.
    var isStopping = false
    let onSend: () -> Void
    let onCancel: () -> Void
    /// Bumped by the parent (after a send, or via the composer-focus command) to return
    /// keyboard focus to the text field. Defaults to a constant so callers/previews that
    /// don't manage focus keep working.
    var focusToken: Int = 0
    /// Disables sending, for example while the Timeline's Node is offline.
    var isDisabled: Bool = false
    /// Tooltip shown on the send button while `isDisabled` is `true`.
    var disabledReason: String?

    @FocusState private var isComposerFocused: Bool

    private var canSend: Bool {
        !isDisabled && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSending
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Message", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1 ... 8)
                .padding(8)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .focused($isComposerFocused)
                .onSubmit(submitFromReturn)
                .onKeyPress(keys: [.return, Self.keypadEnter], action: handleReturn)
                // A disabled field loses the focus, so a running Turn only blocks the sending.
                .disabled(isDisabled)
                .accessibilityLabel("Message composer")
                .onAppear { isComposerFocused = true }
                .onChange(of: focusToken) { _, _ in isComposerFocused = true }

            Button {
                if isSending {
                    onCancel()
                } else {
                    onSend()
                }
            } label: {
                Image(systemName: isSending ? "stop.circle.fill" : "arrow.up.circle.fill")
                    .font(.title2)
            }
            .buttonStyle(.plain)
            .disabled(isStopping || (!isSending && !canSend))
            .help(isDisabled ? (disabledReason ?? "Sending is disabled.") : "")
            .accessibilityLabel(isSending ? "Stop" : "Send")
        }
        .padding(8)
    }

    private static let keypadEnter = KeyEquivalent("\u{3}")

    /// The field editor, while the composer has the focus.
    private var editor: NSTextView? { NSApp.keyWindow?.firstResponder as? NSTextView }

    /// SwiftUI submits on Shift-Return and inserts a newline only on Option-Return. This does
    /// for Shift-Return what the field editor does for Option-Return, so the newline goes to the
    /// cursor. An input method that composes a text gets the key itself.
    private func handleReturn(_ press: KeyPress) -> KeyPress.Result {
        guard let editor, !editor.hasMarkedText() else { return .ignored }
        if press.modifiers.contains(.shift) {
            editor.insertNewlineIgnoringFieldEditor(nil)
            return .handled
        }
        // A submit selects the complete text, and the next key would then replace the draft.
        return canSend || press.modifiers.contains(.option) ? .ignored : .handled
    }

    private func submitFromReturn() {
        guard canSend else {
            // Only an input method that confirms its text and passes Return on gets here. The
            // submit then selects the complete text, so move the cursor to its end.
            DispatchQueue.main.async { editor?.moveToEndOfDocument(nil) }
            return
        }
        onSend()
    }
}
