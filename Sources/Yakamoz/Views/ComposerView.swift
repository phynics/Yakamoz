import SwiftUI
import YakamozNetwork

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
    var allowsDraft = true
    /// Tooltip shown on the send button while `isDisabled` is `true`.
    var disabledReason: String?

    let maximumPromptBytes: Int
    var onFocus: () -> Void = {}
    private var size: NetworkDraftSize { NetworkDraftSize(text, limit: maximumPromptBytes) }

    @FocusState private var isComposerFocused: Bool

    private var canSend: Bool {
        !isDisabled && !size.isOverLimit && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSending
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                field
                if let disabledReason, !text.isEmpty {
                    Text(disabledReason).font(.caption).foregroundStyle(.secondary)
                }
                if let label = size.label {
                    Text(label).font(.caption.monospacedDigit())
                        .foregroundStyle(size.isOverLimit ? Color.red : Color.secondary)
                }
            }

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
            .help(isSending ? (isStopping ? "Stopping…" : "Stop") : disabledReason ?? "Send")
            .accessibilityLabel(isSending ? "Stop" : "Send")
        }
        .padding(8)
    }

    private var field: some View {
        TextField(isDisabled && allowsDraft ? "Write a draft" : disabledReason ?? "Message", text: $text, axis: .vertical)
            .textFieldStyle(.plain)
            .lineLimit(1 ... 8)
            .padding(8)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isComposerFocused ? Color.accentColor : Color.secondary.opacity(0.45),
                                  lineWidth: isComposerFocused ? 2 : 1)
                    .allowsHitTesting(false)
            }
            .focused($isComposerFocused)
            .onSubmit(submitFromReturn)
            .onKeyPress(keys: [.return, Self.keypadEnter], action: handleReturn)
            // A disabled field loses the focus, so a running Turn only blocks the sending.
            .disabled(!allowsDraft)
            .accessibilityHint(disabledReason ?? "")
            .accessibilityLabel("Message composer")
            .onAppear { isComposerFocused = focusToken > 0 }
            .onChange(of: isComposerFocused) { _, focused in if focused { onFocus() } }
            .onChange(of: focusToken) { _, _ in isComposerFocused = true }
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
